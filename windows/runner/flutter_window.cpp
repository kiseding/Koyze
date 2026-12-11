#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "koyze/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() == "hideToTray") {
          if (HideToTray()) {
            result->Success();
          } else {
            result->Error("tray_unavailable", "Unable to create tray icon");
          }
        } else if (call.method_name() == "exitApplication") {
          result->Success();
          ExitApplication();
        } else if (call.method_name() == "startDragging") {
          ReleaseCapture();
          SendMessage(GetHandle(), WM_NCLBUTTONDOWN, HTCAPTION, 0);
          result->Success();
        } else if (call.method_name() == "minimize") {
          ShowWindow(GetHandle(), SW_MINIMIZE);
          result->Success();
        } else if (call.method_name() == "toggleMaximize") {
          ShowWindow(GetHandle(), IsZoomed(GetHandle()) ? SW_RESTORE : SW_MAXIMIZE);
          result->Success();
        } else if (call.method_name() == "closeWindow") {
          result->Success();
          SendMessage(GetHandle(), WM_CLOSE, 0, 0);
        } else {
          result->NotImplemented();
        }
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  // 系统媒体面板。放在 SetChildContent 之后：SMTC 需要窗口已经真正存在，
  // 否则 GetForWindow 会拿到一个还没被系统接纳的 HWND。
  desktop_media_ = std::make_unique<DesktopMedia>(
      flutter_controller_->engine()->messenger(), GetHandle());
  desktop_lyric_window_ = std::make_unique<DesktopLyricWindow>(
      flutter_controller_->engine()->messenger());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  // 先放掉 SMTC：它持有的 channel 引用引擎的 messenger，
  // 引擎一销毁就成悬空指针。
  desktop_lyric_window_.reset();
  desktop_media_.reset();

  if (window_channel_) {
    window_channel_->SetMethodCallHandler(nullptr);
  }
  window_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::OnCloseRequested() {
  if (window_channel_) {
    window_channel_->InvokeMethod(
        "closeRequested", std::make_unique<flutter::EncodableValue>());
    return;
  }
  Win32Window::OnCloseRequested();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  if (desktop_media_ && desktop_media_->HandleWindowMessage(message, wparam)) {
    return 0;
  }

  if (message == WM_SIZE && window_channel_) {
    const bool maximized = wparam == SIZE_MAXIMIZED;
    window_channel_->InvokeMethod(
        "windowState",
        std::make_unique<flutter::EncodableValue>(maximized));
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
