/// 跨设备同步的设置目录。
///
/// 同步链路的两个入口都吃「一个键 = 一个字符串」：`setting.set` 事件
/// （`payload.value`）与快照里的 `settings` 映射。所以每个可同步项最终都要
/// 落成字符串——标量直接 `toString()`，结构化设置编码成紧凑 JSON。
///
/// 这里集中登记能同步什么、不能同步什么，而不是散在 provider 的 `ref.listen`
/// 里逐项判断。加一项设置只需要在 [_SyncableSetting] 里加一条：
///
/// * [SyncSettingKind.toggle] —— 布尔开关，存 `'true'` / `'false'`。
/// * [SyncSettingKind.choice] —— 有限枚举，存稳定字符串（不是 `index`，
///   否则以后往枚举中间插一个值就会把老用户的设置读错）。音质是唯一的
///   例外：它在本地持久化时本来就存 `index`（`setInt`），同步沿用同一个
///   表示，回灌时不用再做一次映射；新增档位只往末尾追加，顺序不会变。
/// * [SyncSettingKind.number] —— 数值档位，存十进制字符串。
/// * [SyncSettingKind.json] —— 一小组总是同时读取的属性，存紧凑 JSON。
///
/// **不能同步的几类，理由各不相同：**
///
/// * `theme_mode` —— 本地偏好。白天用浅色、晚上用深色的用户不该被另一台
///   设备改掉；同步页也一直把它排除在外。
/// * 音量、播放倍速/音调/淡入淡出、歌词偏移 —— 播放会话状态。音量尤其：
///   把 A 设备听歌时调到的 20% 推到 B 设备，用户会以为「怎么突然没声了」。
/// * 桌面歌词窗口的位置/锁定、强制横屏、车机偏好 —— 绑定当前设备的形态
///   （有没有桌面窗口、是不是横屏车机），跨设备照搬只会得到错误布局。
/// * 下载目录、被墙/自建服务的地址（NAS、Subsonic、AI BaseURL）与任何凭据
///   —— 路径和服务地址是设备本地环境，密钥类更不该离开本机。
/// * 均衡器 —— 见 [kEqualizerSyncKey] 的说明：它记录的是「这副耳机在这台
///   设备的扬声器/输出上」的补偿，跨设备搬过去通常是错的。
library;

/// 同步项的数据形态。决定 [SyncableSetting.decode] 怎么校验。
enum SyncSettingKind {
  /// 布尔开关。
  toggle,

  /// 有限枚举，存稳定字符串。
  choice,

  /// 数值档位。
  number,

  /// 一个紧凑 JSON 对象。
  json,
}

/// 一项可跨设备同步的设置。
final class SyncableSetting {
  const SyncableSetting({
    required this.key,
    required this.label,
    required this.kind,
    this.allowedValues,
  });

  /// 同步键，也是本地持久化时用的键名（保持一致，便于排查）。
  final String key;

  /// 同步页展示用的中文名。
  final String label;

  final SyncSettingKind kind;

  /// [SyncSettingKind.choice] 的合法取值集合；其它形态为 null。
  final Set<String>? allowedValues;

  /// 校验来自云端的原始字符串。
  ///
  /// 远端数据可能来自更老或更新的客户端，也可能被手工改过。返回 null 表示
  /// 「不认识这个值」，调用方应当忽略这次赋值而不是写入一个坏值。
  String? decode(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    switch (kind) {
      case SyncSettingKind.toggle:
        if (value == 'true' || value == 'false') return value;
        return null;
      case SyncSettingKind.choice:
        final allowed = allowedValues;
        // 没有固定白名单的枚举（如默认搜索来源，合法取值随用户导入的平台
        // 变化）这里只保证非空，具体合法性交给各自的 setter 判断：那些
        // setter 本来就会丢弃不认识的值，比在这里写死一份会过期的清单可靠。
        if (allowed == null) return value;
        return allowed.contains(value) ? value : null;
      case SyncSettingKind.number:
        final parsed = double.tryParse(value);
        if (parsed == null) return null;
        // 整数字段（预缓存曲目数、歌词入场动画）收到 `"3.0"` 也算合法：
        // 别的客户端可能用 double 序列化整数，这里统一收成 `3` 再交给
        // 只认 int 的 setter，避免「值看着合法却被静默丢弃」。
        if (parsed == parsed.roundToDouble()) {
          return parsed.toInt().toString();
        }
        return value;
      case SyncSettingKind.json:
        // 具体形状交给各自的 fromJson 兜底；这里只保证非空。
        return value;
    }
  }
}

