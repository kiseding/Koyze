// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get home => 'Home';

  @override
  String get charts => 'Charts';

  @override
  String get playlists => 'Playlists';

  @override
  String get settings => 'Settings';

  @override
  String get sync => 'Sync';

  @override
  String get cloudAccount => 'Cloud account';

  @override
  String get cloudAccountSubtitle =>
      'Sync favorites, playlists, settings, and custom sources';

  @override
  String get advanced => 'Advanced';

  @override
  String get localLibrary => 'Local music folders';

  @override
  String get localLibrarySubtitle => '';

  @override
  String get customSources => 'Custom sources';

  @override
  String get customSourcesSubtitle => '';

  @override
  String get customSourcesEmpty => 'No sources added yet';

  @override
  String customSourcesCount(Object count) {
    return '$count sources connected';
  }

  @override
  String get nasServer => 'NAS music server';

  @override
  String get sources => 'Music sources';

  @override
  String get musicLibrary => 'Music library';

  @override
  String get libraryAndSources => 'Library & sources';

  @override
  String get pasteAction => 'Paste';

  @override
  String get playback => 'Playback';

  @override
  String get audioQuality => 'Audio quality';

  @override
  String get chooseQuality => 'Choose quality';

  @override
  String get equalizer => 'Equalizer';

  @override
  String get sleepTimer => 'Sleep timer';

  @override
  String get cancel => 'Cancel';

  @override
  String get sleepTimerCancelled => 'Sleep timer cancelled';

  @override
  String get autoResume => 'Resume on launch';

  @override
  String get autoResumeSubtitle => 'Resume the last song on launch';

  @override
  String get floatingPlayer => 'Floating player';

  @override
  String get floatingPlayerSubtitle => 'Show playback controls over other apps';

  @override
  String get floatingPlayerPermission =>
      'Allow display over other apps, then return to Koyze';

  @override
  String get forceLandscape => 'Force landscape';

  @override
  String get forceLandscapeSubtitle => '';

  @override
  String get landscapeScale => 'Landscape scale';

  @override
  String get landscapeScaleSubtitle =>
      'Choose display scale for landscape mode';

  @override
  String get landscapeScaleAuto => 'Auto';

  @override
  String get landscapeScaleDescAuto =>
      'Follow system and device default density';

  @override
  String get landscapeScaleDesc10 =>
      'Native wide view, widest layout on large screens';

  @override
  String get landscapeScaleDesc15 =>
      'Standard zoom, comfortable touch targets for driving';

  @override
  String get landscapeScaleDesc20 =>
      'Extra-large type for minimal driving layout';

  @override
  String get landscapeScaleUnsupported =>
      'Current screen height is too short for this scale';

  @override
  String get simplifyEffects => 'Reduce effects';

  @override
  String get simplifyEffectsSubtitle =>
      'Disable blur, transparency, and motion (default on low-memory devices)';

  @override
  String get defaultSearchPlatform => 'Default search source';

  @override
  String get listeningStats => 'Listening stats';

  @override
  String get listeningStatsSubtitle => 'History, rankings, and activity';

  @override
  String get appearance => 'Appearance';

  @override
  String get language => 'Language';

  @override
  String get darkMode => 'Dark mode';

  @override
  String get darkModeSubtitle => '';

  @override
  String get themeModeRow => 'Theme';

  @override
  String get lightMode => 'Light';

  @override
  String get lightModeSubtitle => '';

  @override
  String get followSystem => 'Follow system';

  @override
  String get followSystemThemeSubtitle => '';

  @override
  String get followSystemLanguageSubtitle =>
      'Follow the device\'s Chinese or English setting';

  @override
  String get themeColor => 'Accent colour';

  @override
  String get themeColorSubtitle => '';

  @override
  String get playerBackdrop => 'Player background';

  @override
  String get playerBackdropSubtitle => 'Cover blur and dimming';

  @override
  String get playerBackdropBlur => 'Background blur';

  @override
  String get playerBackdropScrim => 'Scrim opacity';

  @override
  String get backdropBlurShort => 'Blur';

  @override
  String get backdropScrimShort => 'Dim';

  @override
  String get glassEffect => 'Surface';

  @override
  String glassEffectSummary(int opacity, int blur) {
    return 'Opacity $opacity% · Blur $blur%';
  }

  @override
  String get glassEffectHint => 'Drag the sliders to preview the change above';

  @override
  String get glassOpacity => 'Interface opacity';

  @override
  String get glassOpacitySubtitle =>
      '100% is opaque; lower values are more transparent';

  @override
  String get glassBlur => 'Interface blur';

  @override
  String get glassBlurSubtitle => '0% is sharp; higher values add blur';

  @override
  String get liquidGlass => 'Liquid glass';

  @override
  String get liquidGlassSubtitle => 'Edge refraction, dispersion and glare';

  @override
  String get liquidGlassUnavailable =>
      'Not available on this renderer; using standard frosted glass';

  @override
  String get playerBackdropPreviewEmpty => 'Nothing playing';

  @override
  String get resetToDefault => 'Reset to default';

  @override
  String get general => 'General';

  @override
  String get downloads => 'Downloads';

  @override
  String get downloadManager => 'Download manager';

  @override
  String get downloadManagerSubtitle => '';

  @override
  String get wifiOnly => 'Wi-Fi only';

  @override
  String get wifiOnlySubtitle => '';

  @override
  String get downloadQuality => 'Download quality';

  @override
  String get chooseDownloadQuality => 'Choose download quality';

  @override
  String get downloadDirectory => 'Download folder';

  @override
  String get downloadDirectorySubtitle =>
      'Choose where downloaded songs are saved';

  @override
  String get downloadDirectoryCurrent => 'Current folder';

  @override
  String get downloadDirectoryDefaultLocation => 'Default location';

  @override
  String get downloadDirectoryExportMoved =>
      'To get them out, open Local music settings and use \'Export downloaded songs\'.';

  @override
  String get downloadDirectoryNote =>
      'Only new downloads move to this folder. Existing files stay put.';

  @override
  String get downloadDirectoryChoose => 'Choose folder';

  @override
  String get downloadDirectoryPickerTitle => 'Choose download folder';

  @override
  String get downloadDirectoryChanged => 'Download folder updated';

  @override
  String get downloadDirectoryRestored =>
      'Restored the default download folder';

  @override
  String get downloadDirectoryNotWritable =>
      'That location isn\'t writable. Choose another folder.';

  @override
  String get downloadDirectoryUnsupported =>
      'That location can\'t hold downloads. Choose a regular folder.';

  @override
  String get downloadDirectoryFallbackActive =>
      'The folder you chose couldn\'t be opened, so downloads are temporarily using the default location. Pick the folder again to restore it.';

  @override
  String get downloadDirectoryUnavailable => 'The chosen folder is unavailable';

  @override
  String get downloadLocation => 'Download folder';

  @override
  String get downloadLocationSubtitle =>
      'Export downloaded songs to the system Downloads folder';

  @override
  String get downloadLocationPrivate => 'App private folder';

  @override
  String get downloadLocationBody =>
      'The system keeps apps out of public folders, so songs live in the app\'s own folder and file managers can\'t see them. Exporting puts a copy in the system Downloads folder; the originals stay put.';

  @override
  String get downloadLocationBodyAndroid =>
      'Android doesn\'t let apps write freely to public folders, so songs live in the app\'s own folder. Exporting puts a copy in Downloads/Koyze; the originals stay put, and the copies survive uninstalling the app.';

  @override
  String get downloadLocationBodyIos =>
      'iOS keeps apps isolated, so songs live in the app\'s own folder. When exporting you pick a folder in the Files app for the copies, and that choice is remembered.';

  @override
  String downloadLocationExportCount(int count) {
    return '$count ready to export';
  }

  @override
  String get downloadLocationExport => 'Export downloaded songs';

  @override
  String get downloadLocationExporting => 'Exporting…';

  @override
  String get downloadLocationEmpty => 'No finished downloads yet';

  @override
  String downloadLocationExported(int count) {
    return 'Exported $count songs to Downloads';
  }

  @override
  String downloadLocationPartial(int done, int failed) {
    return 'Export finished: $done succeeded, $failed failed';
  }

  @override
  String get downloadLocationCancelled => 'Export cancelled';

  @override
  String get downloadLocationFailed => 'Export failed. Try again later.';

  @override
  String get data => 'Data';

  @override
  String get dataAndSync => 'Data & sync';

  @override
  String get backup => 'Back up';

  @override
  String get backupSubtitle =>
      'Export playlists, ratings, platforms and settings';

  @override
  String get restore => 'Restore';

  @override
  String get restoreSubtitle =>
      'Overwrite playlists, ratings and settings from a backup';

  @override
  String get clearCache => 'Clear cache';

  @override
  String get clearCacheSubtitle =>
      'Playback cache, artwork cache, and temporary files';

  @override
  String get about => 'About';

  @override
  String get version => 'Version';

  @override
  String get deviceUuid => 'Device UUID';

  @override
  String get loading => 'Loading…';

  @override
  String get deviceUuidCopied => 'Device UUID copied';

  @override
  String get diagnostics => 'Live diagnostics';

  @override
  String get diagnosticsSubtitle =>
      'Records while the panel is open; cleared when closed';

  @override
  String get volume => 'Volume';

  @override
  String get mute => 'Mute';

  @override
  String get unmute => 'Unmute';

  @override
  String get download => 'Download';

  @override
  String get addedToDownloads => 'Added to the download queue';

  @override
  String get downloadFailed => 'Could not add download';

  @override
  String get exportBackupTitle => 'Export Koyze backup';

  @override
  String get restoreSucceeded => 'Restore complete';

  @override
  String get chooseCache => 'Choose what to clear';

  @override
  String get selectAll => 'Select all';

  @override
  String get playbackCache => 'Playback cache';

  @override
  String get playbackCacheSubtitle => 'Songs cached automatically';

  @override
  String get artworkCache => 'Artwork cache';

  @override
  String get artworkCacheSubtitle => 'Album artwork cache';

  @override
  String get tempFiles => 'Temporary files';

  @override
  String get tempFilesSubtitle => 'System temporary files';

  @override
  String get cacheKeepNote =>
      'Manual downloads stay. A song that is playing keeps its cache.';

  @override
  String get clear => 'Clear';

  @override
  String get cacheCleared => 'Selected cache cleared';

  @override
  String get cancelSleepTimer => 'Cancel sleep timer';

  @override
  String get chineseInterface => 'Chinese interface';

  @override
  String get englishInterface => 'English interface';

  @override
  String get shortcuts => 'Shortcuts';

  @override
  String get shortcutSettings => 'Shortcut settings';

  @override
  String get closeShortcutSettings => 'Close shortcut settings';

  @override
  String get searchSongsHint => 'Songs, artists, playlists...';

  @override
  String get heroCardSettings => 'Home card';

  @override
  String get heroCardSettingsAction => 'Home card settings';

  @override
  String get heroCardActionShort => 'Card';

  @override
  String get closeHeroCardSettings => 'Close home card settings';

  @override
  String get heroCardHint => 'Only one home card can be enabled.';

  @override
  String get heroPlayMode => 'Play button mode';

  @override
  String get heroPlayModeHint => 'Affects the home card only.';

  @override
  String get favorites => 'Favorites';

  @override
  String get forYou => 'For You';

  @override
  String get aiRecommend => 'Ask AI to improve recommendations';

  @override
  String get localMusic => 'Local music';

  @override
  String get nasLibrary => 'NAS library';

  @override
  String get recentPlays => 'Recently played';

  @override
  String get playInOrder => 'In order';

  @override
  String get shufflePlay => 'Shuffle';

  @override
  String get repeatOne => 'Repeat one';

  @override
  String get playInOrderHint => 'Play the list in order and repeat';

  @override
  String get shufflePlayHint => 'Play in random order';

  @override
  String get repeatOneHint => 'Repeat the current song';

  @override
  String get noFavoritesYet => 'No favorites yet';

  @override
  String get recommendAfterFavorites => 'Favorite songs to get recommendations';

  @override
  String get heroRecentEmpty => 'Nothing played yet';

  @override
  String get chooseFolderToScan => 'Choose a folder to scan this device';

  @override
  String get nasHosts => 'Navidrome / Emby / Plex / Synology';

  @override
  String get loadSongsFailed => 'Could not load songs';

  @override
  String get playFailed => 'Playback failed';

  @override
  String get noSongsOnServer => 'No songs on the server yet';

  @override
  String get retry => 'Retry';

  @override
  String get otherPlatform => 'Other';

  @override
  String get featured => 'Picks';

  @override
  String get noChartData => 'No chart data';

  @override
  String get chartsHidden =>
      'Every chart is hidden\nTurn them back on from the top right';

  @override
  String get chartSettings => 'Chart settings';

  @override
  String get chartSettingsShort => 'Manage';

  @override
  String chartVisibilityRatio(int visible, int total) {
    return '$visible of $total shown';
  }

  @override
  String get chartSettingsHint => 'Turn a hidden chart back on here.';

  @override
  String get refreshCharts => 'Refresh charts';

  @override
  String get otherCharts => 'Other charts';

  @override
  String get moreCharts => 'More charts';

  @override
  String chartSongCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '$count song',
    );
    return '$_temp0';
  }

  @override
  String get noSongData => 'No songs';

  @override
  String get showAll => 'Show all';

  @override
  String get back => 'Back';

  @override
  String get defaultFirst => 'Shown first';

  @override
  String get importPlaylist => 'Import playlist';

  @override
  String get newPlaylist => 'New playlist';

  @override
  String get searchLibraryHint => 'Search songs or playlists';

  @override
  String get clearSearch => 'Clear search';

  @override
  String get clearResults => 'Clear';

  @override
  String get customPlaylists => 'Custom playlists';

  @override
  String get sortPlaylists => 'Sort playlists';

  @override
  String get nothingMatched => 'No matching songs or playlists';

  @override
  String get createPlaylist => 'Create playlist';

  @override
  String get playlistName => 'Playlist name';

  @override
  String get descriptionOptional => 'Description (optional)';

  @override
  String get create => 'Create';

  @override
  String get editPlaylist => 'Edit playlist';

  @override
  String get save => 'Save';

  @override
  String get sortBy => 'Sort by';

  @override
  String get recentlyAdded => 'Recently added';

  @override
  String get sortByName => 'Name';

  @override
  String get sortByCount => 'Song count';

  @override
  String get pastePlaylistLink => 'Paste a share link or playlist ID';

  @override
  String get closeImport => 'Close import';

  @override
  String get sourcePlatform => 'Source';

  @override
  String get playlistLinkOrId => 'Link or ID';

  @override
  String get enterLinkOrId => 'Enter a link or ID';

  @override
  String get importAction => 'Import';

  @override
  String get parsingPlaylist => 'Reading playlist…';

  @override
  String get parsePlaylist => 'Read playlist';

  @override
  String get addAllToFavorites => 'Add all to Favorites';

  @override
  String get addFailed => 'Could not add';

  @override
  String get alreadyInFavorites => 'Those songs are already in Favorites';

  @override
  String get deletePlaylist => 'Delete playlist';

  @override
  String get deleteFailed => 'Could not delete';

  @override
  String get createFailed => 'Could not create';

  @override
  String get saveFailed => 'Could not save';

  @override
  String get choosePlatform => 'Choose a source';

  @override
  String get platform => 'Source';

  @override
  String get importTabLink => 'Link';

  @override
  String get importTabFile => 'File';

  @override
  String get playlistImportNoPlatforms =>
      'Import a platform JSON that declares playlist support first';

  @override
  String get importM3uHint => 'Choose a text playlist from your device';

  @override
  String get importM3uPick => 'Choose playlist file';

  @override
  String get importM3uPickHint => 'Choose a text playlist file, not audio.';

  @override
  String get importM3uOnlyLocal =>
      'Only matches songs already in your local library; nothing is searched online';

  @override
  String get importFileIsAudio =>
      'That is an audio file, not a playlist. Pick an M3U, PLS, XSPF, WPL or TXT file.';

  @override
  String get importFileBinary =>
      'That file is not readable text. Pick a text playlist.';

  @override
  String get importFileEmpty => 'No usable entries in that playlist';

  @override
  String get importFileMalformed =>
      'That playlist could not be parsed. Check that the file is complete.';

  @override
  String get searchFieldHint => 'Songs, playlists...';

  @override
  String get searchAction => 'Search';

  @override
  String get noResults => 'No results';

  @override
  String get searchEmptyHint => 'Try another keyword, or switch sources.';

  @override
  String get searchPlaylistEmptyHint =>
      'Try another keyword, or pick a source that searches playlists.';

  @override
  String get searchErrorTitle => 'Search unavailable';

  @override
  String get searchAllSources => 'Search all sources';

  @override
  String get viewAll => 'View all';

  @override
  String get loadMore => 'Load more';

  @override
  String get localTag => 'Local';

  @override
  String searchFeedEnd(int count) {
    return '— End · $count results —';
  }

  @override
  String get onlineMusic => 'Online';

  @override
  String get slideForMore => 'Scroll for more';

  @override
  String get moreActions => 'More';

  @override
  String get searchHistory => 'Recent searches';

  @override
  String get clearHistory => 'Clear';

  @override
  String get hotSearch => 'Trending';

  @override
  String get loadingEllipsis => 'Loading...';

  @override
  String get playNow => 'Play now';

  @override
  String get addToPlaylist => 'Add to playlist';

  @override
  String get favorite => 'Favorite';

  @override
  String get unfavorite => 'Unfavorite';

  @override
  String get favoriteFailed => 'Could not favorite';

  @override
  String get playbackProgress => 'Playback progress';

  @override
  String get nothingPlaying => 'Nothing playing';

  @override
  String get unknownQuality => 'Unknown quality';

  @override
  String get resolvingQuality => 'Resolving…';

  @override
  String get collapsePlayer => 'Close player';

  @override
  String get backToArtwork => 'Back to artwork';

  @override
  String get nowPlaying => 'Now playing';

  @override
  String get lyrics => 'Lyrics';

  @override
  String get more => 'More';

  @override
  String get openLyrics => 'Open lyrics';

  @override
  String get playMode => 'Play mode';

  @override
  String get previous => 'Previous';

  @override
  String get next => 'Next';

  @override
  String get queue => 'Queue';

  @override
  String get dislikeAndSkip => 'Dislike and skip';

  @override
  String get dislikedNote =>
      'Marked as disliked. It will be skipped next time.';

  @override
  String get dislikeFailed => 'Could not mark dislike';

  @override
  String get queueLoadFailed => 'Full list failed. Showing the current queue.';

  @override
  String get queueEmpty => 'Queue is empty';

  @override
  String get playlistMissing => 'Playlist not found';

  @override
  String get exitMultiSelect => 'Done';

  @override
  String get cancelEdit => 'Cancel edit';

  @override
  String get deselectAll => 'Deselect all';

  @override
  String get downloadSelected => 'Download selected';

  @override
  String get unfavoriteSelected => 'Remove selected from Favorites';

  @override
  String get playAll => 'Play all';

  @override
  String get alreadyFavorited => 'Already in Favorites';

  @override
  String get actionFailedShort => 'Action failed';

  @override
  String get favoriteAll => 'Favorite all';

  @override
  String get editInfo => 'Edit details';

  @override
  String get manualSort => 'Manual order';

  @override
  String get sortByTitle => 'Sort by title';

  @override
  String get sortByArtist => 'Sort by artist';

  @override
  String get sortByDuration => 'Sort by duration';

  @override
  String get duplicateSongs => 'Duplicate songs';

  @override
  String get clearFavorites => 'Clear favorites';

  @override
  String get noSongs => 'No songs';

  @override
  String get addLocalMusicFolder => 'Add folder';

  @override
  String get localArtworkMissingTitle => 'Add artwork to local music';

  @override
  String get localArtworkMissingBody =>
      'Some local songs have no artwork. Open local music settings to run matching?';

  @override
  String get goToLocalMusic => 'Open';

  @override
  String get dontRemindAgain => 'Don\'t remind me again';

  @override
  String get locateFailed => 'Could not find the song';

  @override
  String get play => 'Play';

  @override
  String get removeFromPlaylist => 'Remove from playlist';

  @override
  String get removeFailed => 'Could not remove';

  @override
  String get nothingSelectedToDownload => 'No selected songs to download';

  @override
  String get nothingSelectedToUnfavorite =>
      'No selected songs to remove from Favorites';

  @override
  String get unfavoriteFailed => 'Could not remove from Favorites';

  @override
  String get descriptionLabel => 'Description';

  @override
  String get clearFavoritesTitle => 'Clear favorites?';

  @override
  String get confirmClear => 'Clear';

  @override
  String get favoritesAlreadyEmpty => 'Favorites is already empty';

  @override
  String get delete => 'Delete';

  @override
  String get close => 'Close';

  @override
  String get pause => 'Pause';

  @override
  String get refresh => 'Refresh';

  @override
  String get connect => 'Connect';

  @override
  String get reset => 'Reset';

  @override
  String get remove => 'Remove';

  @override
  String get start => 'Start';

  @override
  String get log => 'Log';

  @override
  String get edit => 'Edit';

  @override
  String get export => 'Export';

  @override
  String get customPreset => 'Custom';

  @override
  String get presets => 'Presets';

  @override
  String get pauseAll => 'Pause all';

  @override
  String get waiting => 'Waiting';

  @override
  String get done => 'Done';

  @override
  String get all => 'All';

  @override
  String get username => 'Username';

  @override
  String get password => 'Password';

  @override
  String get login => 'Log in';

  @override
  String get register => 'Register';

  @override
  String get pleaseWait => 'Please wait…';

  @override
  String get notice => 'Notice';

  @override
  String get success => 'Success';

  @override
  String get warning => 'Warning';

  @override
  String get error => 'Error';

  @override
  String get dismissNotification => 'Dismiss';

  @override
  String get somethingWentWrong => 'Something went wrong';

  @override
  String get notPlaying => 'Not playing';

  @override
  String get noLyrics => 'No lyrics';

  @override
  String get openNowPlaying => 'Open Now Playing';

  @override
  String get previousPage => 'Previous page';

  @override
  String get nextPage => 'Next page';

  @override
  String get choosePage => 'Choose page';

  @override
  String get preparingApp => 'Preparing Koyze';

  @override
  String get startupFailed => 'Koyze could not start';

  @override
  String get startupLoading => 'Loading your library and player…';

  @override
  String get retryStartup => 'Try again';

  @override
  String get lyricsLoading => 'Loading lyrics';

  @override
  String get fetchingLyrics => 'Fetching lyrics';

  @override
  String get lyricsFailed => 'Could not load lyrics';

  @override
  String get checkNetwork => 'Check the connection and try again';

  @override
  String get lyricsEmpty => 'No lyrics';

  @override
  String get lyricsUnavailable => 'No lyric file for this song';

  @override
  String get searchLyrics => 'Search lyrics';

  @override
  String get equalizerUnavailable => 'Equalizer is not available here';

  @override
  String get equalizerUnavailableBody =>
      'The equalizer needs an audio-effects channel. AVPlayer on iOS and macOS, and Media Foundation on Windows, do not expose one, so it cannot take effect here.';

  @override
  String get equalizerEngineFallback =>
      'Equalizer unavailable: audio engine fell back';

  @override
  String get equalizerEngineFallbackBody =>
      'This platform should support the equalizer through libmpv, but the app is currently running the just_audio fallback — usually because libmpv failed to load. Reinstalling the full package, or sharing the mpv lines from the startup log, will pin down the cause.';

  @override
  String get equalizerHint => 'Adjust the tone for every source';

  @override
  String get unavailableOnPlatform => 'Not available on this platform';

  @override
  String get gainDb => 'Gain (dB)';

  @override
  String get enableEqualizerToAdjust => 'Turn the equalizer on to adjust';

  @override
  String get bandsPending =>
      'Player not connected. Showing a typical 5-band layout until playback starts.';

  @override
  String get localMusicSettings => 'Local music';

  @override
  String get rescan => 'Scan again';

  @override
  String get rescanEntryTitle => 'Refresh and match';

  @override
  String get rescanEntrySubtitle => 'Refresh your local music library';

  @override
  String get noLocalSongs =>
      'No local songs yet\nAdd a folder, or wait for downloads to be scanned';

  @override
  String get localLibraryTitle => 'On this device';

  @override
  String get folderPickerHint => 'Add a music folder';

  @override
  String get androidMediaStore => 'Android MediaStore · scanned first';

  @override
  String get writeTags => 'Write tags (experimental)';

  @override
  String get writeTagsHint => 'Write matched details to song files';

  @override
  String get pickFolderFailed => 'Could not choose a music folder';

  @override
  String get chooseMusicFolder => 'Choose a music folder';

  @override
  String get chooseFolderFailed => 'Could not choose a folder';

  @override
  String get safImporting => 'Importing the music folder…';

  @override
  String get scanAndroidFailed => 'Could not scan the Android music folder';

  @override
  String get mediaStoreScanning =>
      'Scanning local music with Android MediaStore…';

  @override
  String get mediaStoreEmpty => 'MediaStore returned no audio';

  @override
  String get tryingAllFiles =>
      'MediaStore is unavailable. Trying all-files access…';

  @override
  String get openingSaf =>
      'All-files access is unavailable. Opening folder access…';

  @override
  String get androidAccessDenied => 'Android music access was not granted';

  @override
  String get androidAuthFailed => 'Android music access failed';

  @override
  String get matchingOnline => 'Matching online songs…';

  @override
  String get scanFailed => 'Scan failed';

  @override
  String get noLocalSources => 'No local music folders yet';

  @override
  String get rescanning => 'Scanning local music again…';

  @override
  String get rescanFailed => 'Could not scan again';

  @override
  String get noWritableSongs => 'No local songs to write';

  @override
  String get writingTags => 'Writing tags back to the files…';

  @override
  String get noTagsToWrite => 'No tags to write back';

  @override
  String get writeTagsFailed => 'Could not write tags';

  @override
  String get folderRemoved => 'Folder removed';

  @override
  String get downloadsTitle => 'Downloads';

  @override
  String get deleteFinishedDownloads => 'Delete finished downloads';

  @override
  String get clearFailedTasks => 'Clear failed downloads';

  @override
  String get noDownloadTasks => 'No downloads';

  @override
  String get noTasks => 'Nothing here';

  @override
  String get downloadSpeed => 'Speed';

  @override
  String get downloaded => 'Downloaded';

  @override
  String get linkExpired => 'Link expired. Download failed.';

  @override
  String get deleteFiles => 'Delete files';

  @override
  String get clearFailedAction => 'Clear';

  @override
  String get listeningStatsEmpty => 'No listening data yet';

  @override
  String get statsPosterGenerate => 'Listening poster';

  @override
  String get statsPosterTitle => 'Koyze · Listening Report';

  @override
  String get statsPosterPeriodWeek => 'This week';

  @override
  String get statsPosterPeriodMonth => 'This month';

  @override
  String get statsPosterPeriodYear => 'This year';

  @override
  String get statsPosterPeriodAll => 'All time';

  @override
  String statsPosterHoursMinutes(Object h, Object m) {
    return '$h hr $m min';
  }

  @override
  String statsPosterFacts(Object days, Object songs) {
    return '$days days · $songs songs';
  }

  @override
  String statsPosterFavoriteHour(Object hour) {
    return 'Most active at $hour:00';
  }

  @override
  String get statsPosterTopSongs => 'Top songs';

  @override
  String get statsPosterTopArtist => 'Top artist';

  @override
  String get statsPosterHourChart => 'Listening through the day';

  @override
  String get statsPosterSaved => 'Poster saved';

  @override
  String get listeningStatsEmptyHint =>
      'Play a few songs and a report will show up here';

  @override
  String get playCount => 'Plays';

  @override
  String get listenTime => 'Time';

  @override
  String get activeDays => 'Active days';

  @override
  String get trackCount => 'Tracks';

  @override
  String get dailyPlays => 'Daily plays';

  @override
  String get songs => 'Songs';

  @override
  String get artists => 'Artists';

  @override
  String get albums => 'Albums';

  @override
  String get noData => 'No data';

  @override
  String get loadFailed => 'Could not load';

  @override
  String get noDuplicateFavorites => 'No duplicate songs in Favorites';

  @override
  String get selectRecommended => 'Select suggested';

  @override
  String get working => 'Working…';

  @override
  String get removeSelected => 'Remove selected';

  @override
  String get removeGroupSelected => 'Remove selected in this group';

  @override
  String get keepSuggested => 'Keep';

  @override
  String get hasLyricsMark => ' · Lyrics';

  @override
  String get addedToPlaylist => 'Added to playlist';

  @override
  String get playlistCreatedAndAdded => 'Playlist created';

  @override
  String get collapseNewPlaylist => 'Hide new playlist';

  @override
  String get newPlaylistName => 'New playlist name';

  @override
  String get basedOnFavorites => 'Based on music you like';

  @override
  String get noRecommendations => 'No recommendations yet';

  @override
  String get recommendationsNeedFavorites =>
      'After Favorites reaches 100 songs, 30 are picked at random';

  @override
  String get playlistEmpty => 'This playlist is empty';

  @override
  String get playlistEmptyNas => 'This playlist is empty';

  @override
  String get connectionSettings => 'Connection';

  @override
  String get scraping => 'Matching';

  @override
  String get scrapeArtworkLyrics => 'Match artwork and lyrics';

  @override
  String get goConnect => 'Connect';

  @override
  String get noOnlineMatch => 'No online artwork or lyrics matched';

  @override
  String get welcome => 'Welcome to Koyze';

  @override
  String get welcomeBody =>
      'Sign in to sync favorites, playlists, settings, and custom sources across devices.';

  @override
  String get serverAddress => 'Server address';

  @override
  String get syncUsernameHint => 'Account name';

  @override
  String get syncPasswordHint => 'Account password';

  @override
  String get registerAndSync => 'Create account and sync';

  @override
  String get loginAndSync => 'Log in and sync';

  @override
  String get backToLogin => 'I already have an account';

  @override
  String get needAccount => 'Need an account? Register';

  @override
  String get skipStep => 'Skip for now';

  @override
  String get skipStepHint =>
      'You can still play locally. Add an account later in Settings → Sync.';

  @override
  String get fillServerLogin => 'Enter the server, username, and password';

  @override
  String get loginFailed => 'Could not log in';

  @override
  String get syncTitle => 'Sync';

  @override
  String get syncAccount => 'Sync account';

  @override
  String get workersServer => 'Workers server';

  @override
  String get workersUnset => 'Not set (for example https://xxx.workers.dev)';

  @override
  String get notLoggedIn => 'Not signed in';

  @override
  String get loginToSync => 'Sign in to sync cloud playlists';

  @override
  String get syncing => 'Syncing…';

  @override
  String get syncExplainer =>
      'Search and playback stay on this device. The cloud keeps your account, playlists, settings, and sources.';

  @override
  String get syncScopeTitle => 'What syncs';

  @override
  String get syncScopeIncluded =>
      'Synced: playlists and favorites, ratings, custom sources, imported platform APIs, audio and download quality, appearance and liquid glass, lyric layout, precache, audio enhancement, spectrum, chart layout, home shortcuts.';

  @override
  String get syncScopeLocalOnly =>
      'This device only: light/dark theme, volume and speed, desktop lyrics window, download folder, car/landscape form factor, equalizer, and any NAS/Subsonic/AI address or credential.';

  @override
  String get eventSync => 'Sync changes';

  @override
  String get syncNow => 'Sync now';

  @override
  String get mergingEvents => 'Merging changes from this device and the cloud…';

  @override
  String get syncDoesNotOverwrite =>
      'Uploads local changes and downloads other devices. Nothing is overwritten.';

  @override
  String get offlineUntilNetwork =>
      'Saved on this device. Syncs when the network returns.';

  @override
  String get logOut => 'Log out';

  @override
  String get logOutHint =>
      'Favorites, playlists, ratings, history, downloads, and cache stay. Only the login is cleared.';

  @override
  String get loggedOut => 'Logged out';

  @override
  String get userAdmin => 'Users (admin)';

  @override
  String get userAdminHint => 'Create, delete, or reset passwords';

  @override
  String get workersAddress => 'Workers address';

  @override
  String get serverReachable => 'Server is reachable';

  @override
  String get savedHealthFailed =>
      'Saved, but the health check failed. Try again after deploy.';

  @override
  String get httpsRequired => 'The server address must use HTTPS';

  @override
  String get enterServerFirst => 'Enter the server address first';

  @override
  String get loginSucceeded => 'Signed in';

  @override
  String get failed => 'Failed';

  @override
  String get syncFinished => 'Sync finished';

  @override
  String get userList => 'Users';

  @override
  String get newUser => 'New user';

  @override
  String get userCreated => 'User created';

  @override
  String get customSourcesTitle => 'Custom sources';

  @override
  String get importLocalScript => 'Import a script file';

  @override
  String get importFromLink => 'Import from a link';

  @override
  String get addManually => 'Add manually';

  @override
  String get pasteScript => 'Paste a script';

  @override
  String get noCustomSources => 'No custom sources';

  @override
  String get addCustomSourceHint =>
      'Import and enable a source to play online music.';

  @override
  String get importScriptOk => 'Script imported';

  @override
  String get importScriptBad => 'Import failed. The script format is wrong.';

  @override
  String get addCustomSource => 'Add a custom source';

  @override
  String get sourceName => 'Name';

  @override
  String get author => 'Author';

  @override
  String get script => 'Script';

  @override
  String get editCustomSource => 'Edit custom source';

  @override
  String get httpsLinkRequired => 'Enter a valid HTTPS link';

  @override
  String get importOk => 'Imported';

  @override
  String get importLinkBad => 'Import failed. Check the link or the script.';

  @override
  String get update => 'Update';

  @override
  String sourceUpdateOk(String name) {
    return '$name updated';
  }

  @override
  String get sourceUpdateFailed =>
      'Update failed. Check the link and try again.';

  @override
  String get directDownloadHint => 'Paste a direct link to the script file';

  @override
  String get clipboardEmpty => 'The clipboard has no link';

  @override
  String get clipboardPermissionDenied =>
      'Clipboard access is not granted. Long-press the field to paste.';

  @override
  String get clipboard => 'Clipboard';

  @override
  String get importCustomSource => 'Import a custom source';

  @override
  String get lxScriptHint => 'LX Music scripts are supported';

  @override
  String get pasteScriptHint => 'Paste an LX Music script or JSON…';

  @override
  String get importFormatBad => 'Import failed. Check the script format.';

  @override
  String get exportCustomSource => 'Export custom source';

  @override
  String sourceExported(String file) {
    return 'Exported $file';
  }

  @override
  String sourceExportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get deleteCustomSource => 'Delete custom source';

  @override
  String get logCopied => 'Log copied';

  @override
  String get noLog => 'No log yet';

  @override
  String get copyLog => 'Copy log';

  @override
  String get enterUsername => 'Enter a username';

  @override
  String get enterPassword => 'Enter a password';

  @override
  String get enterPasswordOrToken => 'Enter a password or X-Plex-Token';

  @override
  String get connectFailed => 'Could not connect';

  @override
  String get nasServerTitle => 'NAS music server';

  @override
  String get usernameOptional => 'Username (optional)';

  @override
  String get plexAccountHint => 'plex.tv account. Leave empty to use a token.';

  @override
  String get serverLoginName => 'Server username';

  @override
  String get passwordOrToken => 'Password / token';

  @override
  String get passwordSaved => 'Saved. Enter it again only when reconnecting.';

  @override
  String get passwordOrPlexToken => 'Password or X-Plex-Token';

  @override
  String get serverPassword => 'Server password';

  @override
  String get webDavRootPath => 'Root folder';

  @override
  String get webDavRootPathHint => '/music';

  @override
  String get webDavAuthMethod => 'Authentication';

  @override
  String get webDavBasicAuth => 'Username / password';

  @override
  String get webDavBearerAuth => 'Bearer token';

  @override
  String get webDavTokenHint => 'Paste an access token';

  @override
  String get webDavRootPathInvalid =>
      'Root folder must be a path such as /music';

  @override
  String get webDavScanFailed => 'WebDAV library scan failed';

  @override
  String get showPassword => 'Show password';

  @override
  String get hidePassword => 'Hide password';

  @override
  String get legacyAuth => 'Legacy sign-in';

  @override
  String get legacyAuthHint =>
      'Use only if token sign-in fails; the password is sent in plain text.';

  @override
  String get reconnect => 'Reconnect';

  @override
  String get disconnect => 'Disconnect';

  @override
  String get diagnosticsTitle => 'Diagnostics';

  @override
  String get minimize => 'Minimize';

  @override
  String get copyVisible => 'Copy current tab';

  @override
  String get closeDiagnostics => 'Close diagnostics';

  @override
  String get clearMemoryLog => 'Clear log';

  @override
  String get diagnosticsRecording => 'Recording';

  @override
  String get diagnosticsFilterAll => 'All';

  @override
  String get diagnosticsFilterWarnings => 'Warnings';

  @override
  String get diagnosticsFilterErrors => 'Errors';

  @override
  String get diagnosticsJumpLatest => 'Jump to latest';

  @override
  String get diagnosticsEmptyHint => 'New logs appear here as they happen.';

  @override
  String get diagnosticsHint =>
      'Logs stay in memory and normally clear when you close this panel.';

  @override
  String get stoppedAfterRepeatedFailures =>
      'Five songs failed in a row. Autoplay stopped.';

  @override
  String get autoplayNextFailed =>
      'Could not play the next song. Open Koyze and try again.';

  @override
  String get reloadingSong => 'Playback failed. Reloading.';

  @override
  String get tryingNextSong => 'Playback failed. Trying the next song.';

  @override
  String backupExported(String path) {
    return 'Backup saved to $path';
  }

  @override
  String backupFailed(String error) {
    return 'Backup failed: $error';
  }

  @override
  String restoreFailed(String error) {
    return 'Restore failed: $error';
  }

  @override
  String cacheClearedRetained(int count) {
    return 'Cache cleared. $count songs still in use were kept.';
  }

  @override
  String clearFailed(String error) {
    return 'Could not clear cache: $error';
  }

  @override
  String minutes(int count) {
    return '$count min';
  }

  @override
  String stopsInMinutes(int count) {
    return 'Playback stops in $count min';
  }

  @override
  String playAction(String mode, String target) {
    return '$mode $target';
  }

  @override
  String recommendedSongs(int count) {
    return '$count songs for you';
  }

  @override
  String songCount(int count) {
    return '$count songs';
  }

  @override
  String loadingHost(String host) {
    return 'Loading $host';
  }

  @override
  String actionFailed(String action, String error) {
    return '$action failed: $error';
  }

  @override
  String failedWith(String label, String error) {
    return '$label: $error';
  }

  @override
  String nowPlayingNamed(String name) {
    return 'Playing $name';
  }

  @override
  String playNamed(String name) {
    return 'Play $name';
  }

  @override
  String chartCount(int count) {
    return '$count charts';
  }

  @override
  String hiddenUntil(String name) {
    return 'Hidden until you turn on “$name”';
  }

  @override
  String songsHeader(int count) {
    return 'Songs ($count)';
  }

  @override
  String playlistsHeader(int count) {
    return 'Playlists ($count)';
  }

  @override
  String importProgress(int loaded, int total) {
    return '$loaded/$total';
  }

  @override
  String confirmImport(int count) {
    return 'Import all $count songs into a local playlist?';
  }

  @override
  String importedFrom(String source) {
    return 'Imported from $source';
  }

  @override
  String importedResult(String name, int count) {
    return 'Imported “$name”, $count songs';
  }

  @override
  String parsingProgress(String progress) {
    return 'Reading $progress';
  }

  @override
  String addedToFavorites(int count) {
    return 'Added $count to Favorites';
  }

  @override
  String searchFailed(String error) {
    return 'Search failed: $error';
  }

  @override
  String searchEmptyTitle(String query) {
    return 'Nothing for \"$query\"';
  }

  @override
  String localArtist(String singer) {
    return '$singer · Local';
  }

  @override
  String queueTitle(int count) {
    return 'Queue ($count)';
  }

  @override
  String selectedCount(int count) {
    return '$count selected';
  }

  @override
  String playlistTitleCount(String name, int count) {
    return '$name ($count)';
  }

  @override
  String favoritedSongs(int count) {
    return 'Added $count songs to Favorites';
  }

  @override
  String queuedDownloads(int count) {
    return 'Added $count songs to downloads';
  }

  @override
  String unfavoritedSongs(int count) {
    return 'Removed $count songs from Favorites';
  }

  @override
  String clearFavoritesBody(int count) {
    return 'Remove $count songs from Favorites. This cannot be undone, and it does not delete the original files or playlist songs.';
  }

  @override
  String deletePlaylistConfirm(String name) {
    return 'Delete “$name”?';
  }

  @override
  String pagePosition(int page, int count) {
    return 'Page $page / $count';
  }

  @override
  String startupFailedHint(String error) {
    return 'Open Koyze again. If this keeps happening, check Diagnostics in Settings.\n$error';
  }

  @override
  String bandsReady(int count, String range) {
    return 'Device bands: $count ($range)';
  }

  @override
  String localSongCount(int count) {
    return '$count local songs\nPlay them from Playlists > Local music';
  }

  @override
  String mediaStoreHint(int count) {
    return '$count folders configured';
  }

  @override
  String get downloadFolder => 'Downloads · added automatically';

  @override
  String importingCount(int done, int total) {
    return 'Importing $done / $total';
  }

  @override
  String mediaStoreImporting(int done, int total) {
    return 'MediaStore $done / $total';
  }

  @override
  String allFilesScanning(int done, int total) {
    return 'Scanning $done / $total';
  }

  @override
  String scanningPath(String path) {
    return 'Scanning $path…';
  }

  @override
  String readingMetadata(int done, int total) {
    return 'Reading tags $done / $total';
  }

  @override
  String scrapingCount(int done, int total) {
    return 'Matching $done / $total';
  }

  @override
  String localUpdated(int count) {
    return 'Local music updated ($count songs)';
  }

  @override
  String writingTagsCount(int done, int total) {
    return 'Writing tags $done / $total';
  }

  @override
  String tagsWritten(int written, int attempted) {
    return 'Tags written: $written / $attempted';
  }

  @override
  String activeHeader(int count) {
    return 'Active ($count)';
  }

  @override
  String finishedHeader(int count) {
    return 'Finished ($count)';
  }

  @override
  String downloadingPercent(String percent) {
    return 'Downloading $percent%';
  }

  @override
  String pausedPercent(String singer, String percent) {
    return '$singer · Paused $percent%';
  }

  @override
  String deleteFinishedBody(int count) {
    return 'Delete $count finished downloads and their audio files? This cannot be undone.';
  }

  @override
  String clearFailedBody(int count) {
    return 'Delete $count failed downloads and leftover files?';
  }

  @override
  String dailyPeak(int days, int maxCount) {
    return '$days days · peak $maxCount';
  }

  @override
  String statSubtitle(String subtitle, int count) {
    return '$subtitle · $count plays';
  }

  @override
  String duplicateGroup(String artist, int count) {
    return '$artist · $count versions · select the ones to remove';
  }

  @override
  String removedDuplicates(int count) {
    return 'Removed $count duplicates';
  }

  @override
  String playlistSongCount(int count) {
    return '$count songs';
  }

  @override
  String recommendUpdated(int count) {
    return '$count songs · keeps updating';
  }

  @override
  String scrapingProgress(int done, int total) {
    return 'Matching $done / $total';
  }

  @override
  String notConnected(String name) {
    return '$name is not connected';
  }

  @override
  String connectedHost(String host) {
    return 'Connected to $host';
  }

  @override
  String matchedSongs(int matched, int total) {
    return 'Matched artwork and lyrics for $matched / $total songs';
  }

  @override
  String scrapeFailed(String error) {
    return 'Match failed: $error';
  }

  @override
  String nasPlaylistTitle(String name) {
    return '$name playlist';
  }

  @override
  String loggedInAs(String name) {
    return 'Signed in: $name';
  }

  @override
  String roleLine(String role) {
    return 'Role: $role';
  }

  @override
  String deviceLine(String id) {
    return 'Device: $id';
  }

  @override
  String timeLine(String time) {
    return 'Time: $time';
  }

  @override
  String syncFailed(String error) {
    return 'Sync failed: $error';
  }

  @override
  String adminUser(String id) {
    return 'Admin · id=$id';
  }

  @override
  String normalUser(String id) {
    return 'User · id=$id';
  }

  @override
  String deleteUser(String name) {
    return 'Delete $name';
  }

  @override
  String deletedUser(String name) {
    return 'Deleted $name';
  }

  @override
  String usersLoadFailed(String error) {
    return 'Could not load users: $error';
  }

  @override
  String sourceInitFailed(String name) {
    return '$name failed to start. Check the script.';
  }

  @override
  String importScriptFailed(String reason) {
    return 'Script import failed: $reason';
  }

  @override
  String readFileFailed(String error) {
    return 'Could not read the file: $error';
  }

  @override
  String deleteSourceConfirm(String name) {
    return 'Delete “$name”?';
  }

  @override
  String sourceLogTitle(String name) {
    return '$name log';
  }

  @override
  String disconnected(String name) {
    return 'Disconnected from $name';
  }

  @override
  String diagnosticsCount(int count) {
    return 'Log $count';
  }

  @override
  String playingQuoted(String name) {
    return 'Playing “$name”';
  }

  @override
  String unresolvedUrl(String title) {
    return 'Could not resolve “$title”. The source had no playable address, or the local cache failed.';
  }

  @override
  String playSongFailed(String title, String error) {
    return 'Could not play “$title”: $error';
  }

  @override
  String get quickTitle_theme => 'Theme';

  @override
  String get quickTitle_search => 'Search';

  @override
  String get quickTitle_playlists => 'Playlists';

  @override
  String get quickTitle_settings => 'App settings';

  @override
  String get quickTitle_sync => 'Cloud sync';

  @override
  String get quickTitle_local_scan => 'Scan device';

  @override
  String get quickTitle_leaderboard_settings => 'Chart settings';

  @override
  String get quickSubtitle_recommend => 'Based on what you play';

  @override
  String get quickSubtitle_local => 'Songs on this device';

  @override
  String get quickSubtitle_downloads => 'Tasks and progress';

  @override
  String get quickSubtitle_stats => 'Week, month, and year';

  @override
  String get quickSubtitle_sleep_timer => 'Stop playback on a timer';

  @override
  String get quickSubtitle_theme => 'Dark or light';

  @override
  String get quickSubtitle_favorites => '';

  @override
  String get quickSubtitle_recent => 'Pick up where you left off';

  @override
  String get quickSubtitle_leaderboard => 'Popular songs';

  @override
  String get quickSubtitle_search => '';

  @override
  String get quickSubtitle_playlists => 'Organize your playlists';

  @override
  String get quickSubtitle_settings => 'Quality, downloads, appearance';

  @override
  String get quickSubtitle_custom_source => 'Add or manage sources';

  @override
  String get quickSubtitle_sync => 'Sync favorites and playlists';

  @override
  String get quickSubtitle_local_scan => '';

  @override
  String get quickSubtitle_leaderboard_settings => 'Choose which charts show';

  @override
  String get quickSubtitle_audio_quality => 'Default quality';

  @override
  String get quickSubtitle_download_quality => 'Default quality';

  @override
  String get quickSubtitle_default_search => '';

  @override
  String get quickSubtitle_backup => 'Export playlists and settings';

  @override
  String get quickSubtitle_restore => 'Restore from a backup file';

  @override
  String get quickSubtitle_clear_cache => 'Free playback and artwork cache';

  @override
  String get quickSubtitle_diagnostic_log => 'Live runtime log';

  @override
  String get qualityText_flac24bit => 'Master';

  @override
  String get qualityText_flac => 'Lossless';

  @override
  String get presetName_flat => 'Flat';

  @override
  String get presetName_pop => 'Pop';

  @override
  String get presetName_rock => 'Rock';

  @override
  String get presetName_jazz => 'Jazz';

  @override
  String get presetName_classical => 'Classical';

  @override
  String get presetName_electronic => 'Electronic';

  @override
  String get presetName_folk => 'Folk';

  @override
  String get presetName_vocal => 'Vocal';

  @override
  String get presetName_bass => 'Bass boost';

  @override
  String get presetName_treble => 'Treble boost';

  @override
  String get connectedType_default => 'Connected to \$type';

  @override
  String get connectedType_default_2 => 'Connected to \$type \$version';

  @override
  String get currentConnection_default => 'Current: \$title · \$host';

  @override
  String get currentConnection_default_2 =>
      'Current: \$title · \$host · \$username';

  @override
  String get playlistLinkExample =>
      'Paste a share link supported by an imported platform, or enter its playlist ID.';

  @override
  String get sourceCheckTitle => 'Source check';

  @override
  String get sourceCheckStart => 'Run check';

  @override
  String get sourceCheckNeverRun => 'Not tested';

  @override
  String get sourceCheckTesting => 'Testing…';

  @override
  String sourceCheckSamplingFor(String platform) {
    return 'Preparing sample track: $platform';
  }

  @override
  String sourceCheckTestingProgress(String target, int done, int total) {
    return 'Testing: $target ($done/$total)';
  }

  @override
  String get sourceCheckRerun => 'Re-test';

  @override
  String sourceCheckSummary(int ok, int total, String time) {
    return '$ok/$total platforms usable · $time';
  }

  @override
  String get sourceCheckDetails => 'Test details';

  @override
  String get sourceCheckDetailsOpen => 'View test details';

  @override
  String get sourceCheckDetailsIntro =>
      'Each platform was tested with a sample track. See latency, size, and failures below.';

  @override
  String get sourceCheckVerdictOk => 'Works';

  @override
  String get sourceCheckVerdictSoft => 'Timed out';

  @override
  String get sourceCheckVerdictHard => 'Failed';

  @override
  String get sourceCheckDefaultQuality => 'Default quality';

  @override
  String get sourceCheckColdStart => 'Cold start';

  @override
  String sourceCheckSkipped(String platforms) {
    return 'Not tested (no sample track): $platforms';
  }

  @override
  String get sourceCheckNoDeclared => 'Script declares no testable platform';

  @override
  String get sourceCheckScriptFailed =>
      'Script failed to load, nothing to test';

  @override
  String get aiSettingsTitle => 'AI settings';

  @override
  String get aiSettingsIntro =>
      'Supports OpenAI-compatible endpoints. Your key is stored securely and sent only to this URL.';

  @override
  String get aiBaseUrl => 'API base URL';

  @override
  String get aiBaseUrlHint => 'https://api.deepseek.com/v1';

  @override
  String get aiModel => 'Model';

  @override
  String get aiModelHint => 'deepseek-chat';

  @override
  String get aiApiKey => 'API key';

  @override
  String get aiApiKeyHint => 'sk-...';

  @override
  String get aiApiKeyStoredHint => 'Saved — leave blank to keep it';

  @override
  String get aiTestConnection => 'Test connection';

  @override
  String get aiTesting => 'Testing…';

  @override
  String get aiTestOk => 'Connection works';

  @override
  String get aiConfigSaved => 'AI settings saved';

  @override
  String get aiConfigInvalid =>
      'Fill a valid http(s) URL, a model and a key first';

  @override
  String get aiErrorNotConfigured => 'AI is not configured yet';

  @override
  String get aiErrorUnauthorized => 'Key rejected — check the API key';

  @override
  String get aiErrorNotFound => 'Endpoint or model not found';

  @override
  String get aiErrorRateLimited => 'Rate limited — try again later';

  @override
  String get aiErrorServer => 'The AI service returned an error';

  @override
  String get aiErrorTimeout => 'Request timed out';

  @override
  String get aiErrorNetwork => 'Network unavailable';

  @override
  String get aiErrorEmpty => 'The model returned nothing';

  @override
  String get aiErrorBadResponse => 'Could not parse the model output';

  @override
  String get aiErrorContextTooLong =>
      'Over the model\'s context window. Clear the chat and retry; if it fails on the very first message, the tool list alone may not fit — turn off \"Let the AI act on the app\" in settings, or switch to a model with a larger window';

  @override
  String get aiErrorToolsUnsupported =>
      'This endpoint does not support tool calls. Try turning off \"Let the AI act on the app\" in settings';

  @override
  String get aiErrorRejected => 'The endpoint rejected this request';

  @override
  String get aiErrorToolLoop =>
      'Ran too many steps without reaching an answer. Try a more specific request';

  @override
  String get aiErrorGatewayTimeout =>
      'The API gateway timed out before the model replied. One retry was already attempted — try again later; if it keeps happening, turn off app actions in settings (a smaller tool list gets faster replies)';

  @override
  String get aiNotConfigured => 'Configure the AI endpoint first';

  @override
  String get aiToolsTitle => 'Tool calling';

  @override
  String get aiToolsSubtitle =>
      'Allow the assistant to query your library, playlists, sources, and downloads';

  @override
  String get aiActionsTitle => 'Let the AI operate the app';

  @override
  String get aiActionsSubtitle => 'Turn off to keep lookup tools only';

  @override
  String get aiDestructiveTitle => 'Allow irreversible actions';

  @override
  String get aiDestructiveSubtitle =>
      'Deleting playlists, download files, cache, editing local file tags, and managing scheduled tasks. Off by default; turn it on only if you need it';

  @override
  String aiToolRunning(String tool) {
    return 'Calling $tool…';
  }

  @override
  String get aiToolSearchLibrary => 'Search library';

  @override
  String get aiToolListPlaylists => 'List playlists';

  @override
  String get aiToolGetPlaylist => 'Read playlist';

  @override
  String get aiToolSourceStatus => 'Check sources';

  @override
  String get aiToolCreatePlaylist => 'Create playlist';

  @override
  String get aiAssistantTitle => 'AI assistant';

  @override
  String get aiAssistantSubtitle =>
      'Play, queue, and change settings in one sentence';

  @override
  String get aiAssistantPlaceholder => 'What do you want to hear or do?';

  @override
  String get aiAssistantEmptyTitle => 'Just say what to do';

  @override
  String get aiAssistantEmptyHint => '';

  @override
  String get aiAssistantExample1 => 'Play 晴天 by Jay Chou';

  @override
  String get aiAssistantExample2 => 'Favorite this song and download it';

  @override
  String get aiAssistantExample3 =>
      'Make a late-night coding playlist with 20 quiet tracks';

  @override
  String get aiAssistantExample4 => 'What did I listen to most this year?';

  @override
  String get aiAssistantExample5 => 'More bass, clearer vocals';

  @override
  String get aiAssistantExample6 => 'Change this track\'s artist to Jay Chou';

  @override
  String get aiAssistantThinking => 'Thinking…';

  @override
  String aiAssistantWorking(String tool) {
    return 'Running $tool…';
  }

  @override
  String get aiAssistantNewChat => 'New chat';

  @override
  String get aiAssistantReadOnly =>
      'Actions are off — the assistant can only advise';

  @override
  String aiAssistantToolCount(int count) {
    return '$count calls';
  }

  @override
  String get aiCategoryLibrary => 'Library';

  @override
  String get aiCategoryPlayback => 'Playback';

  @override
  String get aiCategoryPlaylist => 'Playlists';

  @override
  String get aiCategoryDownload => 'Downloads';

  @override
  String get aiCategorySource => 'Sources';

  @override
  String get aiCategorySettings => 'Settings';

  @override
  String get carMode => 'Car mode';

  @override
  String get carModeSubtitle => 'Use the wide layout on a head unit';

  @override
  String get carModeAuto => 'Follow HiCar';

  @override
  String get carModeAutoSubtitle => 'Switch when a head unit connects';

  @override
  String get carModeAlways => 'Always on';

  @override
  String get carModeAlwaysSubtitle => 'Preview the wide layout on any screen';

  @override
  String get carModeOff => 'Off';

  @override
  String get carModeStatusConnected => 'HiCar connected';

  @override
  String get carModeStatusDisconnected => 'No head unit connected';

  @override
  String get carModeStatusUnsupported => 'Car Kit is unavailable here';

  @override
  String get settingsSearch => 'Search settings';

  @override
  String get settingsSearchHint => 'Search settings, e.g. quality or dark mode';

  @override
  String get settingsSearchEmpty => 'No matching settings';

  @override
  String get aiSectionTitle => 'AI';

  @override
  String get aiSettingsSubtitle => 'Endpoint, key and model';

  @override
  String get aiSchedulesTitle => 'AI scheduled tasks';

  @override
  String get aiSchedulesSubtitle => 'Let the assistant act on schedule';

  @override
  String get aiSchedulesIntro =>
      'Runs only while the app is open. Reopen within 6 hours of a missed run to catch up.';

  @override
  String get aiSchedulesEmpty => 'No scheduled tasks yet';

  @override
  String get aiSchedulesEmptyHint =>
      'For example: create a morning playlist or recap last week\'s listening each Sunday.';

  @override
  String get aiSchedulesNew => 'New task';

  @override
  String get aiSchedulesEdit => 'Edit task';

  @override
  String get aiScheduleName => 'Name';

  @override
  String get aiScheduleNameHint => 'Morning picks';

  @override
  String get aiSchedulePrompt => 'What to do';

  @override
  String get aiSchedulePromptHint =>
      'Pick 8 songs that suit the morning and create a playlist called Morning';

  @override
  String get aiScheduleTime => 'Time';

  @override
  String get aiScheduleRepeat => 'Repeat';

  @override
  String get aiScheduleDaily => 'Every day';

  @override
  String get aiScheduleWeekdays => 'Weekdays';

  @override
  String get aiScheduleWeekly => 'Weekly';

  @override
  String get aiScheduleDelete => 'Delete task';

  @override
  String aiScheduleDeleteConfirm(String name) {
    return 'Delete “$name”? It will stop running.';
  }

  @override
  String get aiScheduleDeleted => 'Deleted';

  @override
  String get aiScheduleSaved => 'Task saved';

  @override
  String get aiScheduleNameRequired => 'Give the task a name';

  @override
  String get aiSchedulePromptRequired => 'Describe what to do';

  @override
  String get aiScheduleRunNow => 'Run now';

  @override
  String get aiScheduleRunning => 'Running…';

  @override
  String get aiScheduleNeverRun => 'Not run yet';

  @override
  String aiScheduleLastRun(String time) {
    return 'Last run $time';
  }

  @override
  String aiScheduleNextRun(String time) {
    return 'Next $time';
  }

  @override
  String get aiSchedulePaused => 'Paused';

  @override
  String aiScheduleRunFailed(String reason) {
    return 'Failed: $reason';
  }

  @override
  String aiScheduleRunDone(String name) {
    return '“$name” finished';
  }

  @override
  String aiScheduleRunFailedToast(String name) {
    return '“$name” failed';
  }

  @override
  String aiSchedulePill(String name) {
    return 'Scheduled · $name';
  }

  @override
  String get aiDayToday => 'Today';

  @override
  String get aiDayTomorrow => 'Tomorrow';

  @override
  String get aiWeekdayMon => 'Mon';

  @override
  String get aiWeekdayTue => 'Tue';

  @override
  String get aiWeekdayWed => 'Wed';

  @override
  String get aiWeekdayThu => 'Thu';

  @override
  String get aiWeekdayFri => 'Fri';

  @override
  String get aiWeekdaySat => 'Sat';

  @override
  String get aiWeekdaySun => 'Sun';

  @override
  String get aiCategoryRecommendation => 'For you';

  @override
  String get recommendTunedByAi => 'The assistant tuned this list';

  @override
  String get recommendTuningReset => 'Reset';

  @override
  String get recommendTuningCleared => 'Recommendations reset';

  @override
  String get playbackSpeed => 'Playback speed';

  @override
  String get untilTrackEnd => 'After this track';

  @override
  String get untilTrackEndNote => 'Pauses after this track';

  @override
  String get fadeOutBeforeStop => 'Fade out before stopping';

  @override
  String get fadeOutBeforeStopHint => 'Gently fades over the last 10 seconds';

  @override
  String get queueEditTitle => 'Edit queue';

  @override
  String get editDone => 'Done';

  @override
  String get playNext => 'Play next';

  @override
  String get removeFromQueue => 'Remove from queue';

  @override
  String get scanRules => 'Scan rules';

  @override
  String get scanRulesSubtitle => 'Filter by duration, size and duplicates';

  @override
  String get scanRulesHint => 'Applies to future scans; nothing is deleted';

  @override
  String get scanRuleNoLimit => 'No limit';

  @override
  String get scanRuleMinDuration => 'Minimum duration';

  @override
  String get scanRuleMinSize => 'Minimum size';

  @override
  String get scanRuleSkipDuplicates => 'Skip duplicates';

  @override
  String get scanRuleSkipDuplicatesHint =>
      'For matching title, artist, and length, keep the largest file';

  @override
  String get scanRuleExcludedFolders => 'Excluded folders';

  @override
  String get scanRuleAddFolder => 'Add excluded folder';

  @override
  String get scanRuleFolderHint => 'Full path';

  @override
  String get scanRuleNoExcludedFolders => 'No folder excluded yet';

  @override
  String get scanRuleRescanHint => 'Takes effect on the next scan';

  @override
  String get savingNow => 'Saving…';

  @override
  String secondsShort(int n) {
    return '$n s';
  }

  @override
  String get resetSettings => 'Reset settings';

  @override
  String get resetSettingsSubtitle =>
      'Keeps accounts, NAS, playlists, history, and library';

  @override
  String get resetSettingsConfirm =>
      'All preferences return to their defaults. Accounts, NAS, playlists, history and the local library index are kept.';

  @override
  String get resetSettingsAction => 'Reset';

  @override
  String resetSettingsDone(int count) {
    return 'Reset $count settings';
  }

  @override
  String resetSettingsFailed(String error) {
    return 'Reset failed: $error';
  }

  @override
  String get autoEqImport => 'Import AutoEQ';

  @override
  String autoEqImported(String name) {
    return 'Imported $name';
  }

  @override
  String get autoEqImportFailed => 'No AutoEQ curve found in this file';

  @override
  String get replayGain => 'Loudness normalisation';

  @override
  String get replayGainSubtitle =>
      'Level volume across albums with ReplayGain tags';

  @override
  String get lockScreenLyric => 'Lock screen lyrics';

  @override
  String get lockScreenLyricSubtitle =>
      'Shows the current line on the lock screen';

  @override
  String get desktopLyricWindow => 'Desktop lyric window';

  @override
  String get desktopLyricWindowSubtitle =>
      'Shows the current and next lyric line on the desktop';

  @override
  String get desktopLyricLock => 'Lock lyric window';

  @override
  String get desktopLyricLockSubtitle =>
      'Locked window lets mouse clicks pass through';

  @override
  String get lyricShare => 'Share lyric card';

  @override
  String get lyricShareNoLine => 'No lyrics for this track yet';

  @override
  String get lyricShareSave => 'Save image';

  @override
  String get lyricShareSaved => 'Lyric card saved';

  @override
  String lyricShareFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get smartPlaylists => 'Smart playlists';

  @override
  String get smartPlaylistsSubtitle => 'Built from rules, nothing to maintain';

  @override
  String get smartRecentlyAdded => 'Recently added';

  @override
  String get smartRecentlyAddedHint => 'Newest tracks in your library';

  @override
  String get smartMostPlayed => 'Most played';

  @override
  String get smartMostPlayedHint => 'Sorted by play count';

  @override
  String get smartNeverPlayed => 'Never played';

  @override
  String get smartNeverPlayedHint => 'In your library but never played';

  @override
  String get smartFavoritesHint => 'Your liked songs';

  @override
  String get smartEmpty => 'No songs match this rule yet';

  @override
  String smartSongCount(int n) {
    return '$n songs';
  }

  @override
  String get precacheRecent => 'Pre-cache frequent tracks';

  @override
  String get precacheRecentSubtitle => 'Cache your most played tracks on Wi-Fi';

  @override
  String get precacheCount => 'How many to pre-cache';

  @override
  String precacheCountValue(int n) {
    return '$n tracks';
  }

  @override
  String get pitch => 'Pitch';

  @override
  String get pitchSemitonesUnit => 'semitone(s)';

  @override
  String get pitchReset => 'Original';

  @override
  String get pitchHint =>
      'Shifts pitch without changing speed. Negative values help you sing along lower.';

  @override
  String get skipSilence => 'Skip silence';

  @override
  String get skipSilenceSubtitle =>
      'Skip silent lead-in before the music starts';

  @override
  String get playbackFade => 'Play/pause fade';

  @override
  String get playbackFadeSubtitle =>
      'Soft ramps on play and pause so headphones don\'t pop';

  @override
  String get exportM3u => 'Export as M3U';

  @override
  String get exportM3uEmpty => 'This playlist has no songs yet';

  @override
  String get exportM3uSaved => 'Exported the M3U file';

  @override
  String exportM3uFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get importM3u => 'Import M3U playlist';

  @override
  String get importM3uEmpty => 'No usable entries in that file';

  @override
  String importM3uResult(int imported, int skipped) {
    return 'Imported $imported, skipped $skipped';
  }

  @override
  String get add => 'Add';

  @override
  String get folders => 'Folders';

  @override
  String get unknownAlbum => 'Unknown album';

  @override
  String get unknownArtist => 'Unknown artist';

  @override
  String get addServer => 'Add server';

  @override
  String get deleteServer => 'Delete server';

  @override
  String get browseDirectory => 'Browse';

  @override
  String get useThisFolder => 'Use this folder';

  @override
  String get plexPinLogin => 'Sign in with Plex';

  @override
  String plexPinWaiting(String code) {
    return 'Login code $code. Open plex.tv/link in a browser and enter it; sign-in finishes automatically.';
  }

  @override
  String get streamQuality => 'Streaming quality';

  @override
  String get qualityOriginal => 'Original';

  @override
  String get downloadCollection => 'Download all';

  @override
  String get nasCacheOfflineHint =>
      'Server is unreachable; showing the last synced list';

  @override
  String songCountValue(int n) {
    return '$n songs';
  }

  @override
  String downloadQueued(int n) {
    return 'Queued $n downloads';
  }

  @override
  String get savedServers => 'Saved servers';

  @override
  String deleteServerConfirm(String name) {
    return 'This removes \"$name\" and its saved credentials. Continue?';
  }

  @override
  String get noServersYet =>
      'No server saved yet — fill in the address below and connect';

  @override
  String get lyricDisplay => 'Lyrics display';

  @override
  String get lyricDisplaySubtitle => 'Blur, font, text size and timing offset';

  @override
  String get lyricOffset => 'Timing offset';

  @override
  String get lyricOffsetHint =>
      'Increase if lyrics are early; decrease if late';

  @override
  String get lyricFontScale => 'Text size';

  @override
  String get lyricAlign => 'Active line position';

  @override
  String get lyricTextAlign => 'Text alignment';

  @override
  String get lyricTextAlignLeft => 'Left';

  @override
  String get lyricTextAlignCenter => 'Center';

  @override
  String get lyricTextAlignRight => 'Right';

  @override
  String get lyricTranslation => 'Translation row';

  @override
  String get lyricOffsetReset => 'Reset offset';

  @override
  String get accentFollowsCover => 'Match colours to artwork';

  @override
  String get accentFollowsCoverSubtitle =>
      'Recolour the app from the current cover';

  @override
  String get heartMode => 'Radio';

  @override
  String heartModeAdded(Object n) {
    return 'Added $n similar songs';
  }

  @override
  String get heartModeEmpty => 'No similar songs found';

  @override
  String get lyricEntrance => 'Entrance';

  @override
  String get lyricEntranceSlide => 'Slide up';

  @override
  String get lyricEntranceFade => 'Fade';

  @override
  String get lyricEntranceZoom => 'Zoom';

  @override
  String get lyricEntranceBlur => 'Blur';

  @override
  String get lyricDistortion => 'Blur & typeface';

  @override
  String get lyricBlur => 'Edge blur';

  @override
  String get lyricBlurHint =>
      'Current line stays sharp; blur increases with distance. 0 disables it';

  @override
  String get lyricFont => 'Typeface';

  @override
  String get lyricFontDefaultName => 'Follow theme';

  @override
  String get lyricFontFormats => 'ttf / otf, up to 64 MB';

  @override
  String get lyricFontPick => 'Choose file';

  @override
  String get lyricFontReset => 'Reset';

  @override
  String get lyricFontApplied => 'Typeface applied';

  @override
  String get lyricFontUnsupported =>
      'Unsupported format — pick a ttf or otf font';

  @override
  String get lyricFontTooLarge => 'That font is too large (64 MB max)';

  @override
  String get lyricFontEmpty => 'That file is empty';

  @override
  String get lyricFontInvalid => 'That file is not a usable font';

  @override
  String get lyricFontReadFailed => 'Could not read the font file';

  @override
  String get lyricFontLoadFailed =>
      'The font failed to load and may be damaged';

  @override
  String get lyricTiming => 'Timing & position';

  @override
  String get lyricExtras => 'Extras';

  @override
  String get songInfo => 'About this song';

  @override
  String get songInfoTags => 'Track tags';

  @override
  String get songInfoTitle => 'Title';

  @override
  String get songInfoArtist => 'Artist';

  @override
  String get songInfoAlbum => 'Album';

  @override
  String get songInfoDuration => 'Duration';

  @override
  String get songInfoFormat => 'Format';

  @override
  String get songInfoBitrate => 'Bitrate';

  @override
  String get songInfoQuality => 'Quality';

  @override
  String get songInfoComments => 'Comments';

  @override
  String get songInfoSimilar => 'Similar';

  @override
  String get songInfoMemory => 'Your history';

  @override
  String get songInfoMemoryEmpty => 'Nothing played yet';

  @override
  String get songInfoEmpty => 'Nothing here yet';

  @override
  String songInfoCommentsTotal(Object n) {
    return '$n comments';
  }

  @override
  String get termsTitle => 'Terms of Use and Disclaimer';

  @override
  String get termsEntrySubtitle => '';

  @override
  String get termsUpdated => 'Last updated: November 2026';

  @override
  String get termsPreamble =>
      'These Terms of Use and Disclaimer (the “Terms”) apply to the Koyze desktop and mobile clients (the “App”). Please read them in full before use. By downloading, installing, launching or otherwise using the App, you confirm that you have read, understood and accepted the Terms in their entirety. If you do not agree with any part of them, please stop using the App and uninstall it.';

  @override
  String get termsSection1Title => '1. Nature of the App';

  @override
  String get termsSection1Body =>
      'The App is a music player built around local playback. Its functions are limited to reading, organising and playing audio resources that you provide yourself, and to supporting that playback through its interface, lyrics and controls. The App is not a music service: it does not operate a catalogue, does not offer search, recommendations or streaming for the purpose of supplying content, and does not obtain licences on any user’s behalf.\n\nAll playback capability in the App presupposes audio resources that you have lawfully obtained. Using the App neither creates nor replaces any licensing relationship between you and any content provider.';

  @override
  String get termsSection2Title =>
      '2. Sources of Content and Ownership of Rights';

  @override
  String get termsSection2Body =>
      'The App bundles no audio content and does not break or circumvent any platform’s payment mechanism or technical protection measure. The tracks you play come from local files you add, media services you run or subscribe to (for example a NAS or a Subsonic-compatible server), and third-party source scripts you configure.\n\nCopyright and related rights in audio, lyrics, artwork, artist information and other material supplied with a track belong to their respective holders, and the App claims no rights in that material. You are responsible for confirming that your access to and use of it complies with the law of your jurisdiction, the terms of the platforms involved and the scope of the rights holders’ authorisations.';

  @override
  String get termsSection3Title => '3. Third-Party Source Scripts';

  @override
  String get termsSection3Body =>
      'The App exposes an interface for loading source scripts, through which you may connect third-party services of your own choosing. Such scripts are written and maintained by third-party authors; their code, their data sources and their behaviour are not controlled by the App and do not form part of it.\n\nScripts run inside the App’s process and therefore have technical access to data held by the App. You should satisfy yourself as to the origin and authorship of a script before loading it. Consequences arising from loading, using or relying on a third-party script fall to you and to the script’s author.';

  @override
  String get termsSection4Title => '4. Acceptable Use';

  @override
  String get termsSection4Body =>
      'You must not use the App to: infringe copyright, related rights or other lawful interests of others; circumvent technical protection measures or payment mechanisms; produce, copy or disseminate unlawful or infringing material; interfere with or disrupt the App or the services it connects to; or pursue any purpose that violates the law of your jurisdiction.\n\nYou are responsible for your actions within the App and for their consequences.';

  @override
  String get termsSection5Title => '5. Data and Privacy';

  @override
  String get termsSection5Body =>
      'Playback history, playlists, settings and caches are stored on your device by default and are deleted when the App is uninstalled. The App does not collect personal information about what you play, and does not upload it to servers controlled by the developer.\n\nWhere you choose to enable cloud sync or sign in to a related service, the data necessary for that sync is uploaded to the corresponding service, and is used only to the extent the sync feature requires. The App’s backup and export functions let you keep your own copy of that data.';

  @override
  String get termsSection6Title => '6. Disclaimer';

  @override
  String get termsSection6Body =>
      'The App is provided “as is”. The developer makes no express or implied warranty as to its fitness, continuity, accuracy or reliability, including any warranty of fitness for a particular purpose, of uninterrupted operation or of freedom from error.\n\nTo the extent permitted by law, the developer is not liable for: indirect, incidental, special or punitive loss arising from use of or inability to use the App; interruptions, errors or data loss caused by third-party sources, third-party services or network conditions; any liability arising from your breach of the law or of third-party terms; or data damage caused by device failure, system changes or mistaken operation.\n\nThe App is open-source software. The developer is under no obligation to provide technical support, ongoing updates or defect fixes, but will maintain it as circumstances allow.';

  @override
  String get termsSection7Title => '7. Changes and Termination';

  @override
  String get termsSection7Body =>
      'The developer may revise these Terms to reflect changes in functionality or requirements of law. Revised text will be published on this page and takes effect on the date of publication. Continued use of the App after a revision constitutes acceptance of it.\n\nYou may end the application of these Terms at any time by ceasing to use the App and uninstalling it.';

  @override
  String get termsSection8Title => '8. Miscellaneous';

  @override
  String get termsSection8Body =>
      'These Terms constitute the entire agreement between you and the developer concerning the App, and supersede any prior oral or written statement on the same subject. If any provision is held invalid or unenforceable, the remaining provisions remain in effect.\n\nThese Terms are written in Simplified Chinese. Translations are provided for reference only; where a translation differs from the Chinese text, the Chinese text prevails.';

  @override
  String get termsFooter =>
      'Questions about these Terms may be raised through the project repository’s issue tracker.';

  @override
  String get checkUpdates => 'Check for updates';

  @override
  String checkUpdatesSubtitle(Object v) {
    return 'Current version $v';
  }

  @override
  String updateAvailable(Object v) {
    return 'Version $v is available';
  }

  @override
  String get updateLatest => 'You are on the latest version';

  @override
  String get updateCheckFailed => 'Could not check for updates';

  @override
  String get updateDownloadInstall => 'Download and install';

  @override
  String updateDownloading(Object p) {
    return 'Downloading $p%';
  }

  @override
  String get updateNotes => 'What changed';

  @override
  String get updateInstallHint =>
      'The system installer opens when the download finishes.';

  @override
  String get updateNoAsset => 'This release has no APK attached';

  @override
  String get flowingBackdrop => 'Drifting background';

  @override
  String get flowingBackdropSubtitle => 'Slowly pan the blurred artwork';

  @override
  String get fileManagerTitle => 'File manager';

  @override
  String get fileManagerEntry => 'File manager';

  @override
  String get fileManagerEntrySubtitle => 'Move music out of the app';

  @override
  String get fileManagerPickFolder => 'Switch folder';

  @override
  String get fileManagerPickTarget => 'Move to which folder';

  @override
  String get fileManagerPickFailed => 'Could not pick a folder';

  @override
  String get fileManagerListFailed => 'Could not read the folder';

  @override
  String get fileManagerEmpty => 'Nothing to show in this folder';

  @override
  String get fileManagerUnsupported =>
      'File management is not available on this platform. Browsers have no writable file system; use the desktop or mobile app.';

  @override
  String fileManagerSelectedCount(Object count) {
    return '$count selected';
  }

  @override
  String get fileManagerSelectAll => 'Select all';

  @override
  String get fileManagerSelectNone => 'Deselect all';

  @override
  String get fileManagerCopy => 'Copy to';

  @override
  String get fileManagerMove => 'Move to';

  @override
  String get fileManagerCopied => 'Copied';

  @override
  String get fileManagerMoved => 'Moved';

  @override
  String get fileManagerDeleted => 'Deleted';

  @override
  String get fileManagerRenamed => 'Renamed';

  @override
  String get fileManagerRenameFailed => 'Rename failed';

  @override
  String get fileManagerRename => 'Rename';

  @override
  String get fileManagerFileName => 'File name';

  @override
  String get fileManagerDeleteTitle => 'Delete files';

  @override
  String fileManagerDeleteConfirm(Object count) {
    return 'Delete the $count selected files? This cannot be undone.';
  }

  @override
  String fileManagerPartialResult(Object failed, Object ok) {
    return '$ok succeeded, $failed failed';
  }

  @override
  String get fileManagerMoveHint =>
      'Files moved outside scanned folders leave the library on the next scan.';

  @override
  String get fileManagerConflict =>
      'A file with the same name already exists in the target folder';

  @override
  String get fileManagerAccessDenied => 'No permission to access this location';

  @override
  String get crossfeed => 'Crossfeed';

  @override
  String get crossfeedSubtitle =>
      'Eases the in-head effect on early hard-panned stereo';

  @override
  String get crossfeedStrength => 'Crossfeed strength';

  @override
  String get loudnessLeveling => 'Loudness leveling';

  @override
  String get loudnessLevelingSubtitle =>
      'Evens out volume between recordings, at the cost of some dynamics';

  @override
  String get limiterProtection => 'Clipping protection';

  @override
  String get limiterProtectionSubtitle =>
      'Catches peaks when gain runs hot, avoiding hard clipping';

  @override
  String get audioEnhancementUnavailable =>
      'Not supported by the current engine';

  @override
  String get playerSpectrum => 'Live spectrum';

  @override
  String get playerSpectrumSubtitle =>
      'A moving spectrum strip between lyrics and progress';

  @override
  String get playerSpectrumStyle => 'Spectrum style';

  @override
  String get playerSpectrumStyleBars => 'Bars';

  @override
  String get playerSpectrumStyleLeds => 'Levels';

  @override
  String get playerSpectrumStyleDots => 'Glow dots';

  @override
  String get playerSpectrumStyleRidges => 'Ridges';

  @override
  String get playerSpectrumStyleSteps => 'Steps';

  @override
  String get preamp => 'Preamp';

  @override
  String get preampHint =>
      'Headroom shipped with the AutoEQ profile, prevents clipping';

  @override
  String autoEqParametric(int count) {
    return 'Applied as published: $count filters';
  }

  @override
  String get autoEqParametricHint =>
      'Every filter keeps its own frequency and Q — no downsampling to fixed bands';

  @override
  String get audioEnhancementSection => 'Audio enhancement';

  @override
  String get audioEnhancementSectionHint =>
      'Changes apply immediately through the equalizer\'s audio filter chain.';

  @override
  String get albumTracksFromMusicBrainz => 'Tracks from MusicBrainz';

  @override
  String get albumTracksMatchHint =>
      'The platform has no track list for this album. Tap a track to match a playable version.';

  @override
  String get albumTracksEmpty => 'No tracks available for this album yet';

  @override
  String get matchingTrack => 'Matching a source…';

  @override
  String get platformApis => 'Platform APIs';

  @override
  String get platformApisSubtitle =>
      'Built-in requests, plus platforms you import';

  @override
  String get platformApiExportJson => 'Export JSON file';

  @override
  String get platformApiCopyCall => 'Copy endpoint';

  @override
  String get platformApiCopied => 'Copied to clipboard';

  @override
  String get platformApiParams => 'Parameters';

  @override
  String get platformApiHeaders => 'Headers';

  @override
  String get platformApiResponse => 'Response mapping';

  @override
  String get platformApiNotes => 'Notes';

  @override
  String get platformApiNoParams => 'No parameters';

  @override
  String get platformApiEncoding => 'Body';

  @override
  String get platformApiSample => 'Example';

  @override
  String get platformApiListPath => 'List path';

  @override
  String get platformApiField => 'Field';

  @override
  String platformApiTimeout(int seconds) {
    return 'Timeout ${seconds}s';
  }

  @override
  String platformApiCallsCount(int count) {
    return '$count endpoints';
  }

  @override
  String get platformApiImport => 'Import or replace';

  @override
  String get platformApiImportFile => 'Import from file';

  @override
  String get platformApiImportLink => 'Import from link';

  @override
  String get platformApiImportFileHint =>
      'Pick a JSON exported from this page; a built-in platform id replaces that platform\'s requests';

  @override
  String get platformApiImportLinkHint =>
      'Paste an HTTPS link that returns the platform JSON; a built-in platform id replaces that platform\'s requests';

  @override
  String get platformApiImportLinkInvalid =>
      'The link must be an HTTPS address';

  @override
  String platformApiImportOk(String name) {
    return 'Imported $name — now in search sources';
  }

  @override
  String platformApiImportUpdated(String name) {
    return 'Updated $name';
  }

  @override
  String get platformApiConfirmTitle => 'Confirm platform import';

  @override
  String platformApiConfirmBody(int count) {
    return 'About to import $count platforms. Make sure your source scripts support them. Unchecked platforms will be skipped.';
  }

  @override
  String get platformApiConfirmAll => 'Select all';

  @override
  String get platformApiConfirmNone => 'Select none';

  @override
  String platformApiConfirmSelected(int count) {
    return '$count selected';
  }

  @override
  String platformApiConfirmAction(int count) {
    return 'Import $count';
  }

  @override
  String get platformApiConfirmReplaces => 'Replaces existing';

  @override
  String get platformApiConfirmEmpty => 'Select at least one platform.';

  @override
  String get platformApiConfirmOrderHint =>
      'Drag the handle to reorder. Search sources and charts follow this order.';

  @override
  String platformApiImportReplaced(Object name) {
    return 'Replaced $name\'s requests';
  }

  @override
  String get platformApiReplace => 'Swap API';

  @override
  String get platformApiReplaceAction => 'Replace';

  @override
  String platformApiReplaceTitle(String name) {
    return 'Replace $name\'s API';
  }

  @override
  String get platformApiReplaceFromFile => 'Replace from file';

  @override
  String get platformApiReplaceFromLink => 'Replace from link';

  @override
  String platformApiReplaceHint(String name) {
    return 'The config\'s platform must be $name; importing replaces its requests';
  }

  @override
  String platformApiImportFailed(String reason) {
    return 'Import failed: $reason';
  }

  @override
  String get platformApiImported => 'Imported';

  @override
  String platformApiImportedFrom(String origin) {
    return 'From $origin';
  }

  @override
  String get platformApiDelete => 'Remove imported platform';

  @override
  String platformApiDeleteConfirm(String name) {
    return 'Removing $name takes it out of search sources and deletes its local configuration.';
  }

  @override
  String platformApiDeleteDone(String name) {
    return 'Removed $name';
  }

  @override
  String platformApiDeleteFailed(String reason) {
    return 'Remove failed: $reason';
  }

  @override
  String get platformApiEdit => 'Edit endpoints';

  @override
  String platformApiEditHint(String name) {
    return 'Rename $name, and edit each endpoint\'s name, method, URL, query, body, headers and timeout. Responses are still parsed by the built-in parser.';
  }

  @override
  String get platformApiEditName => 'Platform name';

  @override
  String get platformApiEditShortName => 'Short name';

  @override
  String get platformApiEditShortNameHint =>
      'Shown in the search source chip, up to 16 characters';

  @override
  String get platformApiEditCallName => 'Endpoint name';

  @override
  String get platformApiEditMethod => 'Method';

  @override
  String get platformApiEditUrl => 'URL';

  @override
  String get platformApiEditQuery => 'Query (JSON)';

  @override
  String get platformApiEditBody => 'Body (JSON)';

  @override
  String get platformApiEditHeaders => 'Headers (JSON)';

  @override
  String get platformApiEditTimeout => 'Timeout (seconds)';

  @override
  String platformApiEditSaveDone(String name) {
    return 'Saved endpoints for $name';
  }

  @override
  String platformApiEditSaveFailed(String reason) {
    return 'Save failed: $reason';
  }

  @override
  String get platformApiEditReset => 'Restore default endpoints';

  @override
  String platformApiEditResetConfirm(String name) {
    return 'Discard every change to $name and restore the built-in endpoints.';
  }

  @override
  String get platformApiEditResetDone => 'Default endpoints restored';

  @override
  String get platformApiEditModified => 'Modified';

  @override
  String get platformApiEditReplaced => 'Replaced';

  @override
  String platformApiEditInvalidJson(String field) {
    return '$field must be a JSON object';
  }

  @override
  String get platformApiEditOpenCall => 'Edit this endpoint';
}
