import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/music_source/platform/platform_api_catalog.dart';
import '../../../core/music_source/platform/platform_api_config.dart';
import '../../../core/music_source/platform/platform_api_edit.dart';
import '../../../core/music_source/platform/platform_api_override_store.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_notification.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_modal.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../core/widgets/koyze_sheet.dart';
import '../../../l10n/app_strings.dart';
import 'platform_override_provider.dart';

/// 内置平台的接口编辑页。
///
/// 只开放请求形状：名称、方法、地址、参数、请求体、请求头、超时。响应解析
/// 仍走平台自己的代码，所以这里改了地址或参数不需要同步改解析器；反过来，
/// 想换一家响应格式完全不同的服务，应该走「导入平台」而不是改这里。
class PlatformApiEditScreen extends ConsumerStatefulWidget {
  const PlatformApiEditScreen({super.key, required this.platformId});

  final String platformId;

  @override
  ConsumerState<PlatformApiEditScreen> createState() =>
      _PlatformApiEditScreenState();
}

class _PlatformApiEditScreenState extends ConsumerState<PlatformApiEditScreen> {
  /// 编译期常量，用作空值与「恢复默认」的参照。
  late final PlatformApi _builtIn;

  /// 补丁的基准：被导入文件整份替换过就是替换配置，否则是内置配置。
  late final PlatformApi _base;

  /// 界面显示用的配置（基准 + 已有补丁），也是「什么都没改」的比对对象。
  late final PlatformApi _current;

  late final PlatformApiOverride? _existing;

