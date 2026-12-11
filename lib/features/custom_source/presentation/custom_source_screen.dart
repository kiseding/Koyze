import 'package:koyze/l10n/app_strings.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import '../../../core/io/bounded_input.dart';
import '../../../core/logging/app_log.dart';
import '../../../core/platform/app_clipboard.dart';
import '../../../core/platform/save_file_target.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_notification.dart';
import '../../../core/widgets/empty_widget.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_menu.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../core/widgets/auto_text_input.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../../settings/presentation/settings_section_card.dart';
import '../domain/custom_source.dart';
import '../domain/custom_source_export.dart';
import '../domain/custom_source_service.dart';
import '../domain/custom_source_file_import.dart';
import '../domain/source_script_validation.dart';
import 'custom_source_provider.dart';
import '../../source_check/presentation/source_check_strip.dart';
import '../../../core/widgets/fx_icon_button.dart';
import '../../../core/widgets/fx_switch.dart';
import '../../../core/widgets/loading_widget.dart';
import 'package:koyze/core/widgets/koyze_modal.dart';

class CustomSourceScreen extends ConsumerStatefulWidget {
  const CustomSourceScreen({super.key});

  @override
  ConsumerState<CustomSourceScreen> createState() => _CustomSourceScreenState();
}

class _CustomSourceScreenState extends ConsumerState<CustomSourceScreen> {
  final Set<String> _initializingSources = {};
  final Set<String> _updatingSources = {};

  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(customSourcesProvider);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: KoyzePageAppBar(
        title: S.of(context).customSourcesTitle,
        // 标题贴着返回键左对齐，与平台接口页一致。
        centerTitle: false,
        actions: [
          FxIconButton(
            icon: Icon(
              Icons.cloud_download_rounded,
              color: AppColors.onScaffold(context),
            ),
            tooltip: S.of(context).importFromLink,
            onPressed: () => _showUrlImportDialog(context, ref),
          ),
          KoyzePopupMenuButton<String>(
            tooltip: S.of(context).addCustomSource,
            icon: Icon(
              Icons.add_rounded,
              color: AppColors.onScaffold(context),
            ),
            color: AppColors.card(context),
            onSelected: (value) {
              if (value == 'file') _pickAndImportFile(context, ref);
              if (value == 'paste') _showImportDialog(context, ref);
              if (value == 'manual') _showAddDialog(context, ref);
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'file',
                child: Row(
                  children: [
                    Icon(
                      Icons.file_open_rounded,
                      size: 18,
                      color: AppColors.secondaryText(context),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      S.of(context).importLocalScript,
                      style: TextStyle(color: AppColors.onScaffold(context)),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'paste',
                child: Row(
                  children: [
                    Icon(
                      Icons.content_paste_rounded,
                      size: 18,
                      color: AppColors.secondaryText(context),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      S.of(context).pasteScript,
                      style: TextStyle(color: AppColors.onScaffold(context)),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'manual',
                child: Row(
                  children: [
                    Icon(
                      Icons.edit_note_rounded,
                      size: 18,
                      color: AppColors.secondaryText(context),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      S.of(context).addManually,
                      style: TextStyle(color: AppColors.onScaffold(context)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      extendBodyBehindAppBar: true,
      body: sources.isEmpty
          ? KoyzeAppBarBody(
              child: EmptyWidget(
                icon: Icons.code_rounded,
                message: S.of(context).noCustomSources,
                subtitle: S.of(context).addCustomSourceHint,
                actionText: S.of(context).importFromLink,
                onAction: () => _showUrlImportDialog(context, ref),
              ),
            )
          : ShellContentFrame(
              child: ListView.builder(
                padding: koyzeAppBarContentPadding(
                  context,
                  extra: 8,
                  bottom: 24 + MediaQuery.paddingOf(context).bottom,
                ),
                itemCount: sources.length,
                itemBuilder: (context, index) {
                  final source = sources[index];
                  return _buildSourceItem(context, ref, source);
                },
              ),
            ),
    );
  }

  Widget _buildSourceItem(
    BuildContext context,
    WidgetRef ref,
    CustomSource source,
  ) {
    final metaParts = <String>[
      if (source.version.isNotEmpty) 'v${source.version}',
      if (source.author.trim().isNotEmpty) source.author.trim(),
    ];
    final accentText = AppColors.accentTextOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassSurface(
        style: AppGlassStyle.regular,
        solidBehind: true,
        borderRadius: BorderRadius.circular(AppSpace.cardRadius),
        border: Border.fromBorderSide(
          AppGlass.hairline(context, emphasized: source.isEnabled),
        ),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SettingsRowIconBadge(
                  icon: Icons.extension_rounded,
                  tone: source.isEnabled
                      ? AppColors.accentOf(context)
                      : AppColors.mutedText(context),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        source.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.cardTitle(AppColors.onScaffold(context)),
                      ),
                      if (metaParts.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          metaParts.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.mutedText(context),
                            fontSize: 12,
                            fontFeatures: AppText.tabular,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (_initializingSources.contains(source.id))
                  const SizedBox(
                    width: 59,
                    height: 32,
                    child: Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: AppLoadingIndicator(strokeWidth: 2),
                      ),
                    ),
                  )
                else
                  FxSwitch(
                    value: source.isEnabled,
                    onChanged: (value) async {
                      setState(() => _initializingSources.add(source.id));
                      bool ok = true;
                      try {
                        ok = await ref
                            .read(customSourcesProvider.notifier)
                            .toggleSource(source.id);
                      } catch (_) {
                        ok = false;
                      } finally {
                        if (mounted) {
                          setState(
                            () => _initializingSources.remove(source.id),
                          );
                        }
                      }
                      if (!ok && context.mounted) {
                        showAppNotification(
                          S.of(context).sourceInitFailed(source.name),
                          type: AppNotificationType.error,
                        );
                      }
                    },
                  ),
              ],
            ),
            if (source.description.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                source.description,
                style: TextStyle(
                  color: AppColors.secondaryText(context),
                  fontSize: 13.5,
                  height: 1.4,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 12),
            SourceCheckStrip(source: source),
            const SizedBox(height: 10),
            Divider(
              height: 1,
              thickness: 0.6,
              color: AppColors.hairline(context),
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 4,
                runSpacing: 4,
                children: [
                  // 只有链接导入的源才记着原链接，也只有它能「更新」。
                  if (source.sourceUrl != null && source.sourceUrl!.isNotEmpty)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: accentText,
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: _updatingSources.contains(source.id)
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: AppLoadingIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.system_update_alt_rounded, size: 16),
                      label: Text(S.of(context).update),
                      onPressed: _updatingSources.contains(source.id)
                          ? null
                          : () => _updateFromLink(context, ref, source),
                    ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.secondaryText(context),
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: Text(S.of(context).edit),
                    onPressed: () => _showEditDialog(context, ref, source),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.secondaryText(context),
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    icon: const Icon(Icons.ios_share_rounded, size: 16),
                    label: Text(S.of(context).export),
                    onPressed: () => _exportSource(context, source),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.error,
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      size: 16,
                      color: AppColors.error,
                    ),
                    label: Text(
                      S.of(context).delete,
                      style: const TextStyle(color: AppColors.error),
                    ),
                    onPressed: () => _showDeleteDialog(context, ref, source),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 链接导入的源：按原链接重新下载脚本并原地更新。
  Future<void> _updateFromLink(
    BuildContext context,
    WidgetRef ref,
    CustomSource source,
  ) async {
    setState(() => _updatingSources.add(source.id));
    bool ok = false;
    try {
      ok = await ref
          .read(customSourcesProvider.notifier)
          .updateSourceFromUrl(source.id);
    } finally {
      if (mounted) {
        setState(() => _updatingSources.remove(source.id));
      }
    }
    if (!context.mounted) return;
    showAppNotification(
      ok
          ? S.of(context).sourceUpdateOk(source.name)
          : S.of(context).sourceUpdateFailed,
      type: ok ? AppNotificationType.success : AppNotificationType.error,
    );
  }

  Future<void> _pickAndImportFile(BuildContext context, WidgetRef ref) async {
    AppLog.instance.record(
      'custom_source.file_picker',
      'file selection started',
    );
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['js'],
        withData: true,
      );

      if (result == null) {
        AppLog.instance.record(
          'custom_source.file_picker',
          'file selection cancelled or returned no result',
          level: AppLogLevel.warning,
        );
        return;
      }
      if (result.files.isEmpty) {
        throw const CustomSourceFileReadException('文件选择器没有返回任何文件。');
      }

      final file = result.files.single;
      AppLog.instance.record(
        'custom_source.file_picker',
        'selected name="${file.name}" declaredBytes=${file.size} '
            'hasPath=${file.path != null} hasBytes=${file.bytes != null} '
            'hasReadStream=${file.readStream != null}',
      );
      final fileContent = await readCustomSourceFileBytes(
        file,
        maximumBytes: CustomSourceService.maximumScriptBytes,
      );
      AppLog.instance.record(
        'custom_source.file_picker',
        'file bytes read source=${fileContent.source} bytes=${fileContent.bytes.length}',
      );

      late final String content;
      try {
        content = decodeCustomSourceScript(fileContent.bytes);
      } on FormatException catch (error, stackTrace) {
        AppLog.instance.record(
          'custom_source.validation',
          'UTF-8 decoding failed: $error',
          level: AppLogLevel.error,
          stackTrace: stackTrace,
        );
        throw const CustomSourceFileReadException(
          '文件不是有效的 UTF-8 文本，无法解析为 JavaScript 脚本。',
        );
      }
      AppLog.instance.record(
        'custom_source.validation',
        'UTF-8 decoded characters=${content.length} '
            'validHeader=${isValidSourceScript(content)}',
      );

      final importResult = await ref
          .read(customSourcesProvider.notifier)
          .importLxMusicScriptWithResult(content);

      if (context.mounted) {
        showAppNotification(
          importResult.success
              ? S.of(context).importScriptOk
              : S.of(context).importScriptFailed(importResult.reason ?? '未知原因'),
          type: importResult.success
              ? AppNotificationType.success
              : AppNotificationType.error,
        );
      }
    } catch (error, stackTrace) {
      AppLog.instance.record(
        'custom_source.file_picker',
        'local file import failed: $error',
        level: AppLogLevel.error,
        stackTrace: stackTrace,
      );
      if (context.mounted) {
        final displayError = error is InputLimitException
            ? '文件超过 ${CustomSourceService.maximumScriptBytes ~/ (1024 * 1024)} MiB 大小限制。'
            : error;
        showAppNotification(
          S.of(context).readFileFailed(displayError),
          type: AppNotificationType.error,
        );
      }
    }
  }

  void _showAddDialog(BuildContext context, WidgetRef ref) {
    final nameController = TextEditingController();
    final descController = TextEditingController();
    final authorController = TextEditingController();
    final scriptController = TextEditingController();
    final nameFocus = FocusNode();
    var keyboardRequested = false;

    showKoyzeDialog(
      context: context,
      builder: (dialogContext) {
        if (!keyboardRequested) {
          keyboardRequested = true;
          requestTextInput(nameFocus);
        }
        return KoyzeDialog(
          backgroundColor: AppColors.dialogBg(dialogContext),
          title: Text(
            S.of(context).addCustomSource,
            style: TextStyle(color: AppColors.onScaffold(dialogContext)),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildTextField(
                  dialogContext,
                  nameController,
                  S.of(context).sourceName,
                  focusNode: nameFocus,
                ),
                const SizedBox(height: 8),
                _buildTextField(
                  dialogContext,
                  descController,
                  S.of(context).descriptionLabel,
                ),
                const SizedBox(height: 8),
                _buildTextField(
                  dialogContext,
                  authorController,
                  S.of(context).author,
                ),
                const SizedBox(height: 8),
                _buildTextField(
                  dialogContext,
                  scriptController,
                  S.of(context).script,
                  maxLines: 10,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                S.of(context).cancel,
                style: TextStyle(color: AppColors.mutedText(dialogContext)),
              ),
            ),
            FilledButton(
              onPressed: () {
                if (nameController.text.isNotEmpty &&
                    scriptController.text.isNotEmpty) {
                  final source = CustomSource(
                    id: DateTime.now().millisecondsSinceEpoch.toString(),
                    name: nameController.text,
                    description: descController.text,
                    version: '1.0.0',
                    author: authorController.text,
                    script: scriptController.text,
                    createdAt: DateTime.now(),
                    updatedAt: DateTime.now(),
                  );
                  ref.read(customSourcesProvider.notifier).addSource(source);
                  Navigator.pop(dialogContext);
                }
              },
              child: Text(S.of(context).add),
            ),
          ],
        );
      },
    ).whenComplete(() {
      nameController.dispose();
      descController.dispose();
      authorController.dispose();
      scriptController.dispose();
      nameFocus.dispose();
    });
  }

  void _showEditDialog(
    BuildContext context,
    WidgetRef ref,
    CustomSource source,
  ) {
    final nameController = TextEditingController(text: source.name);
    final descController = TextEditingController(text: source.description);
    final authorController = TextEditingController(text: source.author);
    final scriptController = TextEditingController(text: source.script);
    final nameFocus = FocusNode();
    var keyboardRequested = false;

    showKoyzeDialog(
      context: context,
      builder: (dialogContext) {
        if (!keyboardRequested) {
          keyboardRequested = true;
          requestTextInput(nameFocus);
        }
        return KoyzeDialog(
          backgroundColor: AppColors.dialogBg(dialogContext),
          title: Text(
            S.of(context).editCustomSource,
            style: TextStyle(color: AppColors.onScaffold(dialogContext)),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildTextField(
                  dialogContext,
                  nameController,
                  S.of(context).sourceName,
                  focusNode: nameFocus,
                ),
                const SizedBox(height: 8),
                _buildTextField(
                  dialogContext,
                  descController,
                  S.of(context).descriptionLabel,
                ),
                const SizedBox(height: 8),
                _buildTextField(
                  dialogContext,
                  authorController,
                  S.of(context).author,
                ),
                const SizedBox(height: 8),
                _buildTextField(
                  dialogContext,
                  scriptController,
                  S.of(context).script,
                  maxLines: 10,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                S.of(context).cancel,
                style: TextStyle(color: AppColors.mutedText(dialogContext)),
              ),
            ),
            FilledButton(
              onPressed: () {
                final updated = source.copyWith(
                  name: nameController.text,
                  description: descController.text,
                  author: authorController.text,
                  script: scriptController.text,
                );
                ref.read(customSourcesProvider.notifier).updateSource(updated);
                Navigator.pop(dialogContext);
              },
              child: Text(S.of(context).save),
            ),
          ],
        );
      },
    ).whenComplete(() {
      nameController.dispose();
      descController.dispose();
      authorController.dispose();
      scriptController.dispose();
      nameFocus.dispose();
    });
  }

  void _showUrlImportDialog(BuildContext context, WidgetRef ref) {
    final pageContext = context;
    final controller = TextEditingController();
    final inputFocus = FocusNode();
    Future<Object?>? routeRemoved;
    var keyboardRequested = false;
    bool isLoading = false;

    showKoyzeDialog(
      context: pageContext,
      barrierDismissible: true,
      builder: (dialogContext) {
        routeRemoved ??= ModalRoute.of(dialogContext)?.completed;
        if (!keyboardRequested) {
          keyboardRequested = true;
          requestTextInput(inputFocus);
        }
        return StatefulBuilder(
          builder: (dialogContext, setState) {
            Future<void> importUrl(String url) async {
              if (url.isEmpty || !url.startsWith('https://')) {
                showAppNotification(
                  S.of(context).httpsLinkRequired,
                  type: AppNotificationType.error,
                );
                return;
              }

              setState(() => isLoading = true);
              final success = await ref.read(importCustomSourceFromUrlProvider)(
                url,
              );
              if (!dialogContext.mounted || !pageContext.mounted) return;
              if (ModalRoute.of(dialogContext)?.isCurrent != true) return;
              inputFocus.unfocus();
              Navigator.pop(dialogContext);
              showAppNotification(
                success ? S.of(context).importOk : S.of(context).importLinkBad,
                type: success
                    ? AppNotificationType.success
                    : AppNotificationType.error,
              );
            }

            return KoyzeDialog(
              backgroundColor: AppColors.dialogBg(dialogContext),
              title: Text(
                S.of(context).importFromLink,
                style: TextStyle(color: AppColors.onScaffold(dialogContext)),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    S.of(context).directDownloadHint,
                    style: TextStyle(
                      color: AppColors.mutedText(dialogContext),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    focusNode: inputFocus,
                    keyboardType: desktopSafeKeyboardType(TextInputType.url),
                    textInputAction: TextInputAction.done,
                    autocorrect: false,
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
                  if (isLoading) ...[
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
                  onPressed: isLoading
                      ? null
                      : () => Navigator.pop(dialogContext),
                  child: Text(
                    S.of(context).cancel,
                    style: TextStyle(color: AppColors.mutedText(dialogContext)),
                  ),
                ),
                TextButton(
                  onPressed: isLoading
                      ? null
                      : () async {
                          final clipboard = await readClipboard();
                          if (!dialogContext.mounted) return;
                          if (clipboard.status == ClipboardReadStatus.denied) {
                            showAppNotification(
                              S.of(context).clipboardPermissionDenied,
                              type: AppNotificationType.error,
                            );
                            return;
                          }
                          final url = clipboard.text?.trim() ?? '';
                          if (url.isEmpty) {
                            showAppNotification(
                              S.of(context).clipboardEmpty,
                              type: AppNotificationType.error,
                            );
                            return;
                          }
                          controller.text = url;
                          await importUrl(url);
                        },
                  child: Text(S.of(context).clipboard),
                ),
                FilledButton(
                  onPressed: isLoading
                      ? null
                      : () => importUrl(controller.text.trim()),
                  child: Text(S.of(context).importAction),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(() async {
      // The closing route still owns the TextField during its exit animation.
      await routeRemoved;
      controller.dispose();
      inputFocus.dispose();
    });
  }

  void _showImportDialog(BuildContext context, WidgetRef ref) {
    final pageContext = context;
    final controller = TextEditingController();
    final inputFocus = FocusNode();
    var keyboardRequested = false;
    bool isLoading = false;

    showKoyzeDialog(
      context: pageContext,
      barrierDismissible: true,
      builder: (dialogContext) {
        if (!keyboardRequested) {
          keyboardRequested = true;
          requestTextInput(inputFocus);
        }
        return StatefulBuilder(
          builder: (dialogContext, setState) => KoyzeDialog(
            backgroundColor: AppColors.dialogBg(dialogContext),
            title: Text(
              S.of(context).importCustomSource,
              style: TextStyle(color: AppColors.onScaffold(dialogContext)),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  S.of(context).lxScriptHint,
                  style: TextStyle(
                    color: AppColors.mutedText(dialogContext),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: controller,
                  focusNode: inputFocus,
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  style: TextStyle(
                    color: AppColors.onScaffold(dialogContext),
                    fontFamily: 'monospace',
                  ),
                  maxLines: 10,
                  decoration: InputDecoration(
                    hintText: S.of(context).pasteScriptHint,
                    hintStyle: TextStyle(
                      color: AppColors.mutedText(dialogContext),
                    ),
                    filled: true,
                    fillColor: AppColors.fill2(dialogContext),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                if (isLoading) ...[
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
                onPressed: isLoading
                    ? null
                    : () => Navigator.pop(dialogContext),
                child: Text(
                  S.of(context).cancel,
                  style: TextStyle(color: AppColors.mutedText(dialogContext)),
                ),
              ),
              FilledButton(
                onPressed: isLoading
                    ? null
                    : () async {
                        final text = controller.text.trim();
                        setState(() => isLoading = true);
                        bool success = false;

                        if (isValidSourceScript(text)) {
                          success = await ref
                              .read(customSourcesProvider.notifier)
                              .importLxMusicScript(text);
                        } else {
                          success = await ref
                              .read(customSourcesProvider.notifier)
                              .importSource(text);
                        }

                        if (!dialogContext.mounted || !pageContext.mounted) {
                          return;
                        }
                        setState(() => isLoading = false);
                        Navigator.pop(dialogContext);
                        showAppNotification(
                          success
                              ? S.of(context).importOk
                              : S.of(context).importFormatBad,
                          type: success
                              ? AppNotificationType.success
                              : AppNotificationType.error,
                        );
                      },
                child: Text(S.of(context).importAction),
              ),
            ],
          ),
        );
      },
    ).whenComplete(() {
      controller.dispose();
      inputFocus.dispose();
    });
  }

  /// 把音源导出成 JSON 文件。
  ///
  /// 之前只是把 JSON 打在弹窗里让用户自己选中复制——手机上没有文本选择框的
  /// 情况下连复制都做不到，更没法发给别人。导出的文件可以直接用「导入」
  /// 再读回来（`CustomSourceService.importSource` 接受同一份结构）。
  Future<void> _exportSource(BuildContext context, CustomSource source) async {
    try {
      final export = buildSourceExport(source);
      final bytes = Uint8List.fromList(export.bytes);
      final savedPath = await FilePicker.saveFile(
        dialogTitle: S.of(context).exportCustomSource,
        fileName: export.fileName,
        type: FileType.custom,
        allowedExtensions: const ['json'],
        // 移动端（含鸿蒙）的 saveFile 由原生侧落盘，字节必须一起传；
        // 桌面端只返回路径，内容要自己写。判据见 save_file_target.dart。
        bytes: saveFileNeedsBytes ? bytes : null,
      );
      if (savedPath == null) return;
      if (callerWritesSavedFile) {
        await File(savedPath).writeAsBytes(bytes);
      }
      if (!context.mounted) return;
      showAppNotification(
        S.of(context).sourceExported(export.fileName),
        type: AppNotificationType.success,
      );
    } catch (error) {
      if (!context.mounted) return;
      showAppNotification(
        S.of(context).sourceExportFailed('$error'),
        type: AppNotificationType.error,
      );
    }
  }

  void _showDeleteDialog(
    BuildContext context,
    WidgetRef ref,
    CustomSource source,
  ) {
    showKoyzeDialog(
      context: context,
      builder: (context) => KoyzeDialog(
        backgroundColor: AppColors.dialogBg(context),
        title: Text(
          S.of(context).deleteCustomSource,
          style: TextStyle(color: AppColors.onScaffold(context)),
        ),
        content: Text(
          S.of(context).deleteSourceConfirm(source.name),
          style: TextStyle(color: AppColors.secondaryText(context)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              S.of(context).cancel,
              style: TextStyle(color: AppColors.mutedText(context)),
            ),
          ),
          FilledButton(
            onPressed: () {
              ref.read(customSourcesProvider.notifier).deleteSource(source.id);
              Navigator.pop(context);
            },
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(S.of(context).delete),
          ),
        ],
      ),
    );
  }

  Widget _buildTextField(
    BuildContext context,
    TextEditingController controller,
    String label, {
    int maxLines = 1,
    FocusNode? focusNode,
  }) {
    // 这里刻意不开 autofocus：焦点统一由 requestTextInput 在首帧后请求，
    // 两处同时抢焦点会在真机上和 IME 的打开/关闭撞在一起。
    return TextField(
      controller: controller,
      focusNode: focusNode,
      style: TextStyle(color: AppColors.onScaffold(context)),
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: AppColors.mutedText(context)),
        filled: true,
        fillColor: AppColors.fill2(context),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