/// 均衡器的同步键。
///
/// 均衡器**不参与同步**，这个常量留在目录里是为了让「为什么不同步」有一个
/// 明确的落点：它是针对「当前这套输出设备」的频响补偿。同一个人在两台设备
/// 上戴同一副耳机，接收端也未必是同一套（手机直推 vs 小尾巴 vs 车机），把
/// AutoEQ 参数搬过去可能反而更糟；而它体积又最大（10 个 biquad + 48 点曲线
/// 约 1.2 KB），是最容易把 `setting.set` 顶到 4096 上限的一项。
const String kEqualizerSyncKey = 'equalizer_settings_v1';

/// 全部可同步项的登记表。顺序即同步页的展示顺序。
const List<SyncableSetting> kSyncableSettings = <SyncableSetting>[
  SyncableSetting(
    key: 'audio_quality',
    label: '默认音质',
    kind: SyncSettingKind.choice,
    allowedValues: {'0', '1', '2', '3', '4'},
  ),
  SyncableSetting(
    key: 'download_quality',
    label: '下载音质',
    kind: SyncSettingKind.choice,
    allowedValues: {'0', '1', '2', '3', '4'},
  ),
  SyncableSetting(
    key: 'wifi_only_download',
    label: '仅 Wi-Fi 下载',
    kind: SyncSettingKind.toggle,
  ),
  SyncableSetting(
    key: 'auto_resume_playback',
    label: '启动时恢复上次播放',
    kind: SyncSettingKind.toggle,
  ),
  SyncableSetting(
    key: 'default_search_platform',
    label: '默认搜索来源',
    kind: SyncSettingKind.choice,
  ),
  SyncableSetting(
    key: 'app_language',
    label: '界面语言',
    kind: SyncSettingKind.choice,
    allowedValues: {'system', 'zh', 'en'},
  ),
  SyncableSetting(
    key: 'app_accent_color',
    label: '主题强调色',
    kind: SyncSettingKind.number,
  ),
  SyncableSetting(
    key: 'accent_follows_cover',
    label: '主题色跟随封面',
    kind: SyncSettingKind.toggle,
  ),
  SyncableSetting(
    key: 'glass_surface_opacity',
    label: '界面不透明度',
    kind: SyncSettingKind.number,
  ),
  SyncableSetting(
    key: 'glass_surface_blur',
    label: '界面虚化',
    kind: SyncSettingKind.number,
  ),
  SyncableSetting(
    key: 'liquid_glass_enabled',
    label: '液态玻璃材质',
    kind: SyncSettingKind.toggle,
  ),
  SyncableSetting(
    key: 'player_backdrop_blur',
    label: '播放页背景虚化',
    kind: SyncSettingKind.number,
  ),
  SyncableSetting(
    key: 'player_backdrop_scrim',
    label: '播放页背景遮罩',
    kind: SyncSettingKind.number,
  ),
  SyncableSetting(
    key: 'player_flowing_backdrop',
    label: '播放页背景漂移',
    kind: SyncSettingKind.toggle,
  ),
  SyncableSetting(
    key: 'replay_gain_enabled',
    label: '响度均衡',
    kind: SyncSettingKind.toggle,
  ),
  SyncableSetting(
    key: 'skip_silence_enabled',
    label: '跳过静音',
    kind: SyncSettingKind.toggle,
  ),
  SyncableSetting(
    key: 'lock_screen_lyric_enabled',
    label: '锁屏歌词',
    kind: SyncSettingKind.toggle,
  ),
  SyncableSetting(
    key: 'lyric_show_translation',
    label: '显示歌词翻译',
    kind: SyncSettingKind.toggle,
  ),
  SyncableSetting(
    key: 'lyric_scale',
    label: '歌词字号',
    kind: SyncSettingKind.number,
  ),
  SyncableSetting(
    key: 'lyric_align',
    label: '歌词纵向位置',
    kind: SyncSettingKind.number,
  ),
  SyncableSetting(
    key: 'lyric_blur',
    label: '歌词上下模糊',
    kind: SyncSettingKind.number,
  ),
  SyncableSetting(
    key: 'lyric_single_line_animation',
    label: '歌词入场动画',
    kind: SyncSettingKind.number,
  ),
  SyncableSetting(
    key: 'precache_recent_enabled',
    label: '常听预缓存',
    kind: SyncSettingKind.toggle,
  ),
  SyncableSetting(
    key: 'precache_recent_count',
    label: '预缓存曲目数',
    kind: SyncSettingKind.number,
  ),
  SyncableSetting(
    key: 'audio_enhancement_v1',
    label: '音频增强',
    kind: SyncSettingKind.json,
  ),
  SyncableSetting(
    key: 'player_spectrum_v1',
    label: '播放页频谱条',
    kind: SyncSettingKind.json,
  ),
  SyncableSetting(
    key: 'leaderboard_layout_v1',
    label: '榜单布局',
    kind: SyncSettingKind.json,
  ),
  SyncableSetting(
    key: 'home_quick_features_v2',
    label: '首页快捷功能',
    kind: SyncSettingKind.json,
  ),
];

