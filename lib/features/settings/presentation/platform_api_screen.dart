import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/music_source/platform/imported_platform_store.dart';
import '../../../core/music_source/platform/platform_api_catalog.dart';
import '../../../core/music_source/platform/platform_api_config.dart';
import '../../../core/music_source/platform/platform_api_import.dart';
import '../../../core/music_source/platform/platform_api_import_source.dart';
import '../../../core/music_source/platform/platform_api_install.dart';
import '../../../core/platform/app_clipboard.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/platform_colors.dart';
import '../../../core/widgets/app_notification.dart';
import '../../../core/widgets/auto_text_input.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_modal.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../core/widgets/koyze_sheet.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../l10n/app_strings.dart';
import '../../search/presentation/search_provider.dart';
import 'imported_platform_provider.dart';
import 'platform_override_provider.dart';
import 'settings_provider.dart';

/// 平台接口一览。
///
/// 四个内置平台把地址、参数、请求头写在各自的 Source 里时，想回答
/// 「酷我榜单是怎么调的」「网易歌词要哪些参数」只能翻代码。这一页把接口
/// 配置直接摊开：按平台切换，逐条展开看请求、示例、参数、请求头、响应字段
/// 与实现备注，并能把单条接口或整份配置复制成 JSON。
///
/// 四个内置平台都能在应用内编辑：名称、方法、地址、参数、请求体、请求头与
/// 超时都能改，改动以补丁形式保存在本地。从文件或链接导入一份 `platform`
/// 为内置 id 的配置则整份替换请求配置——两条入口走同一条安装规则，
/// 响应解析仍走各自的 Source。导入的平台可以整份删除，也可以重新导入来更新。
class PlatformApiScreen extends ConsumerStatefulWidget {
  const PlatformApiScreen({super.key, this.apis});

  /// 测试可以传入固定集合；正常运行时为 null，页面同时展示内置与导入平台。
  final List<PlatformApi>? apis;

  @override
  ConsumerState<PlatformApiScreen> createState() => _PlatformApiScreenState();
}

class _PlatformApiScreenState extends ConsumerState<PlatformApiScreen> {
  String? _selectedId;
  final Set<String> _expanded = <String>{};

  List<PlatformApi> _apisOf(List<ImportedPlatform> imported) {
    final injected = widget.apis;
    if (injected != null) return injected;
    // 应用不内置任何平台，这里只列出用户导入的配置。
    return [for (final item in imported) item.api];
  }

  PlatformApi _currentOf(List<PlatformApi> apis) {
    for (final api in apis) {
      if (api.platformId == _selectedId) return api;
    }
    return apis.first;
  }

  static ImportedPlatform? _importedOf(
    List<ImportedPlatform> imported,
    String platformId,
  ) {
    for (final item in imported) {
      if (item.id == platformId) return item;
    }
    return null;
  }

  Future<void> _copy(String text) async {
    await setClipboardText(text);
    if (!mounted) return;
    showAppNotification(
      S.of(context).platformApiCopied,
      type: AppNotificationType.success,
    );
  }

  /// 一份配置可以只带一个平台，也可以带一包平台。
  Future<PlatformApiInstallBundle> _install(
    String json, {
    required String source,
    String origin = '',
    String? expectedPlatformId,
  }) {
    return installPlatformApisJson(
      json,
      importedStore: ref.read(importedPlatformStoreProvider),
      overrideStore: ref.read(platformApiOverrideStoreProvider),
      source: source,
      origin: origin,
      expectedPlatformId: expectedPlatformId,
    );
  }

