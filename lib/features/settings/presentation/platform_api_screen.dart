import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/music_source/platform/platform_api_catalog.dart';
import '../../../core/music_source/platform/platform_api_config.dart';
import '../../../core/platform/app_clipboard.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/platform_colors.dart';
import '../../../core/widgets/app_notification.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../l10n/app_strings.dart';

/// 平台接口一览。
///
/// 四个内置平台把地址、参数、请求头写在各自的 Source 里时，想回答
/// 「酷我榜单是怎么调的」「网易歌词要哪些参数」只能翻代码。这一页把接口
/// 配置直接摊开：按平台切换，逐条展开看请求、示例、参数、请求头、响应字段
/// 与实现备注，并能把单条接口或整份配置复制成 JSON。
///
/// 只读。配置是编译期常量，页面不提供编辑——改接口仍然要改代码里的
/// `platform_api_catalog.dart`，这样接口变更一定会走代码审查和测试。
class PlatformApiScreen extends StatefulWidget {
  const PlatformApiScreen({super.key, this.apis = builtInPlatformApis});

  /// 默认是四个内置平台；测试可传入更小的集合。
  final List<PlatformApi> apis;

  @override
  State<PlatformApiScreen> createState() => _PlatformApiScreenState();
}

class _PlatformApiScreenState extends State<PlatformApiScreen> {
  int _platformIndex = 0;
  final Set<String> _expanded = <String>{};

  PlatformApi get _api => widget.apis[_platformIndex];

  Future<void> _copy(String text) async {
    await setClipboardText(text);
    if (!mounted) return;
    showAppNotification(
      S.of(context).platformApiCopied,
      type: AppNotificationType.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final api = _api;
    return Scaffold(
      backgroundColor: AppColors.scaffold(context),
      appBar: KoyzePageAppBar(
        title: s.platformApis,
        actions: [
          IconButton(
            icon: const Icon(Icons.copy_all_rounded),
            tooltip: s.platformApiCopyAll,
            onPressed: () => _copy(api.toPrettyJson()),
          ),
        ],
      ),
      extendBodyBehindAppBar: true,
      body: SafeArea(
        top: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            koyzeAppBarExtent(context) + 10,
            16,
            40,
          ),
          children: [
            _IntroCard(
              intro: s.platformApiIntro,
              readOnly: s.platformApiReadOnly,
            ),
            const SizedBox(height: 16),
            _PlatformChips(
              apis: widget.apis,
              selected: _platformIndex,
              onSelected: (index) => setState(() {
                _platformIndex = index;
                _expanded.clear();
              }),
            ),
            const SizedBox(height: 14),
            _PlatformSummary(api: api),
            const SizedBox(height: 8),
            for (final call in api.calls)
              _ApiCallCard(
                key: ValueKey('platform-api-${api.platformId}-${call.id}'),
                api: api,
                call: call,
                expanded: _expanded.contains(call.id),
                onToggle: () => setState(() {
                  if (!_expanded.remove(call.id)) _expanded.add(call.id);
                }),
                onCopy: () => _copy(_callPayload(api, call)),
              ),
          ],
        ),
      ),
    );
  }

  static String _callPayload(PlatformApi api, PlatformApiCall call) {
    final example = _exampleOf(api, call);
    return const JsonEncoder.withIndent('  ').convert({
      'platform': api.platformId,
      ...call.toJson(),
      if (example != null) 'example': example.toJson(),
    });
  }
}

PlatformApiRequest? _exampleOf(PlatformApi api, PlatformApiCall call) {
  try {
    return api.resolve(call.id, platformApiSampleValues);
  } catch (_) {
    // 新增接口还没登记示例值时，页面仍然可用，只是不显示示例。
    return null;
  }
}

class _IntroCard extends StatelessWidget {
  const _IntroCard({required this.intro, required this.readOnly});

