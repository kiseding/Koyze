// Copyright 2024 Koyze Contributors
// Licensed under the Apache License, Version 2.0

#include "desktop_media.h"

#include <flutter/standard_method_codec.h>

#include <windows.h>

// 本工程开启了 /W4 /WX，而 C++/WinRT 与 SDK 互操作头在 /W4 下会带出大量
// 与业务无关的警告。只在这几个 include 期间降级，出了包围块立刻恢复，避免
// 顺手把自家代码的警告也一起放过。
//
// ISystemMediaTransportControlsInterop 不随 C++/WinRT 投影导出：它是
// Win32 侧的互操作接口，声明在下面这个 SDK 头里。没有它就没法把 SMTC 绑到
// 具体窗口（GetForWindow），只能绑到进程，多窗口时会串台。
#pragma warning(push, 0)
#include <systemmediatransportcontrolsinterop.h>

#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.h>
#include <winrt/Windows.Storage.Streams.h>
#include <winrt/base.h>
#pragma warning(pop)

#include <algorithm>
#include <atomic>
#include <memory>
#include <string>

namespace {

using flutter::EncodableMap;
using flutter::EncodableValue;

// C++/WinRT 的投影类型删除了 operator new：它们只能由 ABI 工厂产出，不能
// 直接 new，也不能放进 make_unique。把需要长期持有的两个对象放进一个普通
// 结构体，new/delete 作用在这层壳上即可。
struct SmtcState {
  winrt::Windows::Media::SystemMediaTransportControls controls{nullptr};
  winrt::Windows::Media::SystemMediaTransportControlsDisplayUpdater updater{
      nullptr};
  winrt::event_token button_pressed_token{};
  bool has_button_pressed_token = false;
};

enum class MediaButtonCommand : WPARAM {
  kPlay = 1,
  kPause = 2,
  kNext = 3,
  kPrevious = 4,
  kStop = 5,
};

SmtcState* StateOf(void* raw) { return static_cast<SmtcState*>(raw); }

// 通道名与 Linux runner 完全一致。
constexpr char kChannelName[] = "koyze/desktop_media";

std::wstring WideFromUtf8(const std::string& text) {
  if (text.empty()) return std::wstring();
  const int size = ::MultiByteToWideChar(CP_UTF8, 0, text.c_str(),
                                         static_cast<int>(text.size()), nullptr,
                                         0);
  if (size <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(size), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.c_str(),
                        static_cast<int>(text.size()), out.data(), size);
  return out;
}

std::string StringOf(const EncodableMap& map, const char* key,
                     const std::string& fallback = std::string()) {
  const auto it = map.find(EncodableValue(key));
  if (it == map.end()) return fallback;
  const auto* text = std::get_if<std::string>(&it->second);
  return text == nullptr ? fallback : *text;
}

bool BoolOf(const EncodableMap& map, const char* key, bool fallback = false) {
  const auto it = map.find(EncodableValue(key));
  if (it == map.end()) return fallback;
  const auto* value = std::get_if<bool>(&it->second);
  return value == nullptr ? fallback : *value;
}

}  // namespace

DesktopMedia::DesktopMedia(flutter::BinaryMessenger* messenger, HWND window)
    : window_(window) {
  if (messenger == nullptr) return;
  channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, kChannelName, &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        HandleMethodCall(call, std::move(result));
      });
}

DesktopMedia::~DesktopMedia() {
  alive_->store(false, std::memory_order_release);
  // 先解绑再释放：SMTC 在窗口销毁后仍持有回调，顺序反了会在进程退出时崩。
  ReleaseSmtcObjects();
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }
}

void DesktopMedia::ReleaseSmtcObjects() {
  alive_->store(false, std::memory_order_release);
  if (state_ != nullptr) {
    auto* state = StateOf(state_);
    try {
      if (state->has_button_pressed_token) {
        state->controls.ButtonPressed(state->button_pressed_token);
        state->has_button_pressed_token = false;
      }
      state->controls.IsEnabled(false);
    } catch (...) {
      // 释放阶段不关心失败。
    }
    delete state;
    state_ = nullptr;
  }
  available_ = false;
}

