import 'platform_api_config.dart';

/// 四个内置平台的接口目录。
///
/// 这里的每一条都对应 `kg_source.dart` / `tx_source.dart` / `kw_source.dart` /
/// `wy_source.dart` 里真实发出的一条请求：地址、参数、请求头、超时、响应
/// 字段路径都照现状记录。改接口时只改这里，四个源不再各存一份地址。
///
/// 为什么参数值有的是字符串、有的是数字：字符串按模板渲染，数字/布尔原样
/// 进入请求体。像网易的 `cp: false` 必须是布尔，否则接口会当成字符串。

// ---------------------------------------------------------------------------
// 地址常量
// ---------------------------------------------------------------------------

const kugouSearchUrl = 'https://songsearch.kugou.com/song_search_v2';
const kugouLyricSearchUrl = 'https://lyrics.kugou.com/search';
const kugouLyricDownloadUrl = 'https://lyrics.kugou.com/download';
const kugouMobileApiBase = 'https://mobiles.kugou.com/api/v3';

const kugouWebUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
const kugouMobileUserAgent =
    'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

const qqSuggestionEndpoint =
    'https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg';
const qqSearchEndpoint = 'https://c.y.qq.com/soso/fcgi-bin/search_for_qq_cp';
const qqAlbumEndpoint =
    'https://c.y.qq.com/v8/fcg-bin/fcg_v8_album_info_cp.fcg';
const qqLyricLegacyEndpoint =
    'https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg';
const qqMusicuEndpoint = 'https://u.y.qq.com/cgi-bin/musicu.fcg';

const kuwoSearchBaseUrl = 'https://search.kuwo.cn';
const kuwoSearchEndpoint = '$kuwoSearchBaseUrl/r.s';
const kuwoArtworkEndpoint = 'https://artistpicserver.kuwo.cn/pic.web';
const kuwoLyricEndpoint = 'https://newlyric.kuwo.cn/newlyric.lrc';
const kuwoPlaylistEndpoint = 'https://nplserver.kuwo.cn/pl.svc';
const kuwoRankEndpoint = 'https://wbd.kuwo.cn/api/bd/bang/bang_info';
const kuwoMobileUserAgent =
    'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36';

const neteaseSearchEndpoint = 'https://interface.music.163.com/eapi/batch';
const neteaseLyricEndpoint =
    'https://interface.music.163.com/eapi/song/lyric/v1';
const neteaseWeapiHost = 'https://music.163.com';

// ---------------------------------------------------------------------------
// 酷狗
// ---------------------------------------------------------------------------

const _kgLyricHeaders = {
  'KG-RC': '1',
  'KG-THash': 'expand_search_manager.cpp:852736169:451',
  'User-Agent': 'KuGou2012-9020-ExpandSearchManager',
};