  final String intro;
  final String readOnly;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.hub_rounded, size: 18, color: accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  intro,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: AppColors.secondaryText(context),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  readOnly,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: AppColors.mutedText(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlatformChips extends StatelessWidget {
  const _PlatformChips({
    required this.apis,
    required this.selected,
    required this.onSelected,
  });

  final List<PlatformApi> apis;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var index = 0; index < apis.length; index++) ...[
            if (index > 0) const SizedBox(width: 8),
            _PlatformChip(
              api: apis[index],
              selected: index == selected,
              onTap: () => onSelected(index),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlatformChip extends StatelessWidget {
  const _PlatformChip({
    required this.api,
    required this.selected,
    required this.onTap,
  });

  final PlatformApi api;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final brand = platformBrandColor(context, api.platformId);
    final fill = platformBrandFill(api.platformId);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? fill : AppColors.card(context),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? fill
                  : AppColors.cardBorder(context).withValues(alpha: 0.7),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: selected ? Colors.white : brand,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                api.shortName,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected
                      ? Colors.white
                      : AppColors.onScaffold(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlatformSummary extends StatelessWidget {
  const _PlatformSummary({required this.api});

  final PlatformApi api;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            api.name,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.onScaffold(context),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${api.baseUrl} · ${s.platformApiCallsCount(api.calls.length)}',
            style: TextStyle(
              fontSize: 11.5,
              fontFamily: 'monospace',
              color: AppColors.mutedText(context),
            ),
          ),
          if (api.notes.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final note in api.notes) _BulletLine(note),
          ],
        ],
      ),
    );
  }
}

class _ApiCallCard extends StatelessWidget {
  const _ApiCallCard({
    super.key,
    required this.api,
    required this.call,
    required this.expanded,
    required this.onToggle,
    required this.onCopy,
  });