bool DesktopMedia::EnsureInitialized() {
  if (initialized_) return available_;
  initialized_ = true;

  if (window_ == nullptr) return false;

  try {
    // Flutter 的 Windows runner 主线程可能已经进过 COM（引擎自己会用），
    // 重复初始化会抛 RPC_E_CHANGED_MODE。那种情况沿用现有 apartment 即可：
    // SMTC 不强制 STA，只是回调线程会跟着变。
    try {
      winrt::init_apartment(winrt::apartment_type::single_threaded);
    } catch (const winrt::hresult_error&) {
    }

    auto interop = winrt::get_activation_factory<
        winrt::Windows::Media::SystemMediaTransportControls,
        ISystemMediaTransportControlsInterop>();
    winrt::Windows::Media::SystemMediaTransportControls controls{nullptr};
    winrt::check_hresult(interop->GetForWindow(
        window_,
        winrt::guid_of<winrt::Windows::Media::SystemMediaTransportControls>(),
        winrt::put_abi(controls)));

    controls.IsEnabled(false);
    controls.IsPlayEnabled(true);
    controls.IsPauseEnabled(true);
    controls.IsNextEnabled(true);
    controls.IsPreviousEnabled(true);
    controls.IsStopEnabled(true);
    controls.PlaybackStatus(
        winrt::Windows::Media::MediaPlaybackStatus::Closed);

    auto state = std::make_unique<SmtcState>();
    state->controls = controls;
    state->updater = controls.DisplayUpdater();

    // 按钮事件从系统线程回到这里，只投递 Win32 消息到 UI 线程，避免跨线程触碰 channel_。
    auto alive = alive_;
    const HWND hwnd = window_;
    state->button_pressed_token = controls.ButtonPressed(
        [alive, hwnd](
            const winrt::Windows::Media::SystemMediaTransportControls&,
            const winrt::Windows::Media::
                SystemMediaTransportControlsButtonPressedEventArgs& args) {
          if (!alive->load(std::memory_order_acquire) || hwnd == nullptr) {
            return;
          }
          MediaButtonCommand command{};
          switch (args.Button()) {
            case winrt::Windows::Media::SystemMediaTransportControlsButton::Play:
              command = MediaButtonCommand::kPlay;
              break;
            case winrt::Windows::Media::SystemMediaTransportControlsButton::
                Pause:
              command = MediaButtonCommand::kPause;
              break;
            case winrt::Windows::Media::SystemMediaTransportControlsButton::Next:
              command = MediaButtonCommand::kNext;
              break;
            case winrt::Windows::Media::SystemMediaTransportControlsButton::
                Previous:
              command = MediaButtonCommand::kPrevious;
              break;
            case winrt::Windows::Media::SystemMediaTransportControlsButton::Stop:
              command = MediaButtonCommand::kStop;
              break;
            default:
              return;
          }
          ::PostMessageW(hwnd, kMediaCommandMessage,
                         static_cast<WPARAM>(command), 0);
        });
    state->has_button_pressed_token = true;
    state_ = state.release();
    available_ = true;
  } catch (const winrt::hresult_error& error) {
    ::OutputDebugStringW(
        (L"[koyze] SMTC unavailable: " + std::wstring(error.message()) + L"\n")
            .c_str());
    available_ = false;
  } catch (...) {
    available_ = false;
  }
  return available_;
}

void DesktopMedia::HandleMethodCall(
    const flutter::MethodCall<EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
  const std::string& method = call.method_name();

  if (method == "initialize") {
    result->Success();
    return;
  }
  if (method == "update") {
    const auto* args = std::get_if<EncodableMap>(call.arguments());
    if (args != nullptr) ApplyUpdate(*args);
    result->Success();
    return;
  }
  if (method == "clear") {
    ApplyClear();
    result->Success();
    return;
  }
  result->NotImplemented();
}