const kugouApi = PlatformApi(
  platformId: 'kg',
  name: '酷狗音乐',
  shortName: '酷狗',
  baseUrl: kugouMobileApiBase,
  userAgent: kugouWebUserAgent,
  referer: 'https://www.kugou.com/',
  notes: [
    '搜索走 songsearch.kugou.com，专辑/榜单/歌单走 mobiles.kugou.com 的 v3 接口，全部免登录。',
    '歌词走 lyrics.kugou.com，需要 KG-RC 与 KG-THash 请求头。',
    '移动端证书不覆盖 mobilecdn.kugou.com，所以统一用 mobiles.kugou.com。',
  ],
  calls: [
    PlatformApiCall(
      id: 'search',
      label: '搜索',
      method: PlatformApiMethod.get,
      url: kugouSearchUrl,
      description: '按关键词搜索歌曲，支持翻页。',
      query: {
        'keyword': '{keyword}',
        'page': '{page}',
        'pagesize': '{limit}',
        'userid': '0',
        'clientver': '',
        'platform': 'WebFilter',
        'filter': '2',
        'iscorrection': '1',
        'privilege_filter': '0',
        'area_code': '1',
      },
      timeoutSeconds: 10,
      response: PlatformApiResponseMap(
        listPath: 'data.lists',
        fields: {
          'id': 'FileHash',
          'hash': 'FileHash',
          'name': 'SongName',
          'singer': 'Singers[].name',
          'album': 'AlbumName',
          'duration': 'Duration',
          'artwork': 'Image',
          'songmid': 'Audioid',
        },
        notes: [
          'error_code 非 0 视为失败。',
          '每项可能带 Grp 子列表，需要展开后按 hash 去重。',
          '缺 SongName 时用 filename 的「歌手 - 歌名」拆分。',
          'FileHash / HQFileHash / SQFileHash 分别是 128k / 320k / 无损的 hash。',
        ],
      ),
    ),
    PlatformApiCall(
      id: 'album',
      label: '专辑曲目',
      method: PlatformApiMethod.get,
      url: '$kugouMobileApiBase/album/song',
      description: '一次返回整张专辑的曲目，顺序即专辑顺序。',
      query: {
        'albumid': '{albumId}',
        'page': '1',
        'pagesize': '{limit}',
        'version': '9108',
      },
      headers: {'User-Agent': kugouMobileUserAgent},
      timeoutSeconds: 12,
      response: PlatformApiResponseMap(
        listPath: 'data.info',
        fields: {
          'id': 'hash',
          'hash': 'hash',
          'name': 'filename',
          'singer': 'filename',
          'album': '',
          'duration': 'duration',
          'songmid': 'album_audio_id',
        },
        notes: [
          '不返回 SongName / Singers，歌名与歌手只能从 filename 拆。',
          '320hash / sqhash 是高音质 hash，要一并带进 meta。',
        ],
      ),
    ),
    PlatformApiCall(
      id: 'lyricSearch',
      label: '歌词搜索',
      method: PlatformApiMethod.get,
      url: kugouLyricSearchUrl,
      description: '按歌名、歌手、hash 与时长找歌词候选。',
      query: {
        'ver': '1',
        'man': 'yes',
        'client': 'pc',
        'keyword': '{keyword}',
        'hash': '{hash}',
        'timelength': '{durationMs}',
      },
      headers: _kgLyricHeaders,
      timeoutSeconds: 10,
      response: PlatformApiResponseMap(
        listPath: 'candidates',
        fields: {'id': 'id', 'hash': 'accesskey'},
        notes: ['取第一条候选的 id 与 accesskey 去下载。'],
      ),
    ),
    PlatformApiCall(
      id: 'lyricDownload',
      label: '歌词下载',
      method: PlatformApiMethod.get,
      url: kugouLyricDownloadUrl,
      description: '用候选 id 与 accesskey 取回歌词文本。',
      query: {
        'ver': '1',
        'client': 'pc',
        'id': '{lyricId}',
        'accesskey': '{accessKey}',
        'fmt': 'lrc',
        'charset': 'utf8',
      },
      headers: _kgLyricHeaders,
      timeoutSeconds: 10,
      response: PlatformApiResponseMap(
        listPath: 'content',
        notes: ['content 是 base64 编码的 UTF-8 歌词。'],
      ),
    ),
    PlatformApiCall(
      id: 'rankCategories',
      label: '榜单分类',
      method: PlatformApiMethod.get,
      url: '$kugouMobileApiBase/rank/list',
      description: '取榜单目录；失败时回退到内置的八个榜。',
      query: {'parentid': '0', 'withsong': '0', 'with_res_tag': '0'},
      headers: {'User-Agent': kugouMobileUserAgent},
      timeoutSeconds: 10,
      response: PlatformApiResponseMap(
        listPath: 'data.info',
        fields: {'id': 'rankid', 'name': 'rankname', 'artwork': 'imgurl'},
      ),
    ),
    PlatformApiCall(
      id: 'rankSongs',
      label: '榜单歌曲',
      method: PlatformApiMethod.get,
      url: '$kugouMobileApiBase/rank/song',
      description: '按榜单 id 取歌曲，支持翻页。',
      query: {
        'version': '9108',
        'ranktype': '1',
        'plat': '0',
        'pagesize': '{limit}',
        'area_code': '1',
        'page': '{page}',
        'rankid': '{rankId}',
        'with_res_tag': '0',
        'show_portrait_mv': '1',
      },
      headers: {'User-Agent': kugouMobileUserAgent},
      timeoutSeconds: 12,
      response: PlatformApiResponseMap(
        listPath: 'data.info',
        fields: {
          'id': 'hash',
          'hash': 'hash',
          'name': 'filename',
          'singer': 'authors[].author_name',
          'duration': 'duration',
          'artwork': 'album_sizable_cover',
          'songmid': 'album_audio_id',
        },
        notes: ['errcode 非 0 视为失败。'],
      ),
    ),
    PlatformApiCall(
      id: 'songListSearch',
      label: '歌单搜索',
      method: PlatformApiMethod.get,
      url: '$kugouMobileApiBase/search/special',
      description: '按关键词搜索用户歌单。',
      query: {
        'keyword': '{keyword}',
        'page': '{page}',
        'pagesize': '{limit}',
        'version': '9108',
      },
      headers: {'User-Agent': kugouMobileUserAgent},
      timeoutSeconds: 10,
      response: PlatformApiResponseMap(
        listPath: 'data.info',
        fields: {
          'id': 'specialid',
          'name': 'specialname',
          'singer': 'nickname',
          'album': 'songcount',
          'artwork': 'imgurl',
        },
      ),
    ),
    PlatformApiCall(
      id: 'songListDetail',
      label: '歌单详情',
      method: PlatformApiMethod.get,
      url: '$kugouMobileApiBase/special/song',
      description: '按歌单 id 取歌曲。',
      query: {
        'specialid': '{songListId}',
        'page': '{page}',
        'pagesize': '{limit}',
        'version': '9108',
        'plat': '0',
        'area_code': '1',
      },
      headers: {'User-Agent': kugouMobileUserAgent},
      timeoutSeconds: 12,
      response: PlatformApiResponseMap(
        listPath: 'data.info',
        fields: {
          'id': 'hash',
          'hash': 'hash',
          'name': 'songname || filename',
          'singer': 'authors[].author_name',
          'duration': 'duration',
          'artwork': 'album_sizable_cover',
          'songmid': 'album_audio_id',
        },
        notes: ['部分条目没有 songname，只能退回 filename（形如「歌手 - 歌名」）。'],
      ),
    ),
    PlatformApiCall(
      id: 'playlistInfo',
      label: '歌单元信息',
      method: PlatformApiMethod.get,
      url: '$kugouMobileApiBase/special/info',
      description: '取歌单名与曲目总数。',
      query: {
        'specialid': '{songListId}',
        'version': '9108',
        'plat': '0',
        'area_code': '1',
      },
      headers: {'User-Agent': kugouMobileUserAgent},
      timeoutSeconds: 10,
      response: PlatformApiResponseMap(
        listPath: 'data',
        fields: {'id': 'specialid', 'name': 'specialname'},
        notes: ['songcount 是曲目总数，可用于进度。'],
      ),
    ),
  ],
  playlist: PlatformApiPlaylist(
    links: [
      PlatformApiPlaylistLink(
        hosts: ['kugou.com'],
        idPatterns: [
          r'special/single/(\d+)',
          r'plist/list/(\d+)',
          r'specialid=(\d+)',
          r'/(\d{4,})(?:\.html)?',
        ],
      ),
    ],
    detail: 'songListDetail',
    name: 'data.specialname',
    nameCall: 'playlistInfo',
    paging: PlatformApiPlaylistPaging(
      pageParam: 'page',
      sizeParam: 'pagesize',
      pageSize: 100,
      startPage: 1,
      maxPages: 30,
    ),
  ),
  artwork: PlatformApiArtwork(
    upgrades: [
      PlatformApiArtworkRule(
        pattern: r'(imge\.kugou\.com/[^/]+/)\d+/',
        replace: r'$11000/',
      ),
    ],
    fallbacks: [
      PlatformApiArtworkRule(
        pattern: r'(imge\.kugou\.com/[^/]+/)\d+/',
        replace: r'$1480/',
      ),
      PlatformApiArtworkRule(
        pattern: r'(imge\.kugou\.com/[^/]+/)\d+/',
        replace: r'$1240/',
      ),
    ],
  ),
);