  late final TextEditingController _name;
  late final TextEditingController _shortName;
  late final Map<String, PlatformApiCall> _calls;

  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _builtIn = builtInPlatformApis.firstWhere(
      (api) => api.platformId == widget.platformId,
      orElse: () => builtInPlatformApis.first,
    );
    _existing = PlatformApiOverrideRegistry.get(_builtIn.platformId);
    _base = _existing?.replacement ?? _builtIn;
    _current = _existing?.applyTo(_builtIn) ?? _builtIn;
    _name = TextEditingController(text: _current.name);
    _shortName = TextEditingController(text: _current.shortName);
    _calls = {for (final call in _current.calls) call.id: call};
  }

  @override
  void dispose() {
    _name.dispose();
    _shortName.dispose();
    super.dispose();
  }

  bool get _hasOverride =>
      PlatformApiOverrideRegistry.contains(_base.platformId);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      backgroundColor: AppColors.scaffold(context),
      appBar: KoyzePageAppBar(
        title: s.platformApiEdit,
        actions: [
          TextButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.check_rounded, size: 17),
            label: Text(s.save),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.accentOf(context),
              textStyle: const TextStyle(fontSize: 13),
            ),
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
            _HintCard(text: s.platformApiEditHint(_current.name)),
            const SizedBox(height: 16),
            _SectionLabel(s.platformApiEditName),
            _EditField(
              fieldKey: const ValueKey('platform-api-edit-name'),
              controller: _name,
              hint: _builtIn.name,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 10),
            _SectionLabel(s.platformApiEditShortName),
            _EditField(
              fieldKey: const ValueKey('platform-api-edit-short-name'),
              controller: _shortName,
              hint: _builtIn.shortName,
              textInputAction: TextInputAction.done,
            ),
            const SizedBox(height: 4),
            Text(
              s.platformApiEditShortNameHint,
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.mutedText(context),
              ),
            ),
            const SizedBox(height: 18),
            _SectionLabel(s.platformApiCallsCount(_calls.length)),
            for (final call in _current.calls)
              if (_calls[call.id] case final edited?)
                _CallRow(
                  key: ValueKey('platform-api-edit-${call.id}'),
                  call: edited,
                  onTap: () => _editCall(call.id),
                ),
            if (_hasOverride) ...[
              const SizedBox(height: 18),
              _ResetButton(
                onPressed: _saving ? null : _confirmReset,
                label: s.platformApiEditReset,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    final s = S.of(context);
    final name = _name.text.trim();
    setState(() => _saving = true);
    try {
      final override = buildPlatformApiOverride(
        base: _base,
        name: name,
        shortName: _shortName.text,
        calls: _calls,
        replacement: _existing?.replacement,
      );
      if (override.isEmpty) {
        // 什么都没改：不必写盘，直接回去。
        if (!mounted) return;
        Navigator.pop(context, false);
        return;
      }
      await ref.read(platformApiOverridesProvider.notifier).save(override);
      if (!mounted) return;
      showAppNotification(
        s.platformApiEditSaveDone(name),
        type: AppNotificationType.success,
      );
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppNotification(
        s.platformApiEditSaveFailed(_reasonOf(error)),
        type: AppNotificationType.error,
      );
    }
  }

  Future<void> _confirmReset() async {
    final s = S.of(context);
    final confirmed = await showKoyzeDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.platformApiEditReset),
        content: Text(s.platformApiEditResetConfirm(_current.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(s.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              s.reset,
              style: TextStyle(
                color: Theme.of(dialogContext).colorScheme.error,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(platformApiOverridesProvider.notifier)
          .reset(_base.platformId);
      if (!mounted) return;
      showAppNotification(
        s.platformApiEditResetDone,
        type: AppNotificationType.success,
      );
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppNotification(
        s.platformApiEditSaveFailed(_reasonOf(error)),
        type: AppNotificationType.error,
      );
    }
  }

  void _editCall(String id) {
    final call = _calls[id];
    if (call == null) return;
    showKoyzeSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CallEditorSheet(
        call: call,
        onSave: (edited) => setState(() => _calls[id] = edited),
      ),
    );
  }

  static String _reasonOf(Object error) {
    if (error is PlatformApiEditException) return error.message;
    return '$error';
  }
}

class _CallEditorSheet extends StatefulWidget {
  const _CallEditorSheet({required this.call, required this.onSave});

  final PlatformApiCall call;
  final ValueChanged<PlatformApiCall> onSave;

  @override
  State<_CallEditorSheet> createState() => _CallEditorSheetState();
}

class _CallEditorSheetState extends State<_CallEditorSheet> {
  late final TextEditingController _label;
  late final TextEditingController _url;
  late final TextEditingController _query;
  late final TextEditingController _body;
  late final TextEditingController _headers;
  late final TextEditingController _timeout;
  late PlatformApiMethod _method;
  String _error = '';

  PlatformApiCall get _call => widget.call;

  @override
  void initState() {
    super.initState();
    _method = _call.method;
    _label = TextEditingController(text: _call.label);
    _url = TextEditingController(text: _call.url);
    _query = TextEditingController(text: _prettyJson(_call.query));
    _body = TextEditingController(text: _prettyJson(_call.body));
    _headers = TextEditingController(text: _prettyJson(_call.headers));
    _timeout = TextEditingController(text: '${_call.timeoutSeconds}');
  }

  @override
  void dispose() {
    _label.dispose();
    _url.dispose();
    _query.dispose();
    _body.dispose();
    _headers.dispose();
    _timeout.dispose();
    super.dispose();
  }

  void _submit() {
    final s = S.of(context);
    try {
      final edited = PlatformApiCall(
        id: _call.id,
        label: _label.text.trim(),
        description: _call.description,
        method: _method,
        url: _url.text.trim(),
        query: _parseJsonObject(_query.text, s.platformApiEditQuery),
        body: _call.hasBody
            ? _parseJsonObject(_body.text, s.platformApiEditBody)
            : _call.body,
        headers: _parseHeaderMap(
          _headers.text,
          s.platformApiEditHeaders,
          s.platformApiEditInvalidJson(s.platformApiEditHeaders),
        ),
        bodyEncoding: _call.bodyEncoding,
        responseType: _call.responseType,
        signPath: _call.signPath,
        response: _call.response,
        timeoutSeconds: int.tryParse(_timeout.text.trim()) ?? 0,
        notes: _call.notes,
      );
      validatePlatformApiCall(edited);
      widget.onSave(edited);
      Navigator.pop(context);
    } on _FieldError catch (error) {
      setState(() => _error = error.message);
    } on PlatformApiEditException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s.platformApiEditOpenCall,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: AppColors.onScaffold(context),
                      ),
                    ),
                  ),
                  Text(
                    _call.id,
                    style: TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      color: AppColors.mutedText(context),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            _SectionLabel(s.platformApiEditCallName),
            _EditField(
              fieldKey: const ValueKey('platform-api-call-label'),
              controller: _label,
              hint: _call.label,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            _SectionLabel(s.platformApiEditMethod),
            Row(
              children: [
                for (final option in PlatformApiMethod.values) ...[
                  ChoiceChip(
                    label: Text(
                      option == PlatformApiMethod.get ? 'GET' : 'POST',
                    ),
                    selected: _method == option,
                    onSelected: (_) => setState(() => _method = option),
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
            const SizedBox(height: 12),
            _SectionLabel(s.platformApiEditUrl),
            _EditField(
              fieldKey: const ValueKey('platform-api-call-url'),
              controller: _url,
              hint: 'https://...',
              monospace: true,
              maxLines: 2,
              minLines: 1,
            ),
            const SizedBox(height: 12),
            _SectionLabel(s.platformApiEditQuery),
            _EditField(
              fieldKey: const ValueKey('platform-api-call-query'),
              controller: _query,
              monospace: true,
              minLines: 4,
              maxLines: 8,
            ),
            if (_call.hasBody) ...[
              const SizedBox(height: 12),
              _SectionLabel(s.platformApiEditBody),
              _EditField(
                fieldKey: const ValueKey('platform-api-call-body'),
                controller: _body,
                monospace: true,
                minLines: 4,
                maxLines: 8,
              ),
            ],
            const SizedBox(height: 12),
            _SectionLabel(s.platformApiEditHeaders),
            _EditField(
              fieldKey: const ValueKey('platform-api-call-headers'),
              controller: _headers,
              monospace: true,
              minLines: 3,
              maxLines: 6,
            ),
            const SizedBox(height: 12),
            _SectionLabel(s.platformApiEditTimeout),
            _EditField(
              fieldKey: const ValueKey('platform-api-call-timeout'),
              controller: _timeout,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
            ),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                _error,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    s.cancel,
                    style: TextStyle(color: AppColors.mutedText(context)),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _submit, child: Text(s.save)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _prettyJson(Object? value) =>
    const JsonEncoder.withIndent('  ').convert(value ?? const {});

Map<String, Object?> _parseJsonObject(String text, String field) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return const {};
  late final Object? decoded;
  try {
    decoded = jsonDecode(trimmed);
  } on FormatException {
    throw _FieldError('「$field」不是合法的 JSON。');
  }
  if (decoded is! Map) {
    throw _FieldError('「$field」必须是 JSON 对象。');
  }
  return decoded.map((key, value) => MapEntry('$key', value));
}

Map<String, String> _parseHeaderMap(
  String text,
  String field,
  String fallback,
) {
  final parsed = _parseJsonObject(text, field);
  final result = <String, String>{};
  for (final entry in parsed.entries) {
    final value = entry.value;
    if (value is! String) throw _FieldError(fallback);
    result[entry.key] = value;
  }
  return result;
}

class _FieldError implements Exception {
  const _FieldError(this.message);

  final String message;
}

class _HintCard extends StatelessWidget {
  const _HintCard({required this.text});

  final String text;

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
          Icon(Icons.tune_rounded, size: 18, color: accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: AppColors.secondaryText(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 0, 2, 6),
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

class _EditField extends StatelessWidget {
  const _EditField({
    required this.controller,
    this.fieldKey,
    this.hint,
    this.monospace = false,
    this.minLines,
    this.maxLines = 1,
    this.keyboardType,
    this.textInputAction,
  });

  final TextEditingController controller;
  final Key? fieldKey;
  final String? hint;
  final bool monospace;
  final int? minLines;
  final int maxLines;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      minLines: minLines,
      maxLines: maxLines,
      autocorrect: false,
      enableSuggestions: false,
      style: TextStyle(
        color: AppColors.onScaffold(context),
        fontFamily: monospace ? 'monospace' : null,
        fontSize: 13.5,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: AppColors.mutedText(context)),
        filled: true,
        fillColor: AppColors.fill(context),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
      ),
    );
  }
}

class _CallRow extends StatelessWidget {
  const _CallRow({super.key, required this.call, required this.onTap});

  final PlatformApiCall call;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.cardBorder(context).withValues(alpha: 0.75),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
          child: Row(
            children: [
              _MethodTag(method: call.method),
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
                      call.url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        color: AppColors.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.edit_outlined,
                size: 17,
                color: AppColors.mutedText(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MethodTag extends StatelessWidget {
  const _MethodTag({required this.method});

  final PlatformApiMethod method;

  @override
  Widget build(BuildContext context) {
    final post = method == PlatformApiMethod.post;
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

class _ResetButton extends StatelessWidget {
  const _ResetButton({required this.onPressed, required this.label});

  final VoidCallback? onPressed;
  final String label;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.restart_alt_rounded, size: 17),
      label: Text(label),
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.error,
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}
