// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get home => '首页';

  @override
  String get charts => '榜单';

  @override
  String get playlists => '歌单';

  @override
  String get settings => '设置';

  @override
  String get sync => '同步';

  @override
  String get cloudAccount => '云端账号';

  @override
  String get cloudAccountSubtitle => '同步收藏、歌单、设置和自定义源';

  @override
  String get advanced => '高级功能';

  @override
  String get localLibrary => '本地音乐目录';

  @override
  String get localLibrarySubtitle => '';

  @override
  String get customSources => '自定义源';

  @override
  String get customSourcesSubtitle => '';

  @override
  String get customSourcesEmpty => '尚未添加音源';

  @override
  String customSourcesCount(Object count) {
    return '已接入 $count 个音源';
  }

  @override
  String get nasServer => 'NAS 音乐服务器';

  @override
  String get sources => '音源';

  @override
  String get musicLibrary => '音乐库';

  @override
  String get libraryAndSources => '曲库与音源';

  @override
  String get pasteAction => '粘贴';

  @override
  String get playback => '播放';

  @override
  String get audioQuality => '播放音质';

  @override
  String get chooseQuality => '选择音质';

  @override
  String get equalizer => '均衡器';

  @override
  String get sleepTimer => '睡眠定时';

  @override
  String get cancel => '取消';

  @override
  String get sleepTimerCancelled => '已取消睡眠定时';

  @override
  String get autoResume => '自动恢复播放';

  @override
  String get autoResumeSubtitle => '启动时续播上次的歌曲';

  @override
  String get floatingPlayer => '悬浮窗';

  @override
  String get floatingPlayerSubtitle => '在其他应用上显示播放控件';

  @override
  String get floatingPlayerPermission => '请允许显示在其他应用上层，然后返回 Koyze';

  @override
  String get forceLandscape => '强制横屏';

  @override
  String get forceLandscapeSubtitle => '';

  @override
  String get landscapeScale => '横屏缩放';

  @override
  String get landscapeScaleSubtitle => '仅在横屏下生效，可按屏幕尺寸切换显示比例';

  @override
  String get landscapeScaleAuto => '自动';

  @override
  String get landscapeScaleDescAuto => '跟随设备默认比例（推荐普通手机与平板）';

  @override
  String get landscapeScaleDesc10 => '原生宽视野，车机大屏视野最广';

  @override
  String get landscapeScaleDesc15 => '标准放大，车机驾驶触控更舒适';

  @override
  String get landscapeScaleDesc20 => '超大字体，极简驾驶触控模式';

  @override
  String get landscapeScaleUnsupported => '当前屏幕高度不足，暂不支持此倍率';

  @override
  String get simplifyEffects => '关闭特效';

  @override
  String get simplifyEffectsSubtitle => '停用模糊、透明和动效（低内存默认开启）';

  @override
  String get defaultSearchPlatform => '默认搜索平台';

  @override
  String get listeningStats => '听歌统计';

  @override
  String get listeningStatsSubtitle => '播放历史 · Top 排行 · 热力图';

  @override
  String get appearance => '外观';

  @override
  String get language => '语言';

  @override
  String get darkMode => '深色';

  @override
  String get darkModeSubtitle => '';

  @override
  String get themeModeRow => '主题';

  @override
  String get lightMode => '浅色';

  @override
  String get lightModeSubtitle => '';

  @override
  String get followSystem => '跟随系统';

  @override
  String get followSystemThemeSubtitle => '';

  @override
  String get followSystemLanguageSubtitle => '跟随设备的中英文设置';

  @override
  String get themeColor => '强调色';

  @override
  String get themeColorSubtitle => '';

  @override
  String get playerBackdrop => '全屏播放器背景';

  @override
  String get playerBackdropSubtitle => '封面的虚化与压暗程度';

  @override
  String get playerBackdropBlur => '背景模糊';

  @override
  String get playerBackdropScrim => '遮罩透明度';

  @override
  String get backdropBlurShort => '虚化';

  @override
  String get backdropScrimShort => '压暗';

  @override
  String get glassEffect => '界面质感';

  @override
  String glassEffectSummary(int opacity, int blur) {
    return '不透明度 $opacity% · 虚化 $blur%';
  }

  @override
  String get glassEffectHint => '拖动滑杆，上方预览会跟着变';

  @override
  String get glassOpacity => '界面不透明度';

  @override
  String get glassOpacitySubtitle => '100% 不透明，数值越低越透';

  @override
  String get glassBlur => '虚化';

  @override
  String get glassBlurSubtitle => '0% 不模糊，数值越高越模糊';

  @override
  String get liquidGlass => '液态玻璃';

  @override
  String get liquidGlassSubtitle => '边缘折射、色散与高光，玻璃更透亮';

  @override
  String get liquidGlassUnavailable => '当前渲染后端不支持，已退回普通毛玻璃';

  @override
  String get playerBackdropPreviewEmpty => '没有正在播放的歌曲';

  @override
  String get resetToDefault => '恢复默认';

  @override
  String get general => '通用';

  @override
  String get downloads => '下载';

  @override
  String get downloadManager => '下载管理';

  @override
  String get downloadManagerSubtitle => '';

  @override
  String get wifiOnly => '仅 Wi-Fi 下载';

  @override
  String get wifiOnlySubtitle => '';

  @override
  String get downloadQuality => '下载音质';

  @override
  String get chooseDownloadQuality => '选择下载音质';

  @override
  String get downloadDirectory => '下载目录';

  @override
  String get downloadDirectorySubtitle => '选择下载的歌曲保存到哪个文件夹';

  @override
  String get downloadDirectoryCurrent => '当前目录';

  @override
  String get downloadDirectoryDefaultLocation => '默认位置';

  @override
  String get downloadDirectoryExportMoved => '要往外拿，到「本地音乐设置」里的「导出已下载的歌」。';

  @override
  String get downloadDirectoryNote => '仅新下载使用新目录，已下载的文件不移动。';

  @override
  String get downloadDirectoryChoose => '选择文件夹';

  @override
  String get downloadDirectoryPickerTitle => '选择下载目录';

  @override
  String get downloadDirectoryChanged => '下载目录已更新';

  @override
  String get downloadDirectoryRestored => '已恢复默认下载目录';

  @override
  String get downloadDirectoryNotWritable => '这个位置无法写入，请换一个文件夹';

  @override
  String get downloadDirectoryUnsupported => '这个位置不能用作下载目录，请选择本机文件夹';

  @override
  String get downloadDirectoryFallbackActive =>
      '你选的目录这次没能打开，已临时改用默认目录。重新选择一次即可恢复。';

  @override
  String get downloadDirectoryUnavailable => '所选目录不可用';

  @override
  String get downloadLocation => '下载目录';

  @override
  String get downloadLocationSubtitle => '把下载的歌导出到系统的「下载」文件夹';

  @override
  String get downloadLocationPrivate => '应用私有目录';

  @override
  String get downloadLocationBody =>
      '受系统限制，下载的歌先存在应用自己的目录里，文件管理器看不到。导出会在系统的「下载」文件夹里放一份副本，原文件不动。';

  @override
  String get downloadLocationBodyAndroid =>
      'Android 不允许应用随意写公共文件夹，所以歌先存在应用自己的目录里。导出会在「下载/Koyze」放一份副本，原文件不动，卸载应用也不会删掉。';

  @override
  String get downloadLocationBodyIos =>
      'iOS 的应用之间互相隔离，歌先存在应用自己的目录里。导出时你可以在「文件」App 里挑一个文件夹存放副本，之后会沿用这次的选择。';

  @override
  String downloadLocationExportCount(int count) {
    return '$count 首可导出';
  }

  @override
  String get downloadLocationExport => '导出已下载的歌';

  @override
  String get downloadLocationExporting => '正在导出…';

  @override
  String get downloadLocationEmpty => '还没有下载完成的歌';

  @override
  String downloadLocationExported(int count) {
    return '已导出 $count 首到「下载」';
  }

  @override
  String downloadLocationPartial(int done, int failed) {
    return '导出完成：成功 $done 首，失败 $failed 首';
  }

  @override
  String get downloadLocationCancelled => '已取消导出';

  @override
  String get downloadLocationFailed => '导出失败，请稍后重试';

  @override
  String get data => '数据';

  @override
  String get dataAndSync => '数据与同步';

  @override
  String get backup => '备份数据';

  @override
  String get backupSubtitle => '导出歌单、评分、平台与设置等数据到文件';

  @override
  String get restore => '恢复数据';

  @override
  String get restoreSubtitle => '用备份覆盖对应的歌单、评分与设置';

  @override
  String get clearCache => '清除缓存';

  @override
  String get clearCacheSubtitle => '播放缓存、封面缓存和临时文件';

  @override
  String get about => '关于';

  @override
  String get version => '版本';

  @override
  String get deviceUuid => '设备 UUID';

  @override
  String get loading => '读取中…';

  @override
  String get deviceUuidCopied => '完整设备 UUID 已复制';

  @override
  String get diagnostics => '实时诊断日志';

  @override
  String get diagnosticsSubtitle => '仅面板打开时记录，关闭后清除';

  @override
  String get volume => '音量';

  @override
  String get mute => '静音';

  @override
  String get unmute => '取消静音';

  @override
  String get download => '下载';

  @override
  String get addedToDownloads => '已添加到下载队列';

  @override
  String get downloadFailed => '添加下载失败';

  @override
  String get exportBackupTitle => '导出 Koyze 备份';

  @override
  String get restoreSucceeded => '数据恢复成功';

  @override
  String get chooseCache => '选择要清除的内容';

  @override
  String get selectAll => '全选';

  @override
  String get playbackCache => '歌曲播放缓存';

  @override
  String get playbackCacheSubtitle => '自动缓存的歌曲文件';

  @override
  String get artworkCache => '封面缓存';

  @override
  String get artworkCacheSubtitle => '专辑封面缓存';

  @override
  String get tempFiles => '临时文件';

  @override
  String get tempFilesSubtitle => '系统临时文件';

  @override
  String get cacheKeepNote => '手动下载的歌曲不会被删除；正在播放的歌曲缓存会安全保留。';

  @override
  String get clear => '清除';

  @override
  String get cacheCleared => '所选缓存已清除';

  @override
  String get cancelSleepTimer => '取消睡眠定时';

  @override
  String get chineseInterface => '中文界面';

  @override
  String get englishInterface => '英文界面';

  @override
  String get shortcuts => '快捷功能';

  @override
  String get shortcutSettings => '快捷功能设置';

  @override
  String get closeShortcutSettings => '关闭快捷功能设置';

  @override
  String get searchSongsHint => '搜索歌曲、歌手、歌单...';

  @override
  String get heroCardSettings => '首页大卡片设置';

  @override
  String get heroCardSettingsAction => '设置首页大卡片';

  @override
  String get heroCardActionShort => '卡片';

  @override
  String get closeHeroCardSettings => '关闭首页大卡片设置';

  @override
  String get heroCardHint => '首页大卡片只能启用一张';

  @override
  String get heroPlayMode => '右侧按钮播放模式';

  @override
  String get heroPlayModeHint => '仅影响首页卡片';

  @override
  String get favorites => '收藏列表';

  @override
  String get forYou => '猜你喜欢';

  @override
  String get aiRecommend => '让 AI 改进猜你喜欢';

  @override
  String get localMusic => '本地音乐';

  @override
  String get nasLibrary => 'NAS 乐库';

  @override
  String get recentPlays => '最近播放';

  @override
  String get playInOrder => '顺序播放';

  @override
  String get shufflePlay => '随机播放';

  @override
  String get repeatOne => '单曲循环';

  @override
  String get playInOrderHint => '播完回到第一首';

  @override
  String get shufflePlayHint => '每首播完随机选下一首';

  @override
  String get repeatOneHint => '只循环当前歌曲';

  @override
  String get noFavoritesYet => '还没有收藏歌曲';

  @override
  String get recommendAfterFavorites => '收藏歌曲后为你推荐';

  @override
  String get heroRecentEmpty => '还没有播放记录';

  @override
  String get chooseFolderToScan => '选择文件夹扫描设备歌曲';

  @override
  String get nasHosts => 'Navidrome / Emby / Plex / 群晖';

  @override
  String get loadSongsFailed => '加载歌曲失败';

  @override
  String get playFailed => '播放失败';

  @override
  String get noSongsOnServer => '服务器上还没有歌曲';

  @override
  String get retry => '重试';

  @override
  String get otherPlatform => '其他';

  @override
  String get featured => '精选';

  @override
  String get noChartData => '暂无排行榜数据';

  @override
  String get chartsHidden => '已隐藏全部榜单\n点击右上角设置恢复';

  @override
  String get chartSettings => '榜单设置';

  @override
  String get chartSettingsShort => '管理';

  @override
  String chartVisibilityRatio(int visible, int total) {
    return '已显示 $visible / $total';
  }

  @override
  String get chartSettingsHint => '重新勾选即可恢复隐藏的榜单。';

  @override
  String get refreshCharts => '刷新榜单';

  @override
  String get otherCharts => '其他榜单';

  @override
  String get moreCharts => '更多榜单';

  @override
  String chartSongCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 首',
    );
    return '$_temp0';
  }

  @override
  String get noSongData => '暂无歌曲数据';

  @override
  String get showAll => '全部显示';

  @override
  String get back => '返回';

  @override
  String get defaultFirst => '默认优先';

  @override
  String get importPlaylist => '导入歌单';

  @override
  String get newPlaylist => '新建歌单';

  @override
  String get searchLibraryHint => '在库中搜索歌曲/歌单';

  @override
  String get clearSearch => '清除搜索内容';

  @override
  String get clearResults => '清空';

  @override
  String get customPlaylists => '自定义歌单';

  @override
  String get sortPlaylists => '排序歌单';

  @override
  String get nothingMatched => '未找到匹配的歌曲或歌单';

  @override
  String get createPlaylist => '创建歌单';

  @override
  String get playlistName => '歌单名称';

  @override
  String get descriptionOptional => '描述（可选）';

  @override
  String get create => '创建';

  @override
  String get editPlaylist => '编辑歌单';

  @override
  String get save => '保存';

  @override
  String get sortBy => '排序方式';

  @override
  String get recentlyAdded => '最近添加';

  @override
  String get sortByName => '名称排序';

  @override
  String get sortByCount => '歌曲数量';

  @override
  String get pastePlaylistLink => '粘贴分享链接或输入歌单 ID';

  @override
  String get closeImport => '关闭导入歌单';

  @override
  String get sourcePlatform => '来源平台';

  @override
  String get playlistLinkOrId => '歌单链接或 ID';

  @override
  String get enterLinkOrId => '请输入链接或 ID';

  @override
  String get importAction => '导入';

  @override
  String get parsingPlaylist => '正在解析歌单…';

  @override
  String get parsePlaylist => '解析歌单';

  @override
  String get addAllToFavorites => '全部添加到收藏列表';

  @override
  String get addFailed => '添加失败';

  @override
  String get alreadyInFavorites => '所有歌曲已在收藏列表中';

  @override
  String get deletePlaylist => '删除歌单';

  @override
  String get deleteFailed => '删除失败';

  @override
  String get createFailed => '创建失败';

  @override
  String get saveFailed => '保存失败';

  @override
  String get choosePlatform => '选择平台';

  @override
  String get platform => '平台';

  @override
  String get importTabLink => '链接';

  @override
  String get importTabFile => '文件';

  @override
  String get playlistImportNoPlatforms => '请先导入声明歌单能力的平台 JSON 配置';

  @override
  String get importM3uHint => '选择设备上的文本歌单';

  @override
  String get importM3uPick => '选择歌单文件';

  @override
  String get importM3uPickHint => '请选择文本歌单，不能选择音频文件。';

  @override
  String get importM3uOnlyLocal => '只匹配本地曲库中已有的歌曲，不会在线搜索';

  @override
  String get importFileIsAudio =>
      '这是音频文件，不是歌单。请选择 M3U、PLS、XSPF、WPL 或 TXT 文本歌单。';

  @override
  String get importFileBinary => '无法读取该文件，请选择文本歌单。';

  @override
  String get importFileEmpty => '歌单里没有可识别的曲目';

  @override
  String get importFileMalformed => '歌单格式无法解析，请确认文件完整';

  @override
  String get searchFieldHint => '搜索歌曲、歌单...';

  @override
  String get searchAction => '搜索';

  @override
  String get noResults => '无结果';

  @override
  String get searchEmptyHint => '换个关键词，或切换到其他平台再试';

  @override
  String get searchPlaylistEmptyHint => '换个关键词，或切换到声明了歌单检索的来源再试';

  @override
  String get searchErrorTitle => '搜索暂时不可用';

  @override
  String get searchAllSources => '搜索全部平台';

  @override
  String get viewAll => '查看全部';

  @override
  String get loadMore => '加载更多';

  @override
  String get localTag => '本地';

  @override
  String searchFeedEnd(int count) {
    return '— 到底了 · 共 $count 条结果 —';
  }

  @override
  String get onlineMusic => '网络音乐';

  @override
  String get slideForMore => '滑动加载更多';

  @override
  String get moreActions => '更多操作';

  @override
  String get searchHistory => '搜索历史';

  @override
  String get clearHistory => '清空';

  @override
  String get hotSearch => '热搜榜';

  @override
  String get loadingEllipsis => '加载中...';

  @override
  String get playNow => '立即播放';

  @override
  String get addToPlaylist => '添加到歌单';

  @override
  String get favorite => '收藏';

  @override
  String get unfavorite => '取消收藏';

  @override
  String get favoriteFailed => '收藏失败';

  @override
  String get playbackProgress => '播放进度';

  @override
  String get nothingPlaying => '暂无播放内容';

  @override
  String get unknownQuality => '未知音质';

  @override
  String get resolvingQuality => '解析中…';

  @override
  String get collapsePlayer => '收起播放器';

  @override
  String get backToArtwork => '返回封面';

  @override
  String get nowPlaying => '正在播放';

  @override
  String get lyrics => '歌词';

  @override
  String get more => '更多';

  @override
  String get openLyrics => '打开歌词';

  @override
  String get playMode => '播放模式';

  @override
  String get previous => '上一首';

  @override
  String get next => '下一首';

  @override
  String get queue => '播放队列';

  @override
  String get dislikeAndSkip => '不喜欢并跳过';

  @override
  String get dislikedNote => '已标记不喜欢，后续播放会自动跳过';

  @override
  String get dislikeFailed => '标记不喜欢失败';

  @override
  String get queueLoadFailed => '完整列表加载失败，显示当前队列';

  @override
  String get queueEmpty => '播放列表为空';

  @override
  String get playlistMissing => '歌单不存在';

  @override
  String get exitMultiSelect => '退出多选';

  @override
  String get cancelEdit => '取消编辑';

  @override
  String get deselectAll => '取消全选';

  @override
  String get downloadSelected => '下载已选歌曲';

  @override
  String get unfavoriteSelected => '取消收藏已选歌曲';

  @override
  String get playAll => '播放全部';

  @override
  String get alreadyFavorited => '歌曲已在收藏中';

  @override
  String get actionFailedShort => '操作失败';

  @override
  String get favoriteAll => '收藏所有';

  @override
  String get editInfo => '编辑信息';

  @override
  String get manualSort => '手动排序';

  @override
  String get sortByTitle => '按歌名排序';

  @override
  String get sortByArtist => '按歌手排序';

  @override
  String get sortByDuration => '按时长排序';

  @override
  String get duplicateSongs => '重复歌曲';

  @override
  String get clearFavorites => '清空收藏';

  @override
  String get noSongs => '暂无歌曲';

  @override
  String get addLocalMusicFolder => '添加文件夹';

  @override
  String get localArtworkMissingTitle => '补全本地音乐封面';

  @override
  String get localArtworkMissingBody => '部分本地音乐缺少封面，前往本地音乐设置运行刮削？';

  @override
  String get goToLocalMusic => '前往';

  @override
  String get dontRemindAgain => '不再提示';

  @override
  String get locateFailed => '定位歌曲失败';

  @override
  String get play => '播放';

  @override
  String get removeFromPlaylist => '从歌单移除';

  @override
  String get removeFailed => '移除失败';

  @override
  String get nothingSelectedToDownload => '没有可下载的已选歌曲';

  @override
  String get nothingSelectedToUnfavorite => '没有可取消收藏的已选歌曲';

  @override
  String get unfavoriteFailed => '取消收藏失败';

  @override
  String get descriptionLabel => '描述';

  @override
  String get clearFavoritesTitle => '清空收藏？';

  @override
  String get confirmClear => '确认清空';

  @override
  String get favoritesAlreadyEmpty => '收藏列表已为空';

  @override
  String get delete => '删除';

  @override
  String get close => '关闭';

  @override
  String get pause => '暂停';

  @override
  String get refresh => '刷新';

  @override
  String get connect => '连接';

  @override
  String get reset => '重置';

  @override
  String get remove => '移除';

  @override
  String get start => '开始';

  @override
  String get log => '日志';

  @override
  String get edit => '编辑';

  @override
  String get export => '导出';

  @override
  String get customPreset => '自定义';

  @override
  String get presets => '预设';

  @override
  String get pauseAll => '暂停全部';

  @override
  String get waiting => '等待中';

  @override
  String get done => '已完成';

  @override
  String get all => '全部';

  @override
  String get username => '用户名';

  @override
  String get password => '密码';

  @override
  String get login => '登录';

  @override
  String get register => '注册';

  @override
  String get pleaseWait => '请稍候…';

  @override
  String get notice => '提示';

  @override
  String get success => '成功';

  @override
  String get warning => '警告';

  @override
  String get error => '错误';

  @override
  String get dismissNotification => '关闭通知';

  @override
  String get somethingWentWrong => '出错了';

  @override
  String get notPlaying => '未在播放';

  @override
  String get noLyrics => '无歌词';

  @override
  String get openNowPlaying => '打开正在播放';

  @override
  String get previousPage => '上一页';

  @override
  String get nextPage => '下一页';

  @override
  String get choosePage => '选择页码';

  @override
  String get preparingApp => '正在准备 Koyze';

  @override
  String get startupFailed => '应用初始化失败';

  @override
  String get startupLoading => '正在加载本地数据和播放服务…';

  @override
  String get retryStartup => '重试启动';

  @override
  String get lyricsLoading => '正在加载歌词';

  @override
  String get fetchingLyrics => '正在获取歌词内容';

  @override
  String get lyricsFailed => '歌词加载失败';

  @override
  String get checkNetwork => '请检查网络连接后重试';

  @override
  String get lyricsEmpty => '暂无歌词';

  @override
  String get lyricsUnavailable => '该歌曲暂时没有可用的歌词文件';

  @override
  String get searchLyrics => '搜索歌词';

  @override
  String get equalizerUnavailable => '当前平台不支持均衡器';

  @override
  String get equalizerUnavailableBody =>
      '均衡器需要播放引擎开放音频特效通道。iOS / macOS 的 AVPlayer 与 Windows 的 Media Foundation 都没有暴露这一层，因此这里无法生效。';

  @override
  String get equalizerEngineFallback => '均衡器不可用：音频引擎已回退';

  @override
  String get equalizerEngineFallbackBody =>
      '本平台本应通过 libmpv 支持均衡器，但当前运行的是 just_audio 回退路径——通常是 libmpv 没能加载。重新安装完整包，或在反馈中附上启动日志里的 mpv 相关行，可以定位到具体原因。';

  @override
  String get equalizerHint => '按频段调整播放音色，对所有音源生效';

  @override
  String get unavailableOnPlatform => '当前平台不可用';

  @override
  String get gainDb => '增益（dB）';

  @override
  String get enableEqualizerToAdjust => '开启均衡器后可调节';

  @override
  String get bandsPending => '播放器尚未连接，暂按常见 5 段展示；开始播放后会自动读取设备频段';

  @override
  String get localMusicSettings => '本地音乐设置';

  @override
  String get rescan => '重新扫描';

  @override
  String get rescanEntryTitle => '刷新并刮削';

  @override
  String get rescanEntrySubtitle => '更新本地音乐曲库';

  @override
  String get noLocalSongs => '还没有本地歌曲\n添加文件夹或等待下载完成后自动扫描';

  @override
  String get localLibraryTitle => '本地音乐库';

  @override
  String get folderPickerHint => '添加音乐文件夹';

  @override
  String get androidMediaStore => 'Android MediaStore · 默认优先扫描';

  @override
  String get writeTags => '注入tag（实验性）';

  @override
  String get writeTagsHint => '把匹配到的信息写回歌曲文件';

  @override
  String get pickFolderFailed => '选择音乐文件夹失败';

  @override
  String get chooseMusicFolder => '选择音乐文件夹';

  @override
  String get chooseFolderFailed => '选择文件夹失败';

  @override
  String get safImporting => 'SAF 正在导入音乐文件夹…';

  @override
  String get scanAndroidFailed => '扫描 Android 音乐文件夹失败';

  @override
  String get mediaStoreScanning => '正在通过 Android MediaStore 扫描本地音乐…';

  @override
  String get mediaStoreEmpty => 'MediaStore 未返回音频';

  @override
  String get tryingAllFiles => 'MediaStore 不可用，正在尝试全部文件访问权限…';

  @override
  String get openingSaf => '全部文件访问不可用，正在打开 SAF 目录授权…';

  @override
  String get androidAccessDenied => '未获得可用的 Android 本地音乐访问权限';

  @override
  String get androidAuthFailed => 'Android 本地音乐授权失败';

  @override
  String get matchingOnline => '正在匹配在线歌曲（刮削）…';

  @override
  String get scanFailed => '扫描失败';

  @override
  String get noLocalSources => '还没有配置本地音乐来源';

  @override
  String get rescanning => '正在重新扫描本地音乐来源…';

  @override
  String get rescanFailed => '重新扫描失败';

  @override
  String get noWritableSongs => '没有可写入的本地歌曲';

  @override
  String get writingTags => '正在尝试写回原文件标签…';

  @override
  String get noTagsToWrite => '没有可写回的刮削标签';

  @override
  String get writeTagsFailed => '写回标签失败';

  @override
  String get folderRemoved => '已移除文件夹';

  @override
  String get downloadsTitle => '下载管理';

  @override
  String get deleteFinishedDownloads => '删除已完成下载';

  @override
  String get clearFailedTasks => '清理失败任务';

  @override
  String get noDownloadTasks => '暂无下载任务';

  @override
  String get noTasks => '暂无任务';

  @override
  String get downloadSpeed => '下载速度';

  @override
  String get downloaded => '已下载';

  @override
  String get linkExpired => '链接失效，下载失败';

  @override
  String get deleteFiles => '删除文件';

  @override
  String get clearFailedAction => '清理';

  @override
  String get listeningStatsEmpty => '暂无播放数据';

  @override
  String get statsPosterGenerate => '生成听歌海报';

  @override
  String get statsPosterTitle => 'Koyze · 听歌报告';

  @override
  String get statsPosterPeriodWeek => '本周';

  @override
  String get statsPosterPeriodMonth => '本月';

  @override
  String get statsPosterPeriodYear => '今年';

  @override
  String get statsPosterPeriodAll => '全部';

  @override
  String statsPosterHoursMinutes(Object h, Object m) {
    return '$h 小时 $m 分钟';
  }

  @override
  String statsPosterFacts(Object days, Object songs) {
    return '$days 天有收听 · $songs 首歌';
  }

  @override
  String statsPosterFavoriteHour(Object hour) {
    return '最爱 $hour 点听歌';
  }

  @override
  String get statsPosterTopSongs => '最常听的歌曲';

  @override
  String get statsPosterTopArtist => '最常听的歌手';

  @override
  String get statsPosterHourChart => '一天中的收听分布';

  @override
  String get statsPosterSaved => '海报已保存';

  @override
  String get listeningStatsEmptyHint => '多听几首歌，这里会生成你的听歌报告';

  @override
  String get playCount => '播放次数';

  @override
  String get listenTime => '听歌时长';

  @override
  String get activeDays => '活跃天数';

  @override
  String get trackCount => '单曲数';

  @override
  String get dailyPlays => '每日播放';

  @override
  String get songs => '歌曲';

  @override
  String get artists => '艺术家';

  @override
  String get albums => '专辑';

  @override
  String get noData => '暂无数据';

  @override
  String get loadFailed => '加载失败';

  @override
  String get noDuplicateFavorites => '收藏列表没有重复歌曲';

  @override
  String get selectRecommended => '按推荐勾选';

  @override
  String get working => '处理中…';

  @override
  String get removeSelected => '移除已选';

  @override
  String get removeGroupSelected => '移除本组已选';

  @override
  String get keepSuggested => '推荐保留';

  @override
  String get hasLyricsMark => ' · 有歌词';

  @override
  String get addedToPlaylist => '已添加到歌单';

  @override
  String get playlistCreatedAndAdded => '已创建歌单并添加';

  @override
  String get collapseNewPlaylist => '收起新建歌单';

  @override
  String get newPlaylistName => '新歌单名称';

  @override
  String get basedOnFavorites => '根据你喜欢的音乐推荐';

  @override
  String get noRecommendations => '还没有推荐';

  @override
  String get recommendationsNeedFavorites => '“收藏列表”满 100 首后，将随机取样推荐 30 首歌曲';

  @override
  String get playlistEmpty => '歌单为空';

  @override
  String get playlistEmptyNas => '歌单是空的';

  @override
  String get connectionSettings => '连接设置';

  @override
  String get scraping => '正在刮削';

  @override
  String get scrapeArtworkLyrics => '刮削封面和歌词';

  @override
  String get goConnect => '去连接';

  @override
  String get noOnlineMatch => '没有匹配到在线封面或歌词';

  @override
  String get welcome => '欢迎使用 Koyze';

  @override
  String get welcomeBody => '登录云端账号后，可跨设备同步收藏、歌单、设置和自定义音源。';

  @override
  String get serverAddress => '服务器地址';

  @override
  String get syncUsernameHint => '同步账号用户名';

  @override
  String get syncPasswordHint => '同步账号密码';

  @override
  String get registerAndSync => '注册并开始同步';

  @override
  String get loginAndSync => '登录并开始同步';

  @override
  String get backToLogin => '已有账号，返回登录';

  @override
  String get needAccount => '还没有账号？注册一个';

  @override
  String get skipStep => '跳过这一步';

  @override
  String get skipStepHint => '跳过后不会影响本地播放；你之后可以随时在“设置 → 同步”添加账号。';

  @override
  String get fillServerLogin => '请填写服务器、用户名和密码';

  @override
  String get loginFailed => '登录失败';

  @override
  String get syncTitle => '同步 / 云端账号';

  @override
  String get syncAccount => '同步账号';

  @override
  String get workersServer => 'Workers 服务器';

  @override
  String get workersUnset => '未配置（例如 https://xxx.workers.dev）';

  @override
  String get notLoggedIn => '未登录';

  @override
  String get loginToSync => '登录后可同步云端歌单';

  @override
  String get syncing => '同步中…';

  @override
  String get syncExplainer =>
      '说明：在此配置并登录 workers 后端。搜歌/播放仍在本机完成，云端负责账号、歌单、设置与音源。';

  @override
  String get syncScopeTitle => '同步范围';

  @override
  String get syncScopeIncluded =>
      '会同步：歌单与收藏、评分、自定义音源、导入的平台接口、音质与下载偏好、外观与液态玻璃、歌词排版、常听预缓存、音频增强、频谱、榜单布局、首页快捷功能。';

  @override
  String get syncScopeLocalOnly =>
      '只在本机：深/浅色主题、音量与倍速、桌面歌词窗口、下载目录、车机与横屏形态、均衡器，以及 NAS/Subsonic/AI 等服务地址与凭据。';

  @override
  String get eventSync => '事件同步';

  @override
  String get syncNow => '立即同步';

  @override
  String get mergingEvents => '正在安全合并本地与云端事件…';

  @override
  String get syncDoesNotOverwrite => '只上传本地变更并拉取其他设备变更，不覆盖数据';

  @override
  String get offlineUntilNetwork => '数据保存在本地，网络恢复后自动同步';

  @override
  String get logOut => '退出登录';

  @override
  String get logOutHint => '退出后保留收藏、歌单、评分、播放历史、下载与缓存，仅清除登录状态';

  @override
  String get loggedOut => '已退出登录';

  @override
  String get userAdmin => '用户管理（管理员）';

  @override
  String get userAdminHint => '创建 / 删除 / 重置密码';

  @override
  String get workersAddress => 'Workers 地址';

  @override
  String get serverReachable => '服务器可达';

  @override
  String get savedHealthFailed => '保存成功，但健康检查失败（部署后重试）';

  @override
  String get httpsRequired => '服务器地址必须使用 HTTPS';

  @override
  String get enterServerFirst => '请先填写服务器地址';

  @override
  String get loginSucceeded => '登录成功';

  @override
  String get failed => '失败';

  @override
  String get syncFinished => '同步完成';

  @override
  String get userList => '用户列表';

  @override
  String get newUser => '新建用户';

  @override
  String get userCreated => '已创建用户';

  @override
  String get customSourcesTitle => '自定义源';

  @override
  String get importLocalScript => '导入本地脚本';

  @override
  String get importFromLink => '通过链接导入';

  @override
  String get addManually => '手动添加';

  @override
  String get pasteScript => '粘贴脚本';

  @override
  String get noCustomSources => '暂无自定义源';

  @override
  String get addCustomSourceHint => '导入并启用音源后才能播放在线歌曲。';

  @override
  String get importScriptOk => '导入脚本成功';

  @override
  String get importScriptBad => '导入失败，脚本格式错误';

  @override
  String get addCustomSource => '添加自定义源';

  @override
  String get sourceName => '源名称';

  @override
  String get author => '作者';

  @override
  String get script => '脚本';

  @override
  String get editCustomSource => '编辑自定义源';

  @override
  String get httpsLinkRequired => '请输入有效的 HTTPS 链接';

  @override
  String get importOk => '导入成功';

  @override
  String get importLinkBad => '导入失败，请检查链接或脚本格式';

  @override
  String get update => '更新';

  @override
  String sourceUpdateOk(String name) {
    return '$name 已更新';
  }

  @override
  String get sourceUpdateFailed => '更新失败，请检查链接后重试';

  @override
  String get directDownloadHint => '请输入脚本文件的直接下载链接';

  @override
  String get clipboardEmpty => '剪切板中没有链接';

  @override
  String get clipboardPermissionDenied => '系统未授权读取剪切板，请在输入框长按粘贴';

  @override
  String get clipboard => '剪切板';

  @override
  String get importCustomSource => '导入自定义源';

  @override
  String get lxScriptHint => '支持 LX Music 格式脚本';

  @override
  String get pasteScriptHint => '粘贴 LX Music 脚本或 JSON 配置...';

  @override
  String get importFormatBad => '导入失败，请检查脚本格式';

  @override
  String get exportCustomSource => '导出自定义源';

  @override
  String sourceExported(String file) {
    return '已导出 $file';
  }

  @override
  String sourceExportFailed(String error) {
    return '导出失败：$error';
  }

  @override
  String get deleteCustomSource => '删除自定义源';

  @override
  String get logCopied => '日志已复制';

  @override
  String get noLog => '暂无日志';

  @override
  String get copyLog => '复制日志';

  @override
  String get enterUsername => '请输入用户名';

  @override
  String get enterPassword => '请输入密码';

  @override
  String get enterPasswordOrToken => '请输入密码或 X-Plex-Token';

  @override
  String get connectFailed => '连接失败';

  @override
  String get nasServerTitle => 'NAS 音乐服务器';

  @override
  String get usernameOptional => '用户名（可留空）';

  @override
  String get plexAccountHint => 'plex.tv 账号，留空则使用 Token';

  @override
  String get serverLoginName => '服务器登录名';

  @override
  String get passwordOrToken => '密码 / Token';

  @override
  String get passwordSaved => '已保存，重新连接时再输入';

  @override
  String get passwordOrPlexToken => '密码或 X-Plex-Token';

  @override
  String get serverPassword => '服务器密码';

  @override
  String get webDavRootPath => '根目录';

  @override
  String get webDavRootPathHint => '/music';

  @override
  String get webDavAuthMethod => '认证方式';

  @override
  String get webDavBasicAuth => '用户名 / 密码';

  @override
  String get webDavBearerAuth => 'Bearer Token';

  @override
  String get webDavTokenHint => '粘贴访问 Token';

  @override
  String get webDavRootPathInvalid => '根目录只需填写路径，例如 /music';

  @override
  String get webDavScanFailed => 'WebDAV 曲库扫描失败';

  @override
  String get showPassword => '显示密码';

  @override
  String get hidePassword => '隐藏密码';

  @override
  String get legacyAuth => '旧版鉴权';

  @override
  String get legacyAuthHint => '仅在 Token 鉴权失败时开启；密码将以明文发送。';

  @override
  String get reconnect => '重新连接';

  @override
  String get disconnect => '断开连接';

  @override
  String get diagnosticsTitle => '实时诊断日志';

  @override
  String get minimize => '最小化';

  @override
  String get copyVisible => '复制当前标签';

  @override
  String get closeDiagnostics => '关闭诊断日志';

  @override
  String get clearMemoryLog => '清空内存日志';

  @override
  String get diagnosticsRecording => '记录中';

  @override
  String get diagnosticsFilterAll => '全部';

  @override
  String get diagnosticsFilterWarnings => '警告';

  @override
  String get diagnosticsFilterErrors => '错误';

  @override
  String get diagnosticsJumpLatest => '回到最新';

  @override
  String get diagnosticsEmptyHint => '新日志会实时显示。';

  @override
  String get diagnosticsHint => '日志仅存于内存，通常关闭面板即清空。';

  @override
  String get stoppedAfterRepeatedFailures => '连续 5 首歌曲播放失败，已停止自动播放';

  @override
  String get autoplayNextFailed => '自动播放下一首失败，请返回应用重试';

  @override
  String get reloadingSong => '播放歌曲失败，正在重新加载';

  @override
  String get tryingNextSong => '播放歌曲失败，正在尝试下一首';

  @override
  String backupExported(String path) {
    return '备份已导出到 $path';
  }

  @override
  String backupFailed(String error) {
    return '备份失败: $error';
  }

  @override
  String restoreFailed(String error) {
    return '恢复失败: $error';
  }

  @override
  String cacheClearedRetained(int count) {
    return '缓存已清除，$count 个正在使用的歌曲缓存已安全保留';
  }

  @override
  String clearFailed(String error) {
    return '清除失败: $error';
  }

  @override
  String minutes(int count) {
    return '$count 分钟';
  }

  @override
  String stopsInMinutes(int count) {
    return '$count 分钟后停止播放';
  }

  @override
  String playAction(String mode, String target) {
    return '$mode$target';
  }

  @override
  String recommendedSongs(int count) {
    return '为你推荐 $count 首歌曲';
  }

  @override
  String songCount(int count) {
    return '$count 首歌曲';
  }

  @override
  String loadingHost(String host) {
    return '正在加载 $host';
  }

  @override
  String actionFailed(String action, String error) {
    return '$action失败: $error';
  }

  @override
  String failedWith(String label, String error) {
    return '$label: $error';
  }

  @override
  String nowPlayingNamed(String name) {
    return '正在播放 $name';
  }

  @override
  String playNamed(String name) {
    return '播放 $name';
  }

  @override
  String chartCount(int count) {
    return '$count 个榜单';
  }

  @override
  String hiddenUntil(String name) {
    return '已隐藏，勾选「$name」后显示';
  }

  @override
  String songsHeader(int count) {
    return '歌曲 ($count)';
  }

  @override
  String playlistsHeader(int count) {
    return '歌单 ($count)';
  }

  @override
  String importProgress(int loaded, int total) {
    return '$loaded/$total 首';
  }

  @override
  String confirmImport(int count) {
    return '共 $count 首，确认导入到本地歌单？';
  }

  @override
  String importedFrom(String source) {
    return '导入自$source';
  }

  @override
  String importedResult(String name, int count) {
    return '已导入「$name」$count 首';
  }

  @override
  String parsingProgress(String progress) {
    return '正在解析 $progress';
  }

  @override
  String addedToFavorites(int count) {
    return '已添加 $count 首到收藏列表';
  }

  @override
  String searchFailed(String error) {
    return '搜索出错: $error';
  }

  @override
  String searchEmptyTitle(String query) {
    return '没有找到「$query」';
  }

  @override
  String localArtist(String singer) {
    return '$singer · 本地';
  }

  @override
  String queueTitle(int count) {
    return '播放列表 ($count)';
  }

  @override
  String selectedCount(int count) {
    return '已选 $count 首';
  }

  @override
  String playlistTitleCount(String name, int count) {
    return '$name（$count首）';
  }

  @override
  String favoritedSongs(int count) {
    return '已收藏 $count 首歌曲';
  }

  @override
  String queuedDownloads(int count) {
    return '已添加 $count 首到下载队列';
  }

  @override
  String unfavoritedSongs(int count) {
    return '已取消收藏 $count 首歌曲';
  }

  @override
  String clearFavoritesBody(int count) {
    return '将从收藏列表移除 $count 首歌曲，此操作不可撤销，但不会删除本地或歌单中的原歌曲。';
  }

  @override
  String deletePlaylistConfirm(String name) {
    return '确定删除「$name」？';
  }

  @override
  String pagePosition(int page, int count) {
    return '第 $page / $count 页';
  }

  @override
  String startupFailedHint(String error) {
    return '请重新打开应用；如果问题持续，请查看设置中的诊断日志。\n$error';
  }

  @override
  String bandsReady(int count, String range) {
    return '已读取设备频段：$count 段（$range）';
  }

  @override
  String localSongCount(int count) {
    return '已收录 $count 首本地歌曲\n前往「我的歌单 > 本地音乐」播放';
  }

  @override
  String mediaStoreHint(int count) {
    return '已配置 $count 个目录';
  }

  @override
  String get downloadFolder => '下载目录 · 自动收录';

  @override
  String importingCount(int done, int total) {
    return 'SAF 正在导入 $done / $total';
  }

  @override
  String mediaStoreImporting(int done, int total) {
    return 'MediaStore 正在导入 $done / $total';
  }

  @override
  String allFilesScanning(int done, int total) {
    return '全部文件访问正在扫描 $done / $total';
  }

  @override
  String scanningPath(String path) {
    return '正在扫描 $path …';
  }

  @override
  String readingMetadata(int done, int total) {
    return '正在解析元数据 $done / $total';
  }

  @override
  String scrapingCount(int done, int total) {
    return '正在刮削 $done / $total';
  }

  @override
  String localUpdated(int count) {
    return '本地音乐已更新（$count 首）';
  }

  @override
  String writingTagsCount(int done, int total) {
    return '正在写回原文件标签 $done / $total';
  }

  @override
  String tagsWritten(int written, int attempted) {
    return '标签写回完成：成功 $written / $attempted';
  }

  @override
  String activeHeader(int count) {
    return '进行中 ($count)';
  }

  @override
  String finishedHeader(int count) {
    return '已完成 ($count)';
  }

  @override
  String downloadingPercent(String percent) {
    return '下载中 $percent%';
  }

  @override
  String pausedPercent(String singer, String percent) {
    return '$singer · 已暂停 $percent%';
  }

  @override
  String deleteFinishedBody(int count) {
    return '确定要删除 $count 个已完成记录及其音频文件吗？此操作不可撤销。';
  }

  @override
  String clearFailedBody(int count) {
    return '确定要删除 $count 个失败任务及其残留文件吗？';
  }

  @override
  String dailyPeak(int days, int maxCount) {
    return '$days 天 · 峰值 $maxCount 次';
  }

  @override
  String statSubtitle(String subtitle, int count) {
    return '$subtitle · $count次';
  }

  @override
  String duplicateGroup(String artist, int count) {
    return '$artist · $count 个版本 · 勾选要移除的';
  }

  @override
  String removedDuplicates(int count) {
    return '已移除 $count 处重复项';
  }

  @override
  String playlistSongCount(int count) {
    return '$count 首';
  }

  @override
  String recommendUpdated(int count) {
    return '推荐 $count 首 · 持续更新';
  }

  @override
  String scrapingProgress(int done, int total) {
    return '正在刮削 $done / $total';
  }

  @override
  String notConnected(String name) {
    return '尚未连接 $name';
  }

  @override
  String connectedHost(String host) {
    return '当前已连接 $host';
  }

  @override
  String matchedSongs(int matched, int total) {
    return '已为 $matched / $total 首匹配封面和歌词';
  }

  @override
  String scrapeFailed(String error) {
    return '刮削失败: $error';
  }

  @override
  String nasPlaylistTitle(String name) {
    return '$name 歌单';
  }

  @override
  String loggedInAs(String name) {
    return '已登录：$name';
  }

  @override
  String roleLine(String role) {
    return '角色：$role';
  }

  @override
  String deviceLine(String id) {
    return '设备：$id';
  }

  @override
  String timeLine(String time) {
    return '时间：$time';
  }

  @override
  String syncFailed(String error) {
    return '同步失败：$error';
  }

  @override
  String adminUser(String id) {
    return '管理员 · id=$id';
  }

  @override
  String normalUser(String id) {
    return '普通用户 · id=$id';
  }

  @override
  String deleteUser(String name) {
    return '删除 $name';
  }

  @override
  String deletedUser(String name) {
    return '已删除 $name';
  }

  @override
  String usersLoadFailed(String error) {
    return '加载用户失败: $error';
  }

  @override
  String sourceInitFailed(String name) {
    return '$name 初始化失败，请检查脚本';
  }

  @override
  String importScriptFailed(String reason) {
    return '脚本导入失败：$reason';
  }

  @override
  String readFileFailed(String error) {
    return '读取文件失败: $error';
  }

  @override
  String deleteSourceConfirm(String name) {
    return '确定要删除“$name”吗？';
  }

  @override
  String sourceLogTitle(String name) {
    return '$name 日志';
  }

  @override
  String disconnected(String name) {
    return '已断开 $name';
  }

  @override
  String diagnosticsCount(int count) {
    return '诊断 $count';
  }

  @override
  String playingQuoted(String name) {
    return '播放“$name”';
  }

  @override
  String unresolvedUrl(String title) {
    return '无法解析歌曲 “$title” 的播放地址（源无效地址或本地缓存失败，已尝试降级音质）';
  }

  @override
  String playSongFailed(String title, String error) {
    return '播放歌曲 “$title” 失败: $error';
  }

  @override
  String get quickTitle_theme => '切换主题';

  @override
  String get quickTitle_search => '搜索歌曲';

  @override
  String get quickTitle_playlists => '歌单管理';

  @override
  String get quickTitle_settings => '应用设置';

  @override
  String get quickTitle_sync => '云同步';

  @override
  String get quickTitle_local_scan => '本地扫描';

  @override
  String get quickTitle_leaderboard_settings => '榜单设置';

  @override
  String get quickSubtitle_recommend => '根据历史推荐';

  @override
  String get quickSubtitle_local => '设备上的歌曲';

  @override
  String get quickSubtitle_downloads => '任务与进度';

  @override
  String get quickSubtitle_stats => '周月年排行';

  @override
  String get quickSubtitle_sleep_timer => '定时停止播放';

  @override
  String get quickSubtitle_theme => '深色 / 浅色';

  @override
  String get quickSubtitle_favorites => '';

  @override
  String get quickSubtitle_recent => '继续最近听过的歌';

  @override
  String get quickSubtitle_leaderboard => '热门歌曲排行';

  @override
  String get quickSubtitle_search => '';

  @override
  String get quickSubtitle_playlists => '整理自定义歌单';

  @override
  String get quickSubtitle_settings => '音质、下载与外观';

  @override
  String get quickSubtitle_custom_source => '导入或管理音源';

  @override
  String get quickSubtitle_sync => '同步收藏和歌单';

  @override
  String get quickSubtitle_local_scan => '';

  @override
  String get quickSubtitle_leaderboard_settings => '调整榜单显示内容';

  @override
  String get quickSubtitle_audio_quality => '默认音质';

  @override
  String get quickSubtitle_download_quality => '默认音质';

  @override
  String get quickSubtitle_default_search => '';

  @override
  String get quickSubtitle_backup => '导出歌单和设置';

  @override
  String get quickSubtitle_restore => '从备份文件恢复';

  @override
  String get quickSubtitle_clear_cache => '释放播放与封面缓存';

  @override
  String get quickSubtitle_diagnostic_log => '实时运行日志';

  @override
  String get qualityText_flac24bit => '臻品母带';

  @override
  String get qualityText_flac => '无损';

  @override
  String get presetName_flat => '原声';

  @override
  String get presetName_pop => '流行';

  @override
  String get presetName_rock => '摇滚';

  @override
  String get presetName_jazz => '爵士';

  @override
  String get presetName_classical => '古典';

  @override
  String get presetName_electronic => '电子';

  @override
  String get presetName_folk => '民谣';

  @override
  String get presetName_vocal => '人声';

  @override
  String get presetName_bass => '低音增强';

  @override
  String get presetName_treble => '高音增强';

  @override
  String get connectedType_default => '已连接 \$type';

  @override
  String get connectedType_default_2 => '已连接 \$type \$version';

  @override
  String get currentConnection_default => '当前：\$title · \$host';

  @override
  String get currentConnection_default_2 => '当前：\$title · \$host · \$username';

  @override
  String get playlistLinkExample => '粘贴已导入平台支持的分享链接，或输入歌单 ID。';

  @override
  String get sourceCheckTitle => '音源检测';

  @override
  String get sourceCheckStart => '开始检测';

  @override
  String get sourceCheckNeverRun => '未检测';

  @override
  String get sourceCheckTesting => '检测中…';

  @override
  String sourceCheckSamplingFor(String platform) {
    return '正在准备样本曲：$platform';
  }

  @override
  String sourceCheckTestingProgress(String target, int done, int total) {
    return '正在测试：$target（$done/$total）';
  }

  @override
  String get sourceCheckRerun => '重新检测';

  @override
  String sourceCheckSummary(int ok, int total, String time) {
    return '$ok/$total 个平台可用 · $time';
  }

  @override
  String get sourceCheckDetails => '检测详情';

  @override
  String get sourceCheckDetailsOpen => '查看检测详情';

  @override
  String get sourceCheckDetailsIntro => '按样本曲实测各平台的音频地址，查看延迟、体积和失败原因。';

  @override
  String get sourceCheckVerdictOk => '可用';

  @override
  String get sourceCheckVerdictSoft => '超时';

  @override
  String get sourceCheckVerdictHard => '失败';

  @override
  String get sourceCheckDefaultQuality => '默认音质';

  @override
  String get sourceCheckColdStart => '冷启动';

  @override
  String sourceCheckSkipped(String platforms) {
    return '没有样本曲，未测：$platforms';
  }

  @override
  String get sourceCheckNoDeclared => '脚本没有声明可测平台';

  @override
  String get sourceCheckScriptFailed => '脚本加载失败，无法检测';

  @override
  String get aiSettingsTitle => 'AI 设置';

  @override
  String get aiSettingsIntro => '兼容 OpenAI 格式接口；密钥安全保存在本机，仅发送到你填写的地址。';

  @override
  String get aiBaseUrl => 'API 地址';

  @override
  String get aiBaseUrlHint => 'https://api.deepseek.com/v1';

  @override
  String get aiModel => '模型';

  @override
  String get aiModelHint => 'deepseek-chat';

  @override
  String get aiApiKey => 'API Key';

  @override
  String get aiApiKeyHint => 'sk-...';

  @override
  String get aiApiKeyStoredHint => '已保存，留空保持不变';

  @override
  String get aiTestConnection => '测试连接';

  @override
  String get aiTesting => '测试中…';

  @override
  String get aiTestOk => '连接正常';

  @override
  String get aiConfigSaved => 'AI 设置已保存';

  @override
  String get aiConfigInvalid => '请先填写有效的 http(s) 地址、模型和密钥';

  @override
  String get aiErrorNotConfigured => '还没有配置 AI';

  @override
  String get aiErrorUnauthorized => '密钥被拒绝，请检查 API Key';

  @override
  String get aiErrorNotFound => '地址或模型不存在';

  @override
  String get aiErrorRateLimited => '请求过于频繁，稍后再试';

  @override
  String get aiErrorServer => 'AI 服务返回错误';

  @override
  String get aiErrorTimeout => '请求超时';

  @override
  String get aiErrorNetwork => '网络不可用';

  @override
  String get aiErrorEmpty => '模型没有返回内容';

  @override
  String get aiErrorBadResponse => '返回内容无法解析';

  @override
  String get aiErrorContextTooLong =>
      '超出模型的上下文长度。先清空对话再试；如果第一句话就这样，说明工具清单本身就装不下——在设置里关掉「允许 AI 直接操作应用」，或换一个上下文更大的模型';

  @override
  String get aiErrorToolsUnsupported => '这个接口不支持工具调用。可以在设置里关掉「允许 AI 直接操作应用」再试';

  @override
  String get aiErrorRejected => '接口拒绝了这次请求';

  @override
  String get aiErrorToolLoop => '连着操作了太多步还没得出结论。把要求说得更具体一点再试一次';

  @override
  String get aiErrorGatewayTimeout =>
      '接口网关超时，模型没在限定时间内回话。已经自动重试过一次，稍后再试；连着几次都这样，就在设置里关掉「允许 AI 直接操作应用」——工具清单越小，模型回得越快';

  @override
  String get aiNotConfigured => '请先在「AI 设置」里填写地址、密钥和模型';

  @override
  String get aiToolsTitle => '工具调用';

  @override
  String get aiToolsSubtitle => '允许助手查询曲库、歌单、音源和下载';

  @override
  String get aiActionsTitle => '允许 AI 直接操作应用';

  @override
  String get aiActionsSubtitle => '关闭后只允许查询';

  @override
  String get aiDestructiveTitle => '允许不可撤销操作';

  @override
  String get aiDestructiveSubtitle =>
      '删歌单、删下载文件、清缓存、改本地标签、增删定时任务。默认关闭，请确认需要后再打开';

  @override
  String aiToolRunning(String tool) {
    return '正在调用 $tool…';
  }

  @override
  String get aiToolSearchLibrary => '搜索曲库';

  @override
  String get aiToolListPlaylists => '读取歌单';

  @override
  String get aiToolGetPlaylist => '查看歌单';

  @override
  String get aiToolSourceStatus => '检查音源';

  @override
  String get aiToolCreatePlaylist => '创建歌单';

  @override
  String get aiAssistantTitle => 'AI 助手';

  @override
  String get aiAssistantSubtitle => '用一句话播歌、排队、改设置';

  @override
  String get aiAssistantPlaceholder => '说你想听的、想做的…';

  @override
  String get aiAssistantEmptyTitle => '直接说要做什么';

  @override
  String get aiAssistantEmptyHint => '';

  @override
  String get aiAssistantExample1 => '播放周杰伦的晴天';

  @override
  String get aiAssistantExample2 => '把这首歌收藏，再下到本地';

  @override
  String get aiAssistantExample3 => '建个深夜写代码的歌单，20 首安静的曲子';

  @override
  String get aiAssistantExample4 => '我今年听得最多的是哪几首？';

  @override
  String get aiAssistantExample5 => '低音再重一点，人声清楚些';

  @override
  String get aiAssistantExample6 => '把这首的歌手改成周杰伦';

  @override
  String get aiAssistantThinking => '思考中…';

  @override
  String aiAssistantWorking(String tool) {
    return '正在执行 $tool…';
  }

  @override
  String get aiAssistantNewChat => '新对话';

  @override
  String get aiAssistantReadOnly => '执行权限已关闭，助手只会给建议';

  @override
  String aiAssistantToolCount(int count) {
    return '$count 次';
  }

  @override
  String get aiCategoryLibrary => '查询曲库';

  @override
  String get aiCategoryPlayback => '播放控制';

  @override
  String get aiCategoryPlaylist => '歌单';

  @override
  String get aiCategoryDownload => '下载';

  @override
  String get aiCategorySource => '音源';

  @override
  String get aiCategorySettings => '设置';

  @override
  String get carMode => '车机模式';

  @override
  String get carModeSubtitle => '连上车机时使用宽屏布局';

  @override
  String get carModeAuto => '跟随 HiCar';

  @override
  String get carModeAutoSubtitle => '连上车机时自动切换';

  @override
  String get carModeAlways => '始终开启';

  @override
  String get carModeAlwaysSubtitle => '方便在手机上预览宽屏效果';

  @override
  String get carModeOff => '关闭';

  @override
  String get carModeStatusConnected => '已连接 HiCar';

  @override
  String get carModeStatusDisconnected => '未连接车机';

  @override
  String get carModeStatusUnsupported => '此设备不支持 Car Kit';

  @override
  String get settingsSearch => '搜索设置';

  @override
  String get settingsSearchHint => '搜索设置项，试试「音质」「深色模式」';

  @override
  String get settingsSearchEmpty => '没有匹配的设置项';

  @override
  String get aiSectionTitle => 'AI';

  @override
  String get aiSettingsSubtitle => '接口地址、密钥与模型';

  @override
  String get aiSchedulesTitle => 'AI 定时任务';

  @override
  String get aiSchedulesSubtitle => '到点让助手自己动手';

  @override
  String get aiSchedulesIntro => '仅在应用运行时执行；重开时补跑 6 小时内错过的任务。';

  @override
  String get aiSchedulesEmpty => '还没有定时任务';

  @override
  String get aiSchedulesEmptyHint => '例如：每天早上创建推荐歌单，或每周回顾上周常听的歌曲。';

  @override
  String get aiSchedulesNew => '新建任务';

  @override
  String get aiSchedulesEdit => '编辑任务';

  @override
  String get aiScheduleName => '任务名称';

  @override
  String get aiScheduleNameHint => '早安推荐';

  @override
  String get aiSchedulePrompt => '到点要做什么';

  @override
  String get aiSchedulePromptHint => '挑 8 首适合早上听的歌，建成歌单「早安」';

  @override
  String get aiScheduleTime => '执行时间';

  @override
  String get aiScheduleRepeat => '重复';

  @override
  String get aiScheduleDaily => '每天';

  @override
  String get aiScheduleWeekdays => '工作日';

  @override
  String get aiScheduleWeekly => '每周';

  @override
  String get aiScheduleDelete => '删除任务';

  @override
  String aiScheduleDeleteConfirm(String name) {
    return '删除后不再执行，确定删掉「$name」？';
  }

  @override
  String get aiScheduleDeleted => '已删除';

  @override
  String get aiScheduleSaved => '定时任务已保存';

  @override
  String get aiScheduleNameRequired => '先给它起个名字';

  @override
  String get aiSchedulePromptRequired => '写一句到点要做的事';

  @override
  String get aiScheduleRunNow => '立即执行';

  @override
  String get aiScheduleRunning => '执行中…';

  @override
  String get aiScheduleNeverRun => '还没执行过';

  @override
  String aiScheduleLastRun(String time) {
    return '上次执行 $time';
  }

  @override
  String aiScheduleNextRun(String time) {
    return '下次 $time';
  }

  @override
  String get aiSchedulePaused => '已暂停';

  @override
  String aiScheduleRunFailed(String reason) {
    return '执行失败：$reason';
  }

  @override
  String aiScheduleRunDone(String name) {
    return '「$name」执行完成';
  }

  @override
  String aiScheduleRunFailedToast(String name) {
    return '「$name」执行失败';
  }

  @override
  String aiSchedulePill(String name) {
    return '定时 · $name';
  }

  @override
  String get aiDayToday => '今天';

  @override
  String get aiDayTomorrow => '明天';

  @override
  String get aiWeekdayMon => '周一';

  @override
  String get aiWeekdayTue => '周二';

  @override
  String get aiWeekdayWed => '周三';

  @override
  String get aiWeekdayThu => '周四';

  @override
  String get aiWeekdayFri => '周五';

  @override
  String get aiWeekdaySat => '周六';

  @override
  String get aiWeekdaySun => '周日';

  @override
  String get aiCategoryRecommendation => '猜你喜欢';

  @override
  String get recommendTunedByAi => 'AI 调整过这份推荐';

  @override
  String get recommendTuningReset => '重置';

  @override
  String get recommendTuningCleared => '已恢复默认推荐';

  @override
  String get playbackSpeed => '播放速度';

  @override
  String get untilTrackEnd => '播完当前歌曲';

  @override
  String get untilTrackEndNote => '播完这首就暂停';

  @override
  String get fadeOutBeforeStop => '结束前渐弱';

  @override
  String get fadeOutBeforeStopHint => '最后 10 秒慢慢变小，不会突然静音';

  @override
  String get queueEditTitle => '编辑播放队列';

  @override
  String get editDone => '完成';

  @override
  String get playNext => '下一首播放';

  @override
  String get removeFromQueue => '从播放队列移除';

  @override
  String get scanRules => '扫描规则';

  @override
  String get scanRulesSubtitle => '过滤时长、体积与重复曲目';

  @override
  String get scanRulesHint => '只影响之后的扫描，不会删除已入库的歌';

  @override
  String get scanRuleNoLimit => '不限';

  @override
  String get scanRuleMinDuration => '最小时长';

  @override
  String get scanRuleMinSize => '最小体积';

  @override
  String get scanRuleSkipDuplicates => '跳过重复曲目';

  @override
  String get scanRuleSkipDuplicatesHint => '同名、同歌手、同时长，保留最大文件';

  @override
  String get scanRuleExcludedFolders => '排除的文件夹';

  @override
  String get scanRuleAddFolder => '添加排除文件夹';

  @override
  String get scanRuleFolderHint => '输入完整路径';

  @override
  String get scanRuleNoExcludedFolders => '还没有排除任何文件夹';

  @override
  String get scanRuleRescanHint => '改动会在下次扫描时生效';

  @override
  String get savingNow => '正在保存…';

  @override
  String secondsShort(int n) {
    return '$n 秒';
  }

  @override
  String get resetSettings => '恢复默认设置';

  @override
  String get resetSettingsSubtitle => '保留账号、NAS、歌单、播放历史与本地库';

  @override
  String get resetSettingsConfirm => '将把所有偏好设置恢复为默认值。账号、NAS、歌单、播放历史与本地库索引会保留。';

  @override
  String get resetSettingsAction => '恢复默认';

  @override
  String resetSettingsDone(int count) {
    return '已恢复 $count 项设置';
  }

  @override
  String resetSettingsFailed(String error) {
    return '恢复失败：$error';
  }

  @override
  String get autoEqImport => '导入 AutoEQ';

  @override
  String autoEqImported(String name) {
    return '已导入 $name';
  }

  @override
  String get autoEqImportFailed => '这个文件里没有可识别的 AutoEQ 曲线';

  @override
  String get replayGain => '响度归一化';

  @override
  String get replayGainSubtitle => '按 ReplayGain 标签拉平专辑间音量';

  @override
  String get lockScreenLyric => '锁屏歌词';

  @override
  String get lockScreenLyricSubtitle => '在锁屏与通知栏显示当前歌词行';

  @override
  String get desktopLyricWindow => '桌面歌词窗';

  @override
  String get desktopLyricWindowSubtitle => '在桌面显示当前歌词与下一行';

  @override
  String get desktopLyricLock => '锁定歌词窗';

  @override
  String get desktopLyricLockSubtitle => '锁定后鼠标点击会穿透歌词窗';

  @override
  String get lyricShare => '分享歌词卡片';

  @override
  String get lyricShareNoLine => '这首歌还没有歌词';

  @override
  String get lyricShareSave => '保存图片';

  @override
  String get lyricShareSaved => '歌词卡片已保存';

  @override
  String lyricShareFailed(String error) {
    return '保存失败：$error';
  }

  @override
  String get smartPlaylists => '智能歌单';

  @override
  String get smartPlaylistsSubtitle => '按规则自动整理，无需维护';

  @override
  String get smartRecentlyAdded => '最近添加';

  @override
  String get smartRecentlyAddedHint => '最新入库的歌曲';

  @override
  String get smartMostPlayed => '最常播放';

  @override
  String get smartMostPlayedHint => '按播放次数排序';

  @override
  String get smartNeverPlayed => '从未播放';

  @override
  String get smartNeverPlayedHint => '入库后一直没听过的歌曲';

  @override
  String get smartFavoritesHint => '我喜欢的音乐';

  @override
  String get smartEmpty => '这个规则暂时没有歌曲';

  @override
  String smartSongCount(int n) {
    return '$n 首';
  }

  @override
  String get precacheRecent => '常听预缓存';

  @override
  String get precacheRecentSubtitle => '在 Wi-Fi 下提前缓存常听歌曲';

  @override
  String get precacheCount => '预缓存数量';

  @override
  String precacheCountValue(int n) {
    return '$n 首';
  }

  @override
  String get pitch => '音调';

  @override
  String get pitchSemitonesUnit => '半音';

  @override
  String get pitchReset => '原调';

  @override
  String get pitchHint => '变调不变速。负值适合跟着降调唱，正值会更亮一些。';

  @override
  String get skipSilence => '跳过静音';

  @override
  String get skipSilenceSubtitle => '自动跳过开头的空白段落';

  @override
  String get playbackFade => '播放淡入淡出';

  @override
  String get playbackFadeSubtitle => '播放与暂停时短暂渐变，避免爆音';

  @override
  String get exportM3u => '导出为 M3U';

  @override
  String get exportM3uEmpty => '这个歌单还没有歌曲';

  @override
  String get exportM3uSaved => '已导出 M3U 文件';

  @override
  String exportM3uFailed(String error) {
    return '导出失败：$error';
  }

  @override
  String get importM3u => '导入 M3U 歌单';

  @override
  String get importM3uEmpty => '文件里没有可识别的条目';

  @override
  String importM3uResult(int imported, int skipped) {
    return '导入 $imported 首，跳过 $skipped 首';
  }

  @override
  String get add => '添加';

  @override
  String get folders => '文件夹';

  @override
  String get unknownAlbum => '未知专辑';

  @override
  String get unknownArtist => '未知艺术家';

  @override
  String get addServer => '添加服务器';

  @override
  String get deleteServer => '删除服务器';

  @override
  String get browseDirectory => '浏览目录';

  @override
  String get useThisFolder => '使用这个目录';

  @override
  String get plexPinLogin => '用 Plex 账号登录';

  @override
  String plexPinWaiting(String code) {
    return '已生成登录码 $code。请在浏览器打开 plex.tv/link 并输入该码，授权后会自动完成登录。';
  }

  @override
  String get streamQuality => '串流码率';

  @override
  String get qualityOriginal => '原始码率';

  @override
  String get downloadCollection => '下载全部';

  @override
  String get nasCacheOfflineHint => '服务器现在连不上，先显示上次同步的列表';

  @override
  String songCountValue(int n) {
    return '$n 首';
  }

  @override
  String downloadQueued(int n) {
    return '已加入下载队列：$n 首';
  }

  @override
  String get savedServers => '已保存的服务器';

  @override
  String deleteServerConfirm(String name) {
    return '会删掉「$name」以及它的登录凭据，确定吗？';
  }

  @override
  String get noServersYet => '还没有保存过服务器，填好下面的地址后点连接就行';

  @override
  String get lyricDisplay => '歌词显示';

  @override
  String get lyricDisplaySubtitle => '模糊、字体、字号与时间偏移';

  @override
  String get lyricOffset => '时间偏移';

  @override
  String get lyricOffsetHint => '歌词太早就调大，太晚就调小';

  @override
  String get lyricFontScale => '字号';

  @override
  String get lyricAlign => '当前行位置';

  @override
  String get lyricTextAlign => '文字对齐';

  @override
  String get lyricTextAlignLeft => '靠左';

  @override
  String get lyricTextAlignCenter => '居中';

  @override
  String get lyricTextAlignRight => '靠右';

  @override
  String get lyricTranslation => '翻译行';

  @override
  String get lyricOffsetReset => '清零偏移';

  @override
  String get accentFollowsCover => '跟随封面取色';

  @override
  String get accentFollowsCoverSubtitle => '每首歌从封面提取一套配色';

  @override
  String get heartMode => '心动模式';

  @override
  String heartModeAdded(Object n) {
    return '已加入 $n 首相似歌曲';
  }

  @override
  String get heartModeEmpty => '没找到相似歌曲';

  @override
  String get lyricEntrance => '入场动画';

  @override
  String get lyricEntranceSlide => '上滑';

  @override
  String get lyricEntranceFade => '淡入';

  @override
  String get lyricEntranceZoom => '缩放';

  @override
  String get lyricEntranceBlur => '模糊';

  @override
  String get lyricDistortion => '模糊与字型';

  @override
  String get lyricBlur => '上下模糊';

  @override
  String get lyricBlurHint => '当前行清晰，越远越模糊；0 关闭模糊';

  @override
  String get lyricFont => '歌词字体';

  @override
  String get lyricFontDefaultName => '跟随主题字体';

  @override
  String get lyricFontFormats => '支持 ttf / otf，最大 64 MB';

  @override
  String get lyricFontPick => '选择字体';

  @override
  String get lyricFontReset => '恢复默认';

  @override
  String get lyricFontApplied => '已应用该字体';

  @override
  String get lyricFontUnsupported => '这个格式不支持，请选择 ttf 或 otf 字体文件';

  @override
  String get lyricFontTooLarge => '字体文件太大了（上限 64 MB）';

  @override
  String get lyricFontEmpty => '这个文件是空的';

  @override
  String get lyricFontInvalid => '这个文件不是有效的字体';

  @override
  String get lyricFontReadFailed => '读取字体文件失败';

  @override
  String get lyricFontLoadFailed => '字体加载失败，可能已损坏';

  @override
  String get lyricTiming => '时间与位置';

  @override
  String get lyricExtras => '附加内容';

  @override
  String get songInfo => '歌曲信息';

  @override
  String get songInfoTags => '歌曲标签';

  @override
  String get songInfoTitle => '标题';

  @override
  String get songInfoArtist => '歌手';

  @override
  String get songInfoAlbum => '专辑';

  @override
  String get songInfoDuration => '时长';

  @override
  String get songInfoFormat => '格式';

  @override
  String get songInfoBitrate => '码率';

  @override
  String get songInfoQuality => '音质';

  @override
  String get songInfoComments => '评论';

  @override
  String get songInfoSimilar => '相似歌曲';

  @override
  String get songInfoMemory => '回忆坐标';

  @override
  String get songInfoMemoryEmpty => '还没有播放记录';

  @override
  String get songInfoEmpty => '暂无内容';

  @override
  String songInfoCommentsTotal(Object n) {
    return '$n 条评论';
  }

  @override
  String get termsTitle => '用户条款与免责声明';

  @override
  String get termsEntrySubtitle => '';

  @override
  String get termsUpdated => '最后更新：2026 年 11 月';

  @override
  String get termsPreamble =>
      '本《用户条款与免责声明》（下称“本条款”）适用于 Koyze 桌面端与移动端客户端（下称“本应用”）。请在使用前完整阅读。用户下载、安装、启动或以其他方式使用本应用，即视为已阅读、理解并接受本条款的全部内容；如不同意其中任何一项，请停止使用并卸载本应用。';

  @override
  String get termsSection1Title => '一、本应用的性质';

  @override
  String get termsSection1Body =>
      '本应用是一款以本地播放为主的音乐播放器，其功能限于读取、整理和播放用户自行提供的音频资源，并为播放过程提供界面、歌词与操作上的支持。本应用不是音乐服务，不运营曲库，不提供以内容供给为目的的检索、推荐或在线试听，亦不代任何用户取得授权。\n\n本应用的全部播放能力，以用户已经合法取得的音频资源为前提。使用本应用不改变、也不替代用户与任何内容提供方之间原有的授权关系。';

  @override
  String get termsSection2Title => '二、内容来源与权利归属';

  @override
  String get termsSection2Body =>
      '本应用不内置任何音频内容，不破解、不规避任何平台的付费机制或技术保护措施。用户播放的曲目，来自其自行添加的本地文件、自行搭建或订阅的媒体服务（例如 NAS、Subsonic 兼容服务），以及用户自行配置的第三方音源脚本。\n\n音频、歌词、封面、艺人资料及其他随曲目提供的内容，其著作权与相关权利归各自的权利人所有，本应用对上述内容不主张任何权利。用户应自行确认其获取与使用行为符合所在地法律、所涉平台的服务条款以及权利人的授权范围。';

  @override
  String get termsSection3Title => '三、第三方音源脚本';

  @override
  String get termsSection3Body =>
      '本应用提供音源脚本的加载接口，供用户接入其自行选择的第三方服务。此类脚本由第三方作者编写和维护，其代码内容、数据来源与运行行为均不受本应用控制，也不构成本应用的组成部分。\n\n脚本在本应用的进程内运行，因而在技术上具备访问本应用所持有数据的可能。用户应在了解脚本来源与作者之后，自行决定是否加载。因加载、使用或依赖第三方脚本而产生的后果，由用户与脚本作者承担。';

  @override
  String get termsSection4Title => '四、使用规范';

  @override
  String get termsSection4Body =>
      '用户不得利用本应用实施下列行为：侵犯他人的著作权、邻接权或其他合法权益；规避技术保护措施或付费机制；制作、复制、传播违法或侵权内容；干扰或破坏本应用及所连接服务的正常运行；将本应用用于违反所在地法律的任何目的。\n\n用户对其在本应用中的操作以及由此产生的后果负责。';

  @override
  String get termsSection5Title => '五、数据与隐私';

  @override
  String get termsSection5Body =>
      '本应用的播放记录、歌单、设置与缓存默认保存在用户设备本地，卸载本应用时一并删除。本应用不收集与播放内容相关的个人信息，也不将其上传至开发者控制的服务器。\n\n用户主动启用云同步或登录相关服务时，为实现同步所必需的数据会上传至相应服务，其使用范围以同步功能本身为限。用户可通过应用内提供的备份与导出功能，自行留存数据副本。';

  @override
  String get termsSection6Title => '六、免责声明';

  @override
  String get termsSection6Body =>
      '本应用按现状提供。开发者不对其适用性、连续性、准确性或可靠性作出任何明示或默示的保证，包括对特定用途的适用性、不中断运行以及无错误的保证。\n\n在法律允许的范围内，开发者不就下列情形承担赔偿责任：因使用或无法使用本应用而产生的间接、附带、特殊或惩罚性损失；因第三方音源、第三方服务或网络状况导致的中断、错误或数据丢失；因用户违反所在地法律或第三方条款而产生的责任；因设备故障、系统变更或误操作导致的数据损坏。\n\n本应用为开源软件，开发者无义务提供技术支持、持续更新或缺陷修复，但会在条件允许时尽力维护。';

  @override
  String get termsSection7Title => '七、条款的变更与终止';

  @override
  String get termsSection7Body =>
      '开发者可能因功能调整或法律要求修订本条款。修订后的文本将在本页面公布，并自公布之日起生效。用户在修订后继续使用本应用，视为接受修订后的条款。\n\n用户可随时停止使用并卸载本应用，以终止本条款对其的适用。';

  @override
  String get termsSection8Title => '八、其他';

  @override
  String get termsSection8Body =>
      '本条款构成用户与开发者之间就本应用达成的完整约定，并取代此前就同一事项作出的任何口头或书面说明。本条款中的任何一条被认定无效或不可执行，不影响其余条款的效力。\n\n本条款以简体中文书写，其他语言的译本仅供参考；译本与中文文本不一致时，以中文文本为准。';

  @override
  String get termsFooter => '对本条款有疑问，可通过项目仓库的 Issue 渠道提出。';

  @override
  String get checkUpdates => '检查更新';

  @override
  String checkUpdatesSubtitle(Object v) {
    return '当前版本 $v';
  }

  @override
  String updateAvailable(Object v) {
    return '发现新版本 $v';
  }

  @override
  String get updateLatest => '已经是最新版本';

  @override
  String get updateCheckFailed => '暂时无法检查更新';

  @override
  String get updateDownloadInstall => '下载并安装';

  @override
  String updateDownloading(Object p) {
    return '正在下载 $p%';
  }

  @override
  String get updateNotes => '更新内容';

  @override
  String get updateInstallHint => '下载完成后会拉起系统安装器。';

  @override
  String get updateNoAsset => '这一版没有附带安装包';

  @override
  String get flowingBackdrop => '流光背景';

  @override
  String get flowingBackdropSubtitle => '让模糊封面缓慢漂移';

  @override
  String get fileManagerTitle => '文件管理';

  @override
  String get fileManagerEntry => '文件管理';

  @override
  String get fileManagerEntrySubtitle => '将音乐移出应用';

  @override
  String get fileManagerPickFolder => '切换文件夹';

  @override
  String get fileManagerPickTarget => '搬到哪个文件夹';

  @override
  String get fileManagerPickFailed => '选择文件夹失败';

  @override
  String get fileManagerListFailed => '读取文件夹失败';

  @override
  String get fileManagerEmpty => '这个文件夹里没有可显示的文件';

  @override
  String get fileManagerUnsupported =>
      '当前平台不支持文件管理。浏览器里没有可写入的文件系统，请使用桌面端或移动端应用。';

  @override
  String fileManagerSelectedCount(Object count) {
    return '已选 $count';
  }

  @override
  String get fileManagerSelectAll => '全选';

  @override
  String get fileManagerSelectNone => '取消全选';

  @override
  String get fileManagerCopy => '复制到';

  @override
  String get fileManagerMove => '移动到';

  @override
  String get fileManagerCopied => '已复制';

  @override
  String get fileManagerMoved => '已移动';

  @override
  String get fileManagerDeleted => '已删除';

  @override
  String get fileManagerRenamed => '已重命名';

  @override
  String get fileManagerRenameFailed => '重命名失败';

  @override
  String get fileManagerRename => '重命名';

  @override
  String get fileManagerFileName => '文件名';

  @override
  String get fileManagerDeleteTitle => '删除文件';

  @override
  String fileManagerDeleteConfirm(Object count) {
    return '确定删除选中的 $count 个文件？此操作不可撤销。';
  }

  @override
  String fileManagerPartialResult(Object failed, Object ok) {
    return '成功 $ok 个，失败 $failed 个';
  }

  @override
  String get fileManagerMoveHint => '移出扫描目录的文件将在下次扫描时从曲库移除。';

  @override
  String get fileManagerConflict => '目标文件夹里已经有同名文件';

  @override
  String get fileManagerAccessDenied => '没有权限访问这个位置';

  @override
  String get crossfeed => '交叉馈送';

  @override
  String get crossfeedSubtitle => '耳机听早期立体声录音时，缓解声音全挤在一侧';

  @override
  String get crossfeedStrength => '交叉馈送强度';

  @override
  String get loudnessLeveling => '响度均衡';

  @override
  String get loudnessLevelingSubtitle => '把不同录音的音量拉平，代价是轻微压缩动态';

  @override
  String get limiterProtection => '削波保护';

  @override
  String get limiterProtectionSubtitle => '增益过高时压住峰值，避免削顶失真';

  @override
  String get audioEnhancementUnavailable => '当前播放引擎不支持';

  @override
  String get playerSpectrum => '实时频谱';

  @override
  String get playerSpectrumSubtitle => '在歌词与进度条之间显示一条律动条';

  @override
  String get playerSpectrumStyle => '频谱样式';

  @override
  String get playerSpectrumStyleBars => '柱状';

  @override
  String get playerSpectrumStyleLeds => '电平';

  @override
  String get playerSpectrumStyleDots => '光点';

  @override
  String get playerSpectrumStyleRidges => '山脊';

  @override
  String get playerSpectrumStyleSteps => '阶梯';

  @override
  String get preamp => '前级增益';

  @override
  String get preampHint => 'AutoEQ 自带的余量，防止叠加后削波';

  @override
  String autoEqParametric(int count) {
    return '按原始参数下发：$count 个滤波器';
  }

  @override
  String get autoEqParametricHint => '已保留每个滤波器的频率与 Q 值，不再降采样到固定频段';

  @override
  String get audioEnhancementSection => '音频增强';

  @override
  String get audioEnhancementSectionHint => '更改后立即生效，与均衡器共用音频滤镜。';

  @override
  String get albumTracksFromMusicBrainz => '曲目来自 MusicBrainz';

  @override
  String get albumTracksMatchHint => '平台没有这张专辑的曲目，点击歌曲会在平台上匹配可播放版本';

  @override
  String get albumTracksEmpty => '这张专辑暂时没有可用的曲目';

  @override
  String get matchingTrack => '正在匹配音源…';

  @override
  String get platformApis => '平台接口';

  @override
  String get platformApisSubtitle => '内置平台的请求，也能导入新的';

  @override
  String get platformApiExportJson => '导出 JSON 文件';

  @override
  String get platformApiCopyCall => '复制此接口';

  @override
  String get platformApiCopied => '已复制到剪贴板';

  @override
  String get platformApiParams => '参数';

  @override
  String get platformApiHeaders => '请求头';

  @override
  String get platformApiResponse => '响应映射';

  @override
  String get platformApiNotes => '备注';

  @override
  String get platformApiNoParams => '无参数';

  @override
  String get platformApiEncoding => '请求体';

  @override
  String get platformApiSample => '示例';

  @override
  String get platformApiListPath => '列表路径';

  @override
  String get platformApiField => '字段';

  @override
  String platformApiTimeout(int seconds) {
    return '超时 $seconds 秒';
  }

  @override
  String platformApiCallsCount(int count) {
    return '$count 个接口';
  }

  @override
  String get platformApiImport => '导入或替换';

  @override
  String get platformApiImportFile => '从文件导入';

  @override
  String get platformApiImportLink => '从链接导入';

  @override
  String get platformApiImportFileHint =>
      '选一份本页导出的 JSON；platform 是内置平台时会整份替换该平台的请求';

  @override
  String get platformApiImportLinkHint =>
      '填入返回平台 JSON 的 HTTPS 链接；platform 是内置平台时整份替换请求';

  @override
  String get platformApiImportLinkInvalid => '链接必须是 HTTPS 地址';

  @override
  String platformApiImportOk(String name) {
    return '已导入「$name」，已加入搜索来源';
  }

  @override
  String platformApiImportUpdated(String name) {
    return '已更新「$name」';
  }

  @override
  String get platformApiConfirmTitle => '确认导入平台';

  @override
  String platformApiConfirmBody(int count) {
    return '即将导入以下 $count 个平台，请确认你的音源脚本支持对应平台。取消勾选的平台不会导入。';
  }

  @override
  String get platformApiConfirmAll => '全选';

  @override
  String get platformApiConfirmNone => '全不选';

  @override
  String platformApiConfirmSelected(int count) {
    return '已选 $count 个';
  }

  @override
  String platformApiConfirmAction(int count) {
    return '导入 $count 个';
  }

  @override
  String get platformApiConfirmReplaces => '替换现有';

  @override
  String get platformApiConfirmEmpty => '至少勾选一个平台。';

  @override
  String get platformApiConfirmOrderHint => '按住右侧手柄拖动可调整平台顺序，搜索来源与榜单会按这个顺序排列。';

  @override
  String platformApiImportReplaced(Object name) {
    return '已替换「$name」的接口配置';
  }

  @override
  String get platformApiReplace => '换 API';

  @override
  String get platformApiReplaceAction => '替换';

  @override
  String platformApiReplaceTitle(String name) {
    return '替换「$name」的 API';
  }

  @override
  String get platformApiReplaceFromFile => '从文件替换';

  @override
  String get platformApiReplaceFromLink => '从链接替换';

  @override
  String platformApiReplaceHint(String name) {
    return '配置里的 platform 必须是「$name」，导入后整份替换请求';
  }

  @override
  String platformApiImportFailed(String reason) {
    return '导入失败：$reason';
  }

  @override
  String get platformApiImported => '导入';

  @override
  String platformApiImportedFrom(String origin) {
    return '来源：$origin';
  }

  @override
  String get platformApiDelete => '删除导入的平台';

  @override
  String platformApiDeleteConfirm(String name) {
    return '删除后「$name」会从搜索来源里消失，本地配置不再保留。';
  }

  @override
  String platformApiDeleteDone(String name) {
    return '已删除「$name」';
  }

  @override
  String platformApiDeleteFailed(String reason) {
    return '删除失败：$reason';
  }

  @override
  String get platformApiEdit => '编辑接口';

  @override
  String platformApiEditHint(String name) {
    return '可改「$name」的名称，以及每条接口的名称、方法、地址、参数、请求体、请求头与超时。响应解析仍由应用内置的解析器负责。';
  }

  @override
  String get platformApiEditName => '平台名称';

  @override
  String get platformApiEditShortName => '短名';

  @override
  String get platformApiEditShortNameHint => '搜索来源里显示的名字，最多 16 字';

  @override
  String get platformApiEditCallName => '接口名称';

  @override
  String get platformApiEditMethod => '方法';

  @override
  String get platformApiEditUrl => '地址';

  @override
  String get platformApiEditQuery => '参数（JSON）';

  @override
  String get platformApiEditBody => '请求体（JSON）';

  @override
  String get platformApiEditHeaders => '请求头（JSON）';

  @override
  String get platformApiEditTimeout => '超时（秒）';

  @override
  String platformApiEditSaveDone(String name) {
    return '已保存「$name」的接口';
  }

  @override
  String platformApiEditSaveFailed(String reason) {
    return '保存失败：$reason';
  }

  @override
  String get platformApiEditReset => '恢复默认接口';

  @override
  String platformApiEditResetConfirm(String name) {
    return '将丢弃对「$name」的全部修改，恢复成应用内置的接口。';
  }

  @override
  String get platformApiEditResetDone => '已恢复默认接口';

  @override
  String get platformApiEditModified => '已修改';

  @override
  String get platformApiEditReplaced => '已替换';

  @override
  String platformApiEditInvalidJson(String field) {
    return '「$field」必须是 JSON 对象';
  }

  @override
  String get platformApiEditOpenCall => '编辑这个接口';
}