// ---------------------------------------------------------------------------
// QQ 音乐
// ---------------------------------------------------------------------------

const _qqIeUserAgent =
    'Mozilla/5.0 (compatible; MSIE 9.0; Windows NT 6.1; WOW64; '
    'Trident/5.0)';

const _qqSongFields = {
  'id': 'songmid',
  'name': 'songname',
  'singer': 'singer[].name',
  'album': 'albumname',
  'duration': 'interval',
  'artwork': 'albummid',
  'songmid': 'songmid',
};

const qqApi = PlatformApi(
  platformId: 'tx',
  name: 'QQ音乐',
  shortName: 'QQ',
  baseUrl: 'https://c.y.qq.com',
  userAgent: 'QQMusic 14090508(android 12)',
  referer: 'https://y.qq.com/',
  notes: [
    '搜索、联想、专辑、旧版歌词走 c.y.qq.com 的 fcgi 接口。',
    '歌曲详情、QRC 歌词、榜单走 u.y.qq.com 的 musicu.fcg，请求体是嵌套 JSON。',
  ],
  calls: [
    PlatformApiCall(
      id: 'search',
      label: '搜索',
      method: PlatformApiMethod.get,
      url: qqSearchEndpoint,
      description: '按关键词搜索歌曲。',
      query: {
        'w': '{keyword}',
        'format': 'json',
        'p': '{page}',
        'n': '{limit}',
        'cr': '1',
        'aggr': '1',
        'lossless': '1',
        'platform': 'h5',
        'g_tk': '5381',
      },
      timeoutSeconds: 10,
      response: PlatformApiResponseMap(
        listPath: 'data.song.list',
        fields: _qqSongFields,
        notes: [
          '响应可能是 JSONP 文本，解析前先剥回调外壳。',
          'albummid 为「空」时不出封面。',
          'interval 单位是秒。',
        ],
      ),
    ),
    PlatformApiCall(
      id: 'suggestions',
      label: '搜索联想',
      method: PlatformApiMethod.get,
      url: qqSuggestionEndpoint,
      description: '首页搜索框的联想词，按歌曲、歌手、专辑分组。',
      query: {
        'is_xml': '0',
        'key': '{keyword}',
        'format': 'json',
        'platform': 'yqq',
        'needNewCode': '0',
      },
      timeoutSeconds: 5,
      response: PlatformApiResponseMap(
        listPath: 'data.order',
        notes: ['按 data.order 的顺序遍历分组，取各组 itemlist[].name，最多 8 条。'],
      ),
    ),
    PlatformApiCall(
      id: 'album',
      label: '专辑曲目',
      method: PlatformApiMethod.get,
      url: qqAlbumEndpoint,
      description: '按 albummid 取整张专辑的曲目。',
      query: {'albummid': '{albumId}', 'format': 'json', 'platform': 'h5'},
      timeoutSeconds: 10,
      response: PlatformApiResponseMap(
        listPath: 'data.list',
        fields: _qqSongFields,
        notes: ['data.aDate / data.name 是发行时间与专辑名，要补进 meta。'],
      ),
    ),
    PlatformApiCall(
      id: 'songDetail',
      label: '歌曲详情',
      method: PlatformApiMethod.post,
      url: qqMusicuEndpoint,
      description: '用 songmid 换数字 songID，QRC 歌词接口只认数字 ID。',
      headers: {
        'Content-Type': 'application/json',
        'User-Agent': _qqIeUserAgent,
      },
      bodyEncoding: PlatformApiBodyEncoding.json,
      timeoutSeconds: 10,
      body: {
        'comm': {'ct': '19', 'cv': '1859', 'uin': '0'},
        'req': {
          'module': 'music.pf_song_detail_svr',
          'method': 'get_song_detail_yqq',
          'param': {'song_type': 0, 'song_mid': '{songmid}'},
        },
      },
      response: PlatformApiResponseMap(
        listPath: 'req.data.track_info',
        fields: {'id': 'id'},
      ),
    ),
    PlatformApiCall(
      id: 'lyricQrc',
      label: '歌词（QRC）',
      method: PlatformApiMethod.post,
      url: qqMusicuEndpoint,
      description: '按 songID 取加密的逐字歌词，优先于旧版歌词。',
      headers: {'Referer': 'https://y.qq.com', 'User-Agent': _qqIeUserAgent},
      bodyEncoding: PlatformApiBodyEncoding.json,
      timeoutSeconds: 10,
      body: {
        'comm': {'ct': '19', 'cv': '1859', 'uin': '0'},
        'req': {
          'method': 'GetPlayLyricInfo',
          'module': 'music.musichallSong.PlayLyricInfo',
          'param': {
            'format': 'json',
            'crypt': 1,
            'ct': 19,
            'cv': 1873,
            'interval': 0,
            'lrc_t': 0,
            'qrc': 1,
            'qrc_t': 0,
            'roma': 1,
            'roma_t': 0,
            'songID': '{songId}',
            'trans': 1,
            'trans_t': 0,
            'type': -1,
          },
        },
      },
      response: PlatformApiResponseMap(
        listPath: 'req.data.lyric',
        notes: ['lyric 是十六进制密文，需要 decryptQrc；失败时回退 lyricLegacy。'],
      ),
    ),
    PlatformApiCall(
      id: 'lyricLegacy',
      label: '歌词（旧版）',
      method: PlatformApiMethod.get,
      url: qqLyricLegacyEndpoint,
      description: 'QRC 取不到时的回退歌词。',
      query: {'songmid': '{songmid}', 'format': 'json', 'platform': 'h5'},
      headers: {'Referer': 'https://y.qq.com/'},
      timeoutSeconds: 10,
      response: PlatformApiResponseMap(
        listPath: 'lyric',
        notes: ['lyric 是 base64 编码的 LRC。'],
      ),
    ),
    PlatformApiCall(
      id: 'rankSongs',
      label: '榜单歌曲',
      method: PlatformApiMethod.post,
      url: qqMusicuEndpoint,
      description: '按榜单 topid 取歌曲，桌面版接口。',
      headers: {
        'Content-Type': 'application/json',
        'User-Agent': _qqIeUserAgent,
      },
      bodyEncoding: PlatformApiBodyEncoding.json,
      timeoutSeconds: 10,
      body: {
        'toplist': {
          'module': 'musicToplist.ToplistInfoServer',
          'method': 'GetDetail',
          'param': {'topid': '{rankId}', 'num': '{limit}', 'period': ''},
        },
        'comm': {'uin': 0, 'format': 'json', 'ct': 20, 'cv': 1859},
      },
      response: PlatformApiResponseMap(
        listPath: 'toplist.data.songInfoList',
        fields: {
          'id': 'mid',
          'name': 'title',
          'singer': 'singer[].name',
          'album': 'album.name',
          'duration': 'interval',
          'artwork': 'album.mid',
          'songmid': 'mid',
        },
        notes: [
          '响应可能是 JSONP 文本。',
          'songmid 必须用 mid；file.media_mid 是文件 ID，写进 hash 会解析出无效地址。',
        ],
      ),
    ),
    PlatformApiCall(
      id: 'playlistDetail',
      label: '歌单详情',
      method: PlatformApiMethod.get,
      url: 'https://c.y.qq.com/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg',
      description: '按歌单 id 取曲目与歌单名，无需登录（私密歌单除外）。',
      query: {
        'type': '1',
        'json': '1',
        'utf8': '1',
        'onlysong': '0',
        'new_format': '1',
        'disstid': '{playlistId}',
        'loginUin': '0',
        'hostUin': '0',
        'format': 'json',
        'inCharset': 'utf8',
        'outCharset': 'utf-8',
        'notice': '0',
        'platform': 'yqq.json',
        'needNewCode': '0',
        'g_tk': '5381',
      },
      headers: {
        'Referer': 'https://y.qq.com/portal/player.html',
        'Origin': 'https://y.qq.com',
      },
      timeoutSeconds: 15,
      response: PlatformApiResponseMap(
        listPath: 'cdlist[0].songlist',
        fields: {
          'id': 'mid || songmid',
          'name': 'title || name',
          'singer': 'singer[].name',
          'album': 'album.name',
          'duration': 'interval',
          'artwork': 'album.mid',
          'songmid': 'mid || songmid',
        },
        artworkTemplate:
            'https://y.gtimg.cn/music/photo_new/T002R300x300M000{artwork}.jpg',
        notes: [
          'file.size_hires / size_flac / size_320mp3 决定可用音质；字段映射'
              '表达不了「非零则加入列表」，导入后 types 为空。',
        ],
      ),
    ),
  ],
  playlist: PlatformApiPlaylist(
    links: [
      PlatformApiPlaylistLink(
        hosts: ['y.qq.com'],
        idPatterns: [
          r'[?&]id=(\d+)',
          r'playlist/(\d+)',
          r'songList/(\d+)',
          r'taoge/(\d+)',
          r'/(\d{5,})',
        ],
      ),
    ],
    detail: 'playlistDetail',
    name: 'cdlist[0].dissname',
  ),
  artwork: PlatformApiArtwork(
    upgrades: [
      PlatformApiArtworkRule(
        pattern: r'T00([12])R(?:300x300|500x500)',
        replace: r'T00$1R1000x1000',
      ),
    ],
  ),
);