void DesktopMedia::ApplyUpdate(const EncodableMap& args) {
  if (!EnsureInitialized()) return;

  auto* state = StateOf(state_);
  if (state == nullptr) return;
  auto& controls = state->controls;
  auto& updater = state->updater;

  const std::string title = StringOf(args, "title");
  const std::string artist = StringOf(args, "artist");
  const std::string album = StringOf(args, "album");
  const std::string artwork = StringOf(args, "artworkPath");
  const bool playing = BoolOf(args, "playing");
  const bool can_next = BoolOf(args, "canGoNext", true);
  const bool can_previous = BoolOf(args, "canGoPrevious", true);

  try {
    updater.Type(winrt::Windows::Media::MediaPlaybackType::Music);
    auto music = updater.MusicProperties();
    if (music.Title() != WideFromUtf8(title)) {
      music.Title(WideFromUtf8(title));
    }
    if (music.Artist() != WideFromUtf8(artist)) {
      music.Artist(WideFromUtf8(artist));
    }
    if (music.AlbumTitle() != WideFromUtf8(album)) {
      music.AlbumTitle(WideFromUtf8(album));
    }

    // 封面是本地缓存文件，直接读磁盘，不再走一次网络。
    if (!artwork.empty() && artwork != last_artwork_) {
      LoadThumbnail(WideFromUtf8(artwork));
      last_artwork_ = artwork;
    }
    updater.Update();

    controls.PlaybackStatus(
        playing ? winrt::Windows::Media::MediaPlaybackStatus::Playing
                : winrt::Windows::Media::MediaPlaybackStatus::Paused);
    controls.IsEnabled(true);
    controls.IsNextEnabled(can_next);
    controls.IsPreviousEnabled(can_previous);
  } catch (const winrt::hresult_error&) {
    // 系统拒绝写入（例如面板被组策略关掉）时不该影响播放。
  }
}

void DesktopMedia::ApplyClear() {
  if (!available_) return;
  auto* state = StateOf(state_);
  if (state == nullptr) return;

  try {
    state->controls.PlaybackStatus(
        winrt::Windows::Media::MediaPlaybackStatus::Closed);
    state->updater.ClearAll();
    state->controls.IsEnabled(false);
  } catch (const winrt::hresult_error&) {
  }
  last_artwork_.clear();
  last_title_.clear();
  last_artist_.clear();
}

void DesktopMedia::LoadThumbnail(const std::wstring& path) {
  auto* state = StateOf(state_);
  if (state == nullptr || path.empty()) return;

  // 用 file:// URI 让系统自己去读图，全程不阻塞 UI 线程。
  //
  // 这里踩过两个坑：
  //  - StorageFile::GetFileFromPathAsync(...).get() 会在 UI 线程上死锁，
  //    因为它等的是同一线程继续泵消息才能完成的异步操作；
  //  - DataWriter + StoreAsync().get() 同理。
  // 封面只有几十 KB，但一旦死锁整个界面就卡住，代价完全不成比例。
  try {
    std::wstring normalized = path;
    std::replace(normalized.begin(), normalized.end(), L'\\', L'/');
    if (normalized.rfind(L"file:///", 0) != 0) {
      normalized = L"file:///" + normalized;
    }
    state->updater.Thumbnail(
        winrt::Windows::Storage::Streams::RandomAccessStreamReference::
            CreateFromUri(winrt::Windows::Foundation::Uri(normalized)));
  } catch (const winrt::hresult_error&) {
    // 封面读不到就只是没有封面，不要连元数据一起放弃。
  }
}

bool DesktopMedia::HandleWindowMessage(UINT message, WPARAM wparam) {
  if (message != kMediaCommandMessage) return false;
  switch (static_cast<MediaButtonCommand>(wparam)) {
    case MediaButtonCommand::kPlay:
      SendCommand("play");
      break;
    case MediaButtonCommand::kPause:
      SendCommand("pause");
      break;
    case MediaButtonCommand::kNext:
      SendCommand("next");
      break;
    case MediaButtonCommand::kPrevious:
      SendCommand("previous");
      break;
    case MediaButtonCommand::kStop:
      SendCommand("stop");
      break;
    default:
      break;
  }
  return true;
}

void DesktopMedia::SendCommand(const std::string& command) {
  if (!channel_) return;
  channel_->InvokeMethod(command,
                         std::make_unique<EncodableValue>());
}

void DesktopMedia::SendIntCommand(const std::string& command, int64_t value) {
  if (!channel_) return;
  channel_->InvokeMethod(command, std::make_unique<EncodableValue>(value));
}
