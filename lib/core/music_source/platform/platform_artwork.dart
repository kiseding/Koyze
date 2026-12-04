/// 按配置改写封面地址。
///
/// 只做两件与平台无关的事：把规则依次套用到地址上得到「更大」的那版，以及
/// 产出若干备用候选。哪家 CDN 用什么标记放大图，全部写在平台的 `artwork`
/// 里——这里不认识 `R500x500`，也不认识 `/120/`。
library;

import 'imported_platform_store.dart';
import 'platform_api_config.dart';

/// Resolve artwork settings by hostname even when the track came from a NAS.
/// Prefer the most specific match when configurations share a CDN.
PlatformApi? platformApiForArtworkUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
    return null;
  }
  final host = uri.host.toLowerCase();
  PlatformApi? best;
  var matchedLength = 0;
  for (final entry in ImportedPlatformRegistry.platforms) {
    for (final domain in entry.api.artwork?.hosts ?? const <String>[]) {
      if (domain.length <= matchedLength) continue;
      if (host == domain || host.endsWith('.$domain')) {
        best = entry.api;
        matchedLength = domain.length;
      }
    }
  }
  return best;
}

/// 依次套用 [PlatformApiArtwork.upgrades]，返回第一版发生变化的地址。
///
/// 返回 null 表示没有任何规则命中：调用方应当继续用原地址，而不是把地址
/// 当成坏数据丢掉。
String? upgradedArtworkUrl(String? artwork, PlatformApiArtwork? rules) {
  if (artwork == null || artwork.isEmpty || rules == null) return null;
  final upgraded = rules.upgrades.fold<String>(
    artwork,
    (value, rule) => _applyArtworkRule(value, rule),
  );
  return upgraded == artwork ? null : upgraded;
}

/// 备用候选：升级版在前，原图其次，再按 [PlatformApiArtwork.fallbacks]
/// 各产出一条。去重后返回；原地址为空时返回空列表。
List<String> artworkVariantUrls(String? artwork, PlatformApiArtwork? rules) {
  if (artwork == null || artwork.isEmpty) return const [];
  final upgraded = upgradedArtworkUrl(artwork, rules);
  final candidates = <String>{
    if (upgraded != null) upgraded,
    artwork,
  };
  if (rules != null) {
    for (final rule in rules.fallbacks) {
      final variant = _applyArtworkRule(artwork, rule);
      if (variant.isNotEmpty) candidates.add(variant);
    }
  }
  return candidates.toList(growable: false);
}

String _applyArtworkRule(String url, PlatformApiArtworkRule rule) {
  final pattern = RegExp(rule.pattern);
  if (!pattern.hasMatch(url)) return url;
  // 只替换第一处：一条规则对应地址里的一处标记（宽度段、query），全量替换
  // 会在零宽匹配（`$`）上重复插入，把 `?param=1000y1000` 叠成两遍。
  return url.replaceFirstMapped(
    pattern,
    (match) => _expandReplacement(rule.replace, match),
  );
}

/// 展开 `$1`…`$9` 与 `$$`。没有对应捕获组时留空，不把 `$1` 原样写进地址。
String _expandReplacement(String template, Match match) {
  final buffer = StringBuffer();
  for (var i = 0; i < template.length; i++) {
    final char = template[i];
    if (char != r'$' || i + 1 >= template.length) {
      buffer.write(char);
      continue;
    }
    final next = template[i + 1];
    if (next == r'$') {
      buffer.write(r'$');
      i++;
      continue;
    }
    final group = int.tryParse(next);
    if (group == null) {
      buffer.write(char);
      continue;
    }
    buffer.write(group <= match.groupCount ? (match.group(group) ?? '') : '');
    i++;
  }
  return buffer.toString();
}