// ---------------------------------------------------------------------------
// 酷我
// ---------------------------------------------------------------------------

const _kwMobileHeaders = {
  'User-Agent': kuwoMobileUserAgent,
  'Referer': 'https://www.kuwo.cn/',
};

const _kwSongFields = {
  'id': 'MUSICRID',
  'name': 'SONGNAME',
  'singer': 'ARTIST',
  'album': 'ALBUM',
  'duration': 'DURATION',
  'artwork': 'web_albumpic_short',
  'songmid': 'MUSICRID',
};

const kuwoApi = PlatformApi(
  platformId: 'kw',
  name: '酷我音乐',
  shortName: '酷我',
  baseUrl: kuwoSearchBaseUrl,
  userAgent:
      'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
  referer: 'https://www.kuwo.cn/',
  headers: {'Cookie': 'kw_token='},
  notes: [
    '搜索、专辑、歌单搜索共用一个 /r.s 接口，靠 st / ft 参数区分。',
    '榜单、歌词是加密响应：榜单用 WbdCrypto，歌词用 XOR + gzip。',
  ],
  calls: [
    PlatformApiCall(
      id: 'search',
      label: '搜索',
      method: PlatformApiMethod.get,
      url: kuwoSearchEndpoint,
      description: '按关键词搜索歌曲。',
      query: {
        'client': 'kt',
        'all': '{keyword}',
        'pn': '{pageIndex}',
        'rn': '{limit}',
        'uid': '794762570',
        'ver': 'kwplayer_ar_9.2.2.1',
        'vipver': '1',
        'show_copyright_off': '1',
        'newver': '1',
        'ft': 'music',
        'cluster': '0',
        'strategy': '2012',
        'encoding': 'utf8',
        'rformat': 'json',
        'vermerge': '1',
        'mobi': '1',
        'issubtitle': '1',
      },
      timeoutSeconds: 10,
      response: PlatformApiResponseMap(
        listPath: 'abslist',
        fields: _kwSongFields,
        notes: [
          'MUSICRID 形如 MUSIC_12345，取数字部分作 songmid。',
          '榜单接口返回小写字段（rid/id/name/artist/duration），解析要兼容两种大小写。',
          'rn 有隐藏上限：传 100 及以上反而只返回 10 首。',
        ],
      ),
    ),
    PlatformApiCall(
      id: 'album',
      label: '专辑曲目',
      method: PlatformApiMethod.get,
      url: kuwoSearchEndpoint,
      description: '按专辑 id 取曲目，固定每页 50 首翻页。',
      query: {
        'st': 'albuminfo',
        'albumid': '{albumId}',
        'encoding': 'utf8',
        'rformat': 'json',
        'client': 'kt',
        'pn': '{pageIndex}',
        'rn': '50',
        'vipver': '1',
        'mobi': '1',
        'show_copyright_off': '1',
        'newver': '1',
      },
      timeoutSeconds: 10,
      response: PlatformApiResponseMap(
        listPath: 'abslist',
        fields: _kwSongFields,
        notes: ['短页或整页重复说明已经到底。'],
      ),
    ),
    PlatformApiCall(
      id: 'artwork',
      label: '封面',
      method: PlatformApiMethod.get,
      url: kuwoArtworkEndpoint,
      description: '按 rid 取 500px 封面地址。',
      query: {
        'corp': 'kuwo',
        'type': 'rid_pic',
        'pictype': '500',
        'size': '500',
        'rid': '{songId}',
      },
      responseType: PlatformApiResponseType.text,
      timeoutSeconds: 5,
      response: PlatformApiResponseMap(
        listPath: '',
        notes: ['响应体直接就是图片地址，不是 JSON。'],
      ),
    ),
    PlatformApiCall(
      id: 'lyric',
      label: '歌词',
      method: PlatformApiMethod.get,
      url: '$kuwoLyricEndpoint?{lyricParams}',
      description: '加密歌词接口，参数与响应都需要按酷我协议处理。',
      headers: _kwMobileHeaders,
      responseType: PlatformApiResponseType.bytes,
      timeoutSeconds: 10,
      notes: [
        'lyricParams 由 kwBuildParams 生成：参数 XOR + base64 后拼进查询串。',
        '响应是 gzip 压缩的加密歌词，需 kwDecodeResponse 解码。',
      ],
    ),
    PlatformApiCall(
      id: 'rankSongs',
      label: '榜单歌曲',
      method: PlatformApiMethod.get,
      url: '$kuwoRankEndpoint?{signedParams}',
      description: '榜单桌面版接口，参数签名后拼进查询串。',
      headers: {'Referer': 'https://www.kuwo.cn/'},
      bodyEncoding: PlatformApiBodyEncoding.wbd,
      responseType: PlatformApiResponseType.text,
      timeoutSeconds: 10,
      body: {
        'uid': '',
        'devId': '',
        'sFrom': 'kuwo_sdk',
        'user_type': 'AP',
        'carSource': 'kwplayercar_ar_6.0.1.0_apk_keluze.apk',
        'id': '{rankId}',
        'pn': '{pageIndex}',
        'rn': '{limit}',
      },
      response: PlatformApiResponseMap(
        listPath: 'data.musiclist',
        fields: _kwSongFields,
        notes: [
          'signedParams 由 WbdCrypto.buildParam(body) 生成。',
          '响应是 base64 加密文本，解出 JSON 后 code 应为 200。',
        ],
      ),
    ),
    PlatformApiCall(
      id: 'songListSearch',
      label: '歌单搜索',
      method: PlatformApiMethod.get,
      url: kuwoSearchEndpoint,
      description: '按关键词搜索歌单。',
      query: {
        'client': 'kt',
        'all': '{keyword}',
        'pn': '{pageIndex}',
        'rn': '{limit}',
        'ft': 'songlist',
        'cluster': '0',
        'strategy': '2012',
        'encoding': 'utf8',
        'rformat': 'json',
        'vermerge': '1',
        'mobi': '1',
      },
      timeoutSeconds: 10,
      response: PlatformApiResponseMap(
        listPath: 'abslist',
        fields: {
          'id': 'playlistid',
          'name': 'name',
          'singer': 'nickname',
          'artwork': 'pic',
        },
      ),
    ),
    PlatformApiCall(
      id: 'songListDetail',
      label: '歌单详情',
      method: PlatformApiMethod.get,
      url: kuwoPlaylistEndpoint,
      description: '按歌单 id 取歌曲。',
      query: {
        'op': 'getlistinfo',
        'pid': '{songListId}',
        'pn': '{pageIndex}',
        'rn': '{limit}',
        'encode': 'utf8',
        'keyset': 'pl2012',
        'identity': 'kuwo',
        'pcjson': '1',
      },
      headers: _kwMobileHeaders,
      timeoutSeconds: 10,
      response: PlatformApiResponseMap(
        listPath: 'musiclist',
        fields: _kwSongFields,
        notes: ['歌单名在根节点的 title 或 info.name。'],
      ),
    ),
  ],
  playlist: PlatformApiPlaylist(
    links: [
      PlatformApiPlaylistLink(
        hosts: ['kuwo.cn'],
        idPatterns: [
          r'[?&]id=(\d+)',
          r'playlist/(\d+)',
          r'pid=(\d+)',
          r'detail/(\d+)',
        ],
      ),
    ],
    detail: 'songListDetail',
    name: 'title || info.name',
    // 一次取满：pn 从 0 起，rn 给到接口允许的上限。
    paging: PlatformApiPlaylistPaging(
      pageParam: 'pn',
      sizeParam: 'rn',
      pageSize: 1000,
      startPage: 0,
      maxPages: 1,
    ),
  ),
  artwork: PlatformApiArtwork(
    upgrades: [
      PlatformApiArtworkRule(pattern: r'/120/', replace: '/500/'),
    ],
    fallbacks: [
      PlatformApiArtworkRule(pattern: r'/500/', replace: '/300/'),
      PlatformApiArtworkRule(pattern: r'/500/', replace: '/120/'),
    ],
  ),
);