  final PlatformApi api;
  final PlatformApiCall call;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: AppColors.cardBorder(context).withValues(alpha: 0.75),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(13, 12, 10, 12),
              child: Row(
                children: [
                  _MethodBadge(method: call.method),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          call.label,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: AppColors.onScaffold(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          call.id,
                          style: TextStyle(
                            fontSize: 11,
                            fontFamily: 'monospace',
                            color: AppColors.mutedText(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: AppColors.mutedText(context),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: expanded
                ? _CallDetails(api: api, call: call, onCopy: onCopy)
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class _MethodBadge extends StatelessWidget {
  const _MethodBadge({required this.method});

  final PlatformApiMethod method;

  @override
  Widget build(BuildContext context) {
    final post = method == PlatformApiMethod.post;
    // 浅色底上用压深的一档：系统绿/橙直接铺在浅底上做小字，对比度不够。
    final dark = AppColors.isDark(context);
    final color = post
        ? (dark ? AppColors.warning : const Color(0xFF8A5300))
        : (dark ? AppColors.success : const Color(0xFF1B6E39));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        post ? 'POST' : 'GET',
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: color,
        ),
      ),
    );
  }
}

class _CallDetails extends StatelessWidget {
  const _CallDetails({
    required this.api,
    required this.call,
    required this.onCopy,
  });

  final PlatformApi api;
  final PlatformApiCall call;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final example = _exampleOf(api, call);
    final headers = {...api.defaultHeaders, ...call.headers};
    final response = call.response;
    return Padding(
      padding: const EdgeInsets.fromLTRB(13, 0, 13, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(
            height: 1,
            color: AppColors.cardBorder(context).withValues(alpha: 0.5),
          ),
          if (call.description.isNotEmpty) ...[
            const SizedBox(height: 11),
            Text(
              call.description,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: AppColors.secondaryText(context),
              ),
            ),
          ],
          const SizedBox(height: 11),
          _CodeBox(text: call.url),
          if (example != null) ...[
            const SizedBox(height: 8),
            _LabelValue(
              label: s.platformApiSample,
              value: example.uri.toString(),
              monospace: true,
            ),
          ],
          const SizedBox(height: 13),
          _SectionTitle(s.platformApiParams),
          if (call.query.isEmpty)
            _MutedLine(s.platformApiNoParams)
          else
            _KeyValueTable(entries: call.query),
          if (call.body.isNotEmpty) ...[
            const SizedBox(height: 13),
            _SectionTitle(
              '${s.platformApiEncoding} · ${_encodingLabel(call.bodyEncoding)}',
            ),
            _CodeBox(
              text: const JsonEncoder.withIndent('  ').convert(call.body),
            ),
          ],
          const SizedBox(height: 13),
          _SectionTitle(s.platformApiHeaders),
          _KeyValueTable(entries: headers),
          if (response != null) ...[
            const SizedBox(height: 13),
            _SectionTitle(s.platformApiResponse),
            if (response.listPath.isNotEmpty)
              _LabelValue(
                label: s.platformApiListPath,
                value: response.listPath,
                monospace: true,
              ),
            if (response.fields.isNotEmpty)
              _KeyValueTable(entries: response.fields),
            if (response.durationUnit == 'milliseconds')
              const _MutedLine('duration unit: milliseconds'),
            for (final note in response.notes) _BulletLine(note),
          ],
          if (call.notes.isNotEmpty) ...[
            const SizedBox(height: 13),
            _SectionTitle(s.platformApiNotes),
            for (final note in call.notes) _BulletLine(note),
          ],
          const SizedBox(height: 13),
          Row(
            children: [
              Text(
                s.platformApiTimeout(call.timeoutSeconds),
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppColors.mutedText(context),
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: onCopy,
                icon: const Icon(Icons.copy_rounded, size: 15),
                label: Text(s.platformApiCopyCall),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _encodingLabel(PlatformApiBodyEncoding encoding) {
    return switch (encoding) {
      PlatformApiBodyEncoding.none => 'query',
      PlatformApiBodyEncoding.form => 'x-www-form-urlencoded',
      PlatformApiBodyEncoding.json => 'JSON',
      PlatformApiBodyEncoding.eapi => 'eapi',
      PlatformApiBodyEncoding.weapi => 'weapi',
      PlatformApiBodyEncoding.wbd => 'wbd',
    };
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
          color: AppColors.mutedText(context),
        ),
      ),
    );
  }
}

class _CodeBox extends StatelessWidget {
  const _CodeBox({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.fill(context),
        borderRadius: BorderRadius.circular(9),
      ),
      child: SelectableText(
        text,
        style: TextStyle(
          fontSize: 11.5,
          height: 1.45,
          fontFamily: 'monospace',
          color: AppColors.secondaryText(context),
        ),
      ),
    );
  }
}

class _LabelValue extends StatelessWidget {
  const _LabelValue({
    required this.label,
    required this.value,
    this.monospace = false,
  });

  final String label;
  final String value;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 86,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.mutedText(context),
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.4,
                fontFamily: monospace ? 'monospace' : null,
                color: AppColors.secondaryText(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _KeyValueTable extends StatelessWidget {
  const _KeyValueTable({required this.entries});

  final Map<Object?, Object?> entries;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final entry in entries.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 118,
                  child: Text(
                    '${entry.key}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontFamily: 'monospace',
                      color: AppColors.mutedText(context),
                    ),
                  ),
                ),
                Expanded(
                  child: SelectableText(
                    _displayValue(entry.value),
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.4,
                      fontFamily: 'monospace',
                      color: AppColors.secondaryText(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  static String _displayValue(Object? value) {
    if (value == null) return '—';
    if (value is String) return value.isEmpty ? '""' : value;
    if (value is Map || value is List) {
      try {
        return jsonEncode(value);
      } catch (_) {
        return '$value';
      }
    }
    return '$value';
  }
}

class _MutedLine extends StatelessWidget {
  const _MutedLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(fontSize: 11.5, color: AppColors.mutedText(context)),
    );
  }
}

class _BulletLine extends StatelessWidget {
  const _BulletLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 5, right: 6),
            child: Container(
              width: 3,
              height: 3,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.mutedText(context),
              ),
            ),
          ),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.45,
                color: AppColors.mutedText(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