  void _afterInstall(PlatformApiInstallBundle bundle) {
    final s = S.of(context);
    // 安装流程直接写注册表，这里把两份状态同步给界面与搜索服务。
    ref.read(importedPlatformsProvider.notifier).reload();
    ref.read(platformApiOverridesProvider.notifier).reload();
    setState(() {
      _selectedId = bundle.last.platformId;
      _expanded.clear();
    });
    if (!bundle.isSingle) {
      // 一包装了多个平台：列出数量，别只报最后一个名字。
      showAppNotification(
        s.platformApiImportMany(bundle.count),
        type: AppNotificationType.success,
      );
      return;
    }
    final result = bundle.items.single;
    showAppNotification(
      result.replacedBuiltIn
          ? s.platformApiImportReplaced(result.name)
          : result.replaced
          ? s.platformApiImportUpdated(result.name)
          : s.platformApiImportOk(result.name),
      type: AppNotificationType.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final imported = widget.apis == null
        ? ref.watch(importedPlatformsProvider)
        : const <ImportedPlatform>[];
    final apis = _apisOf(imported);
    if (apis.isEmpty) {
      // 零内置：用户还没导入任何平台配置。给出空状态和导入入口。
      return Scaffold(
        backgroundColor: AppColors.scaffold(context),
        appBar: KoyzePageAppBar(title: s.platformApis),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.extension_off_outlined, size: 48),
                const SizedBox(height: 16),
                Text(
                  s.en ? 'No platform imported' : '还没有导入平台',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  s.en
                      ? 'Import a platform API configuration to search and browse charts. One file can bundle several platforms.'
                      : '导入平台接口配置后即可搜索与查看榜单，一份配置可带多个平台。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
                if (widget.apis == null) ...[
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _showImportSheet,
                    icon: const Icon(Icons.add_rounded),
                    label: Text(s.platformApiImport),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }
    final api = _currentOf(apis);
    final importedEntry = _importedOf(imported, api.platformId);
    // 平台全部来自导入配置：每个平台都能用文件或链接重新导入同 id 的配置。
    final editable = widget.apis == null && importedEntry != null;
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
          if (editable)
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: s.platformApiEdit,
              onPressed: () =>
                  context.push('/platform-apis/edit?id=${api.platformId}'),
            ),
          if (widget.apis == null)
            IconButton(
              icon: const Icon(Icons.add_rounded),
              tooltip: s.platformApiImport,
              onPressed: _showImportSheet,
            ),
          if (importedEntry != null)
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded),
              tooltip: s.platformApiDelete,
              onPressed: () => _confirmDelete(importedEntry),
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
            _PlatformChips(
              apis: apis,
              selected: apis.indexOf(api),
              onSelected: (index) => setState(() {
                _selectedId = apis[index].platformId;
                _expanded.clear();
              }),
            ),
            const SizedBox(height: 14),
            _PlatformSummary(
              api: api,
              imported: importedEntry,
              modified: false,
              replaced: false,
              // 导入平台可用文件或链接整份换掉自己的接口。
              onReplace: editable ? () => _showImportSheet(target: api) : null,
            ),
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

  // ---------------------------------------------------------------------------
  // 导入与删除
  // ---------------------------------------------------------------------------

  /// [target] 非空时是「换掉这个内置平台的 API」：入口文案、标题与校验都
  /// 收窄到这个平台，选到别的平台的配置会直接拒绝。
  void _showImportSheet({PlatformApi? target}) {
    final s = S.of(context);
    final scoped = target != null;
    showKoyzeSheet<void>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        scoped
                            ? s.platformApiReplaceTitle(target.name)
                            : s.platformApiImport,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: AppColors.onScaffold(sheetContext),
                        ),
                      ),
                      if (!scoped) ...[
                        const SizedBox(height: 4),
                        Text(
                          s.platformApiImportBundleHint,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                _ImportOption(
                  icon: Icons.file_open_rounded,
                  title: scoped
                      ? s.platformApiReplaceFromFile
                      : s.platformApiImportFile,
                  subtitle: scoped
                      ? s.platformApiReplaceHint(target.shortName)
                      : s.platformApiImportFileHint,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _pickFile(expectedPlatformId: target?.platformId);
                  },
                ),
                const SizedBox(height: 8),
                _ImportOption(
                  icon: Icons.link_rounded,
                  title: scoped
                      ? s.platformApiReplaceFromLink
                      : s.platformApiImportLink,
                  subtitle: scoped
                      ? s.platformApiReplaceHint(target.shortName)
                      : s.platformApiImportLinkHint,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _showLinkDialog(
                      expectedPlatformId: target?.platformId,
                      title: scoped ? s.platformApiReplaceFromLink : null,
                      hint: scoped
                          ? s.platformApiReplaceHint(target.shortName)
                          : null,
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickFile({String? expectedPlatformId}) async {
    final s = S.of(context);
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      final json = await _readJsonFile(file);
      final outcome = await _install(
        json,
        source: 'file',
        origin: file.name,
        expectedPlatformId: expectedPlatformId,
      );
      if (!mounted) return;
      _afterInstall(outcome);
    } catch (error) {
      if (!mounted) return;
      showAppNotification(
        s.platformApiImportFailed(_reasonOf(error)),
        type: AppNotificationType.error,
      );
    }
  }

  static Future<String> _readJsonFile(PlatformFile file) async {
    var bytes = file.bytes;
    if (bytes == null && file.path != null && file.path!.isNotEmpty) {
      bytes = await File(file.path!).readAsBytes();
    }
    if (bytes == null) {
      throw const PlatformApiImportException('读不到文件内容。');
    }
    if (bytes.length > maxPlatformImportBytes) {
      throw const PlatformApiImportException('文件超过 512 KiB，拒绝导入。');
    }
    // 去掉 UTF-8 BOM：带 BOM 的 JSON 在某些解码器上会连第一个键都读不出来。
    final start =
        bytes.length >= 3 &&
            bytes[0] == 0xEF &&
            bytes[1] == 0xBB &&
            bytes[2] == 0xBF
        ? 3
        : 0;
    return utf8.decode(bytes.sublist(start), allowMalformed: false);
  }

  void _showLinkDialog({
    String? expectedPlatformId,
    String? title,
    String? hint,
  }) {
    final s = S.of(context);
    final controller = TextEditingController();
    var loading = false;
    var keyboardRequested = false;
    final focus = FocusNode();

    showKoyzeDialog<void>(
      context: context,
      builder: (dialogContext) {
        if (!keyboardRequested) {
          keyboardRequested = true;
          requestTextInput(focus);
        }
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            Future<void> submit() async {
              final url = controller.text.trim();
              final uri = Uri.tryParse(url);
              if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
                showAppNotification(
                  s.platformApiImportLinkInvalid,
                  type: AppNotificationType.error,
                );
                return;
              }
              setDialogState(() => loading = true);
              try {
                final json = await ref
                    .read(platformApiImportSourceProvider)
                    .fetch(url);
                if (!dialogContext.mounted || !mounted) return;
                final outcome = await _install(
                  json,
                  source: 'link',
                  origin: uri.host,
                  expectedPlatformId: expectedPlatformId,
                );
                if (!dialogContext.mounted || !mounted) return;
                if (ModalRoute.of(dialogContext)?.isCurrent != true) return;
                focus.unfocus();
                Navigator.pop(dialogContext);
                _afterInstall(outcome);
              } catch (error) {
                if (!dialogContext.mounted) return;
                setDialogState(() => loading = false);
                showAppNotification(
                  s.platformApiImportFailed(_reasonOf(error)),
                  type: AppNotificationType.error,
                );
              }
            }

            return KoyzeDialog(
              backgroundColor: AppColors.dialogBg(dialogContext),
              title: Text(
                title ?? s.platformApiImportLink,
                style: TextStyle(color: AppColors.onScaffold(dialogContext)),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hint ?? s.platformApiImportLinkHint,
                    style: TextStyle(
                      color: AppColors.mutedText(dialogContext),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    focusNode: focus,
                    keyboardType: desktopSafeKeyboardType(TextInputType.url),
                    textInputAction: TextInputAction.done,
                    autocorrect: false,
                    onSubmitted: (_) => loading ? null : submit(),
                    style: TextStyle(
                      color: AppColors.onScaffold(dialogContext),
                    ),
                    decoration: InputDecoration(
                      hintText: 'https://...',
                      hintStyle: TextStyle(
                        color: AppColors.mutedText(dialogContext),
                      ),
                      filled: true,
                      fillColor: AppColors.fill2(dialogContext),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                  ),
                  if (loading) ...[
                    const SizedBox(height: 16),
                    Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: AppLoadingIndicator(
                          strokeWidth: 2,
                          color: AppColors.accentOf(dialogContext),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: loading
                      ? null
                      : () => Navigator.pop(dialogContext),
                  child: Text(
                    s.cancel,
                    style: TextStyle(color: AppColors.mutedText(dialogContext)),
                  ),
                ),
                TextButton(
                  onPressed: loading
                      ? null
                      : () async {
                          final clipboard = await readClipboard();
                          if (!dialogContext.mounted) return;
                          if (clipboard.status == ClipboardReadStatus.denied) {
                            showAppNotification(
                              s.clipboardPermissionDenied,
                              type: AppNotificationType.error,
                            );
                            return;
                          }
                          final url = clipboard.text?.trim() ?? '';
                          if (url.isEmpty) {
                            showAppNotification(
                              s.clipboardEmpty,
                              type: AppNotificationType.error,
                            );
                            return;
                          }
                          controller.text = url;
                        },
                  child: Text(
                    s.clipboard,
                    style: TextStyle(color: AppColors.accentOf(dialogContext)),
                  ),
                ),
                TextButton(
                  onPressed: loading ? null : submit,
                  child: Text(
                    title == null ? s.importAction : s.platformApiReplaceAction,
                    style: TextStyle(color: AppColors.accentOf(dialogContext)),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _confirmDelete(ImportedPlatform entry) async {
    final s = S.of(context);
    final confirmed = await showKoyzeDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.platformApiDelete),
        content: Text(s.platformApiDeleteConfirm(entry.api.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(s.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              s.delete,
              style: TextStyle(
                color: Theme.of(dialogContext).colorScheme.error,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(importedPlatformsProvider.notifier).remove(entry.id);
      if (!mounted) return;
      // 被删掉的平台可能正占着「默认搜索平台」或当前搜索来源。留着这个 id
      // 会让下次搜索打到一个不存在的源，这里一并退回全网/QQ。
      if (ref.read(defaultSearchPlatformProvider) == entry.id) {
        await ref
            .read(defaultSearchPlatformProvider.notifier)
            .setPlatform('tx');
      }
      if (ref.read(selectedSourceIdProvider) == entry.id) {
        ref.read(selectedSourceIdProvider.notifier).state = 'all';
      }
      if (!mounted) return;
      setState(() {
        _selectedId = null;
        _expanded.clear();
      });
      showAppNotification(
        s.platformApiDeleteDone(entry.api.name),
        type: AppNotificationType.success,
      );
    } catch (error) {
      if (!mounted) return;
      showAppNotification(
        s.platformApiDeleteFailed(_reasonOf(error)),
        type: AppNotificationType.error,
      );
    }
  }

  static String _reasonOf(Object error) {
    if (error is PlatformApiImportException) return error.message;
    if (error is PlatformApiRemoteImportException) return error.message;
    if (error is FormatException) return '文件不是有效的 UTF-8 文本。';
    return '$error';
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

/// 把后续步骤写成「GET /lyric?songid={songId} → POST /detail」这样一行。
String _chainSummary(PlatformApiCall call) {
  final steps = <String>[];
  var step = call.then;
  while (step != null) {
    final method = step.method == PlatformApiMethod.post ? 'POST' : 'GET';
    steps.add('$method ${step.url}');
    step = step.then;
  }
  return steps.join('  →  ');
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
  const _PlatformSummary({
    required this.api,
    this.imported,
    this.modified = false,
    this.replaced = false,
    this.onReplace,
  });

  final PlatformApi api;
  final ImportedPlatform? imported;
  final bool modified;
  final bool replaced;

  /// 内置平台才有：用文件或链接整份换掉这个平台的接口。
  final VoidCallback? onReplace;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final origin = imported?.origin.trim() ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            api.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.onScaffold(context),
                            ),
                          ),
                        ),
                        if (imported != null) ...[
                          const SizedBox(width: 8),
                          _ImportedBadge(label: s.platformApiImported),
                        ],
                        if (replaced) ...[
                          const SizedBox(width: 8),
                          _ImportedBadge(label: s.platformApiEditReplaced),
                        ] else if (modified) ...[
                          const SizedBox(width: 8),
                          _ImportedBadge(label: s.platformApiEditModified),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${api.baseUrl} · ${s.platformApiCallsCount(api.calls.length)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontFamily: 'monospace',
                        color: AppColors.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
              if (onReplace != null) ...[
                const SizedBox(width: 8),
                _ReplaceButton(
                  label: s.platformApiReplace,
                  onPressed: onReplace!,
                ),
              ],
            ],
          ),
          if (origin.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              s.platformApiImportedFrom(origin),
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.mutedText(context),
              ),
            ),
          ],
          if (api.notes.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final note in api.notes) _BulletLine(note),
          ],
        ],
      ),
    );
  }
}

class _ImportedBadge extends StatelessWidget {
  const _ImportedBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: accent,
        ),
      ),
    );
  }
}

class _ReplaceButton extends StatelessWidget {
  const _ReplaceButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return TextButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.swap_horiz_rounded, size: 15),
      label: Text(label),
      style: TextButton.styleFrom(
        foregroundColor: accent,
        backgroundColor: accent.withValues(alpha: 0.08),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }
}

class _ImportOption extends StatelessWidget {
  const _ImportOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 20, color: AppColors.accentOf(context)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.onScaffold(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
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
          if (call.chainLength > 1) ...[
            const SizedBox(height: 8),
            _LabelValue(
              label: '后续步骤',
              value: _chainSummary(call),
              monospace: true,
            ),
          ],
          if (call.sign != null) ...[
            const SizedBox(height: 8),
            _LabelValue(
              label: '签名',
              value:
                  '${call.sign!.algorithm.apiName} → '
                  '${call.sign!.target.name}.${call.sign!.field}',
              monospace: true,
            ),
          ],
          if (call.textDecode != PlatformApiTextDecode.none) ...[
            const SizedBox(height: 8),
            _LabelValue(
              label: '文本解码',
              value: call.textDecode.name,
              monospace: true,
            ),
          ],
          if (call.extract.isNotEmpty) ...[
            const SizedBox(height: 8),
            _LabelValue(
              label: '上游取值',
              value: call.extract.entries
                  .map((entry) => '${entry.key} = ${entry.value}')
                  .join('，'),
              monospace: true,
            ),
          ],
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