// ---------------------------------------------------------------------------
// 网易云音乐
// ---------------------------------------------------------------------------

const _wyExtraHeaders = {
  'Origin': 'https://music.163.com',
  'Referer': 'https://music.163.com/',
  'Accept': '*/*',
  'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
  'Connection': 'keep-alive',
};

const _wyFormHeaders = {
  'Origin': 'https://music.163.com',
  'Content-Type': 'application/x-www-form-urlencoded',
};

/// 歌词 / 评论 / 相似歌曲沿用的旧版 UA：新版 UA 在这些接口上偶发 403。
const _wyLegacyUserAgent =
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/60.0.3112.90 Safari/537.36';

const _wyLegacyHeaders = {
  'Origin': 'https://music.163.com',
  'Content-Type': 'application/x-www-form-urlencoded',
  'User-Agent': _wyLegacyUserAgent,
};

const neteaseApi = PlatformApi(
  platformId: 'wy',
  name: '网易云音乐',
  shortName: '网易',
  baseUrl: 'https://interface.music.163.com',
  userAgent:
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
  referer: 'https://music.163.com/',
  headers: _wyExtraHeaders,
  notes: [
    '搜索、歌词、评论、相似歌曲走 interface.music.163.com 的 eapi。',
    '专辑、榜单走 music.163.com 的 weapi。',
    '两种编码都要签名，密钥与算法在 WySource 内。',
  ],
  calls: [
    PlatformApiCall(
      id: 'search',
      label: '搜索',
      method: PlatformApiMethod.post,
      url: neteaseSearchEndpoint,
      description: '按关键词搜索歌曲，eapi 编码。',
      headers: _wyFormHeaders,
      bodyEncoding: PlatformApiBodyEncoding.eapi,
      signPath: '/api/search/song/list/page',
      timeoutSeconds: 10,
      body: {
        'keyword': '{keyword}',
        'needCorrect': '1',
        'channel': 'typing',
        'offset': '{offset}',
        'scene': 'normal',
        'total': '{firstPage}',
        'limit': '{limit}',
      },
      response: PlatformApiResponseMap(
        listPath: 'data.resources',
        fields: {
          'id': 'baseInfo.simpleSongData.id',
          'name': 'baseInfo.simpleSongData.name',
          'singer': 'baseInfo.simpleSongData.ar[].name',
          'album': 'baseInfo.simpleSongData.al.name',
          'duration': 'baseInfo.simpleSongData.dt',
          'artwork': 'baseInfo.simpleSongData.al.picUrl',
          'songmid': 'baseInfo.simpleSongData.id',
        },
        durationUnit: 'milliseconds',
        notes: ['dt 单位是毫秒。', '需要保留 fee / privilege / h / m / l 等版权字段进 meta。'],
      ),
    ),
    PlatformApiCall(
      id: 'album',
      label: '专辑曲目',
      method: PlatformApiMethod.post,
      url: '$neteaseWeapiHost/weapi/v1/album/{albumId}',
      description: '按专辑 id 取曲目与发行信息，weapi 编码。',
      headers: _wyFormHeaders,
      bodyEncoding: PlatformApiBodyEncoding.weapi,
      timeoutSeconds: 12,
      body: {'csrf_token': '', 'id': '{albumId}'},
      response: PlatformApiResponseMap(
        listPath: 'songs',
        notes: [
          '曲目可能在顶层 songs，也可能在 album.songs。',
          'album.publishTime 与 album.name 要补进 meta。',
          '直接走 /api/album 会返回 -462，必须用 weapi。',
        ],
      ),
    ),
    PlatformApiCall(
      id: 'lyric',
      label: '歌词',
      method: PlatformApiMethod.post,
      url: neteaseLyricEndpoint,
      description: '一次取回主歌词、翻译与音译，eapi 编码。',
      headers: _wyLegacyHeaders,
      bodyEncoding: PlatformApiBodyEncoding.eapi,
      signPath: '/api/song/lyric/v1',
      timeoutSeconds: 10,
      body: {
        'id': '{songId}',
        'cp': false,
        'tv': 0,
        'lv': 0,
        'rv': 0,
        'kv': 0,
        'yv': 0,
        'ytv': 0,
        'yrv': 0,
      },
      response: PlatformApiResponseMap(
        listPath: 'lrc.lyric',
        notes: ['同一响应里还有 tlyric（翻译）与 romalrc（音译）。', 'yrc 是逐字歌词，优先使用并转成 LRCX。'],
      ),
    ),
    PlatformApiCall(
      id: 'rankPlaylist',
      label: '榜单曲目 id',
      method: PlatformApiMethod.post,
      url: '$neteaseWeapiHost/weapi/v3/playlist/detail',
      description: '榜单分两步：先取 trackIds。',
      headers: _wyFormHeaders,
      bodyEncoding: PlatformApiBodyEncoding.weapi,
      timeoutSeconds: 10,
      body: {'id': '{rankId}', 'n': '{limit}', 'p': '{page}'},
      response: PlatformApiResponseMap(
        listPath: 'playlist.trackIds',
        fields: {'id': 'id'},
        notes: ['n / p 控制数量与页码；不传会把整榜拉回来。'],
      ),
    ),
    PlatformApiCall(
      id: 'rankDetail',
      label: '榜单歌曲详情',
      method: PlatformApiMethod.post,
      url: '$neteaseWeapiHost/weapi/v3/song/detail',
      description: '榜单第二步：用 trackIds 换歌曲详情。',
      headers: _wyFormHeaders,
      bodyEncoding: PlatformApiBodyEncoding.weapi,
      timeoutSeconds: 10,
      body: {'c': '[{songRefs}]', 'ids': '[{songIdList}]'},
      response: PlatformApiResponseMap(
        listPath: 'songs',
        notes: ['privileges 与 songs 同序，按下标合并进 meta。'],
      ),
    ),
    PlatformApiCall(
      id: 'comments',
      label: '歌曲评论',
      method: PlatformApiMethod.post,
      url:
          'https://interface.music.163.com/eapi/v1/resource/comments/'
          'R_SO_4_{songId}',
      description: '取热门评论与最新评论，eapi 编码。',
      headers: _wyLegacyHeaders,
      bodyEncoding: PlatformApiBodyEncoding.eapi,
      signPath: '/api/v1/resource/comments/R_SO_4_{songId}',
      timeoutSeconds: 10,
      body: {
        'rid': '{songId}',
        'offset': '{offset}',
        'total': '{firstPage}',
        'limit': '{limit}',
      },
      response: PlatformApiResponseMap(
        listPath: 'comments',
        notes: ['首屏还有 hotComments；翻页只有 comments。'],
      ),
    ),
    PlatformApiCall(
      id: 'similar',
      label: '相似歌曲',
      method: PlatformApiMethod.post,
      url: 'https://interface.music.163.com/eapi/discovery/simiSong',
      description: '取与当前歌曲相近的歌，用于接续播放。',
      headers: _wyLegacyHeaders,
      bodyEncoding: PlatformApiBodyEncoding.eapi,
      signPath: '/api/discovery/simiSong',
      timeoutSeconds: 10,
      body: {'songid': '{songId}', 'limit': '{limit}', 'offset': '0'},
      response: PlatformApiResponseMap(
        listPath: 'songs',
        fields: {
          'id': 'id',
          'name': 'name',
          'singer': 'artists[].name',
          'album': 'album.name',
          'duration': 'duration',
          'artwork': 'album.picUrl',
        },
        durationUnit: 'milliseconds',
      ),
    ),
    PlatformApiCall(
      id: 'playlistDetail',
      label: '歌单详情',
      method: PlatformApiMethod.post,
      url: '$neteaseWeapiHost/api/v6/playlist/detail',
      description: '取歌单名与完整 trackIds；这一步是明文接口，不走 eapi。',
      headers: _wyFormHeaders,
      bodyEncoding: PlatformApiBodyEncoding.form,
      timeoutSeconds: 12,
      body: {'id': '{playlistId}'},
      response: PlatformApiResponseMap(
        listPath: 'playlist.trackIds',
        fields: {'id': 'id'},
        notes: [
          'tracks 只回前若干首，完整顺序必须读 trackIds。',
          '这条走 music.163.com 的明文 api（不是 weapi），导入配置才能用。',
        ],
      ),
    ),
    PlatformApiCall(
      id: 'playlistTracks',
      label: '歌单曲目详情',
      method: PlatformApiMethod.post,
      url: 'https://interface3.music.163.com/api/v3/song/detail',
      description: '用一批 trackId 换歌曲详情，明文接口。',
      headers: _wyFormHeaders,
      bodyEncoding: PlatformApiBodyEncoding.form,
      timeoutSeconds: 15,
      body: {'c': '{c}'},
      response: PlatformApiResponseMap(
        listPath: 'songs',
        fields: {
          'id': 'id',
          'name': 'name',
          'singer': 'ar[].name',
          'album': 'al.name',
          'duration': 'dt',
          'artwork': 'al.picUrl',
          'songmid': 'id',
        },
        durationUnit: 'milliseconds',
        notes: ['c 是 [{"id":101,"v":0}] 形式的 JSON 字符串，单批上限 100 首。'],
      ),
    ),
  ],
  playlist: PlatformApiPlaylist(
    links: [
      PlatformApiPlaylistLink(
        hosts: ['music.163.com', '163.com'],
        idPatterns: [r'[?&]id=(\d+)', r'playlist/(\d+)', r'[?&]list=(\d+)'],
      ),
      PlatformApiPlaylistLink(
        hosts: ['163cn.tv'],
        // 短链本身不含 id，先跟一次跳转。
        idPatterns: [r'[?&]id=(\d+)', r'(\d{5,})'],
        followRedirect: true,
      ),
    ],
    detail: 'playlistDetail',
    name: 'playlist.name',
    trackIds: 'playlist.trackIds[].id',
    batch: PlatformApiPlaylistBatch(
      call: 'playlistTracks',
      size: 100,
      concurrency: 3,
      idsParam: 'c',
      encode: 'json',
      itemTemplate: {'id': '{id}', 'v': 0},
    ),
  ),
  artwork: PlatformApiArtwork(
    upgrades: [
      // 先替掉已有的 ?param=，没有 query 时在结尾追加。
      PlatformApiArtworkRule(pattern: r'(\?.*)?$', replace: '?param=1000y1000'),
    ],
    fallbacks: [
      PlatformApiArtworkRule(pattern: r'(\?.*)?$', replace: '?param=500y500'),
      PlatformApiArtworkRule(pattern: r'\?.*$', replace: ''),
    ],
  ),
);

/// 展示顺序与搜索页的平台顺序一致。
const List<PlatformApi> builtInPlatformApis = [
  qqApi,
  kuwoApi,
  neteaseApi,
  kugouApi,
];

/// 允许在应用内修改、也允许用导入文件整份替换请求配置的内置平台。
///
/// 四个内置平台都有各自手写的 Source：请求形状来自配置，响应解析仍在代码里。
/// 所以这里能放开的只有「发什么请求」，换一家响应结构完全不同的服务还是得走
/// 导入平台。
const Set<String> editableBuiltInPlatformIds = {'tx', 'kw', 'wy', 'kg'};

bool isEditableBuiltInPlatform(String platformId) =>
    editableBuiltInPlatformIds.contains(platformId);

PlatformApi? platformApiFor(String platformId) {
  for (final api in builtInPlatformApis) {
    if (api.platformId == platformId) return api;
  }
  return null;
}

/// 查看页与测试共用的示例值。
///
/// 每个占位符都要在这里有值，否则 `resolve` 会抛错——这正是我们想要的：
/// 新增接口时忘了登记示例值，测试会立刻发现。
const Map<String, Object?> platformApiSampleValues = {
  'keyword': '晴天',
  'page': 1,
  'pageIndex': 0,
  'limit': 20,
  'offset': 0,
  'firstPage': true,
  'albumId': '000MkMni19ClKG',
  'songListId': '347230',
  'playlistId': '347230',
  'c': '[{"id":101,"v":0}]',
  'rankId': 26,
  'songmid': '0039MnYb0qxYhV',
  'songId': 186016,
  'hash': 'F1B2C3D4',
  'durationMs': 269000,
  'lyricId': '123456',
  'accessKey': 'abc123',
  'lyricParams': 'dXNlcj0xMjM0NQ==',
  'signedParams': 'appId=1&sign=abc',
  'songIdList': '101,102',
  'songRefs': '{"id":101},{"id":102}',
};