/// 只在本机生效的设置键。同步层用它过滤 `ref.listen`，避免把设备偏好推上云。
///
/// 这里只列「确实会被写到本地、且确实不该同步」的键；同步页的说明文案也从
/// 这份清单派生，所以加键时顺手补一条注释说明为什么是本地的。
const Set<String> kLocalOnlySettingKeys = <String>{
  // 深/浅色是使用场景偏好（白天浅色、夜里深色），不该被另一台设备改掉。
  'theme_mode',
  // 下载目录是设备路径。
  'download_directory',
  // 悬浮窗、强制横屏、性能精简、车机模式都描述「这台设备长什么样」。
  'android_floating_player',
  'force_landscape',
  'simplify_effects',
  'car_mode_preference',
  // 播放会话状态：音量、倍速、音调、淡入淡出。
  'playback_volume',
  'playback_speed',
  'pitch_semitones',
  'playback_fade_enabled',
  // 歌词时间偏移按「这套输出链路」校准，换设备常需要重调。
  'lyric_offset_ms',
  // 桌面歌词窗口的存在性与位置只在一部分平台上有意义。
  'desktop_lyric_enabled',
  'desktop_lyric_locked',
  'desktop_lyric_font_size',
  'desktop_lyric_x',
  'desktop_lyric_y',
  // 自建服务地址与凭据：地址是内网/局域网环境，凭据更不该离开本机。
  'ai_config',
  'subsonic_config',
  'subsonic_servers',
  'emby_config',
  'emby_servers',
  'jellyfin_config',
  'jellyfin_servers',
  'plex_config',
  'plex_servers',
  'audiostation_config',
  'audiostation_servers',
  // 均衡器：针对当前输出设备的补偿，见 [kEqualizerSyncKey]。
  kEqualizerSyncKey,
};

/// 可同步键的集合，供快速判断。
final Set<String> kSyncableSettingKeys = {
  for (final setting in kSyncableSettings) setting.key,
};