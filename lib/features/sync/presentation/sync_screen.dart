import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:koyze/l10n/app_strings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../../cloud/presentation/cloud_provider.dart';
import '../../cloud/domain/cloud_api_client.dart';
import '../../settings/presentation/settings_section_card.dart';
import 'cloud_sync_provider.dart';
import '../../../core/widgets/auto_text_input.dart';
import '../../../core/widgets/fx_icon_button.dart';
import '../../../core/widgets/koyze_sheet.dart';
import '../../../core/widgets/loading_widget.dart';
import 'package:koyze/core/widgets/koyze_modal.dart';

/// 同步页：对接 workers 云端（账号 + 歌单），不再强制首次启动登录。
class SyncScreen extends ConsumerStatefulWidget {
  const SyncScreen({super.key});

  @override
  ConsumerState<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends ConsumerState<SyncScreen> {
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _userFocus = FocusNode();
  final _passFocus = FocusNode();
  bool _isLoginMode = true;
  bool _obscurePass = true;
  bool _busy = false;
  String? _message;
  bool _messageIsError = false;

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    _userFocus.dispose();
    _passFocus.dispose();
    super.dispose();
  }

  CloudApiClient get _api => ref.read(cloudApiProvider);

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(cloudSessionProvider);
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: KoyzePageAppBar(title: S.of(context).syncTitle),
      extendBodyBehindAppBar: true,
      body: ShellContentFrame(
        child: ListView(
          padding: koyzeAppBarContentPadding(
            context,
            extra: 12,
            bottom: 32 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            _card(
              child: Column(
                children: [
                  ListTile(
                    leading: const SettingsRowIconBadge(
                      icon: Icons.dns_outlined,
                    ),
                    title: Text(
                      S.of(context).workersServer,
                      style: TextStyle(
                        color: AppColors.onScaffold(context),
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      session.baseUrl ?? S.of(context).workersUnset,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: session.baseUrl != null
                            ? AppColors.mutedText(context)
                            : AppColors.error,
                        fontSize: 12,
                      ),
                    ),
                    trailing: Icon(
                      Icons.edit_outlined,
                      color: AppColors.mutedText(context),
                      size: 18,
                    ),
                    onTap: _editServerUrl,
                  ),
                  Divider(
                    height: 1,
                    thickness: 0.6,
                    indent: 58,
                    endIndent: 16,
                    color: AppColors.hairline(context),
                  ),
                  ListTile(
                    leading: SettingsRowIconBadge(
                      icon: session.loggedIn
                          ? Icons.cloud_done_rounded
                          : Icons.cloud_off_rounded,
                      tone: session.loggedIn
                          ? AppColors.success
                          : AppColors.mutedText(context),
                    ),
                    title: Text(
                      session.loggedIn
                          ? S.of(context).loggedInAs(session.username ?? '')
                          : S.of(context).notLoggedIn,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.onScaffold(context),
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      session.loggedIn
                          ? S.of(context).roleLine(session.role ?? 'user')
                          : S.of(context).loginToSync,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.mutedText(context),
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_message != null) ...[
              const SizedBox(height: 10),
              GlassSurface(
                style: AppGlassStyle.regular,
                solidBehind: true,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: (_messageIsError
                          ? AppColors.error
                          : AppColors.accentOf(context))
                      .withValues(alpha: 0.32),
                  width: 0.8,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        _messageIsError
                            ? Icons.error_outline_rounded
                            : Icons.info_outline_rounded,
                        size: 16,
                        color: _messageIsError
                            ? AppColors.error
                            : AppColors.accentTextOf(context),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _message!,
                        style: TextStyle(
                          color: _messageIsError
                              ? AppColors.error
                              : AppColors.onScaffold(context),
                          fontSize: 12.5,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (ref.watch(cloudSyncProvider).phase ==
                CloudSyncPhase.syncing) ...[
              const SizedBox(height: 12),
              GlassSurface(
                style: AppGlassStyle.regular,
                solidBehind: true,
                borderRadius: BorderRadius.circular(16),
                border: Border.fromBorderSide(
                  AppGlass.hairline(context, emphasized: false),
                ),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: AppLoadingIndicator(strokeWidth: 2.2),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            ref.watch(cloudSyncProvider).message ??
                                S.of(context).syncing,
                            style: TextStyle(
                              color: AppColors.onScaffold(context),
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        minHeight: 4,
                        backgroundColor: AppColors.fill2(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (!session.loggedIn) _buildAuth(),
            if (session.loggedIn) ...[
              _buildLoggedInActions(session),
              if (session.role == 'admin') ...[
                const SizedBox(height: 16),
                _buildAdminSection(),
              ],
            ],
            const SizedBox(height: 20),
            if (session.loggedIn) ...[
              _buildLogout(),
              const SizedBox(height: 16),
            ],
            _buildScope(),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                S.of(context).syncExplainer,
                style: TextStyle(
                  color: AppColors.mutedText(context),
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card({required Widget child}) {
    return GlassSurface(
      style: AppGlassStyle.regular,
      solidBehind: true,
      borderRadius: BorderRadius.circular(18),
      border: Border.fromBorderSide(
        AppGlass.hairline(context, emphasized: false),
      ),
      child: child,
    );
  }

  /// 同步范围说明。
  ///
  /// 用户最关心的是「我在 A 设备上改的东西 B 设备会不会跟着变」。清单来自
  /// `kSyncableSettings` / `kLocalOnlySettingKeys`，所以新增设置项时这里不用
  /// 同步维护一份手写文案。
  Widget _buildScope() {
    final s = S.of(context);
    final muted = AppColors.mutedText(context);
    final body = TextStyle(color: AppColors.secondaryText(context), fontSize: 12);

    Widget row(IconData icon, String text, Color color) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, size: 13, color: color),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: body)),
          ],
        ),
      );
    }

    return _card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.syncScopeTitle,
              style: TextStyle(
                color: AppColors.onScaffold(context),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            row(
              Icons.cloud_done_rounded,
              s.syncScopeIncluded,
              AppColors.accentOf(context),
            ),
            row(Icons.smartphone_rounded, s.syncScopeLocalOnly, muted),
          ],
        ),
      ),
    );
  }

  Widget _buildAuth() {
    return _card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 账号图标 + 模式切换（分段控件更贴近系统设置风格）
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.accentOf(context).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.account_circle_rounded,
                    color: AppColors.accentOf(context),
                    size: 26,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: true,
                        label: Text(S.of(context).login),
                        icon: const Icon(Icons.login_rounded, size: 17),
                      ),
                      ButtonSegment(
                        value: false,
                        label: Text(S.of(context).register),
                        icon: const Icon(
                          Icons.person_add_alt_1_rounded,
                          size: 17,
                        ),
                      ),
                    ],
                    selected: {_isLoginMode},
                    onSelectionChanged: (v) {
                      HapticFeedback.selectionClick();
                      setState(() => _isLoginMode = v.first);
                    },
                    style: SegmentedButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      selectedBackgroundColor: AppColors.accentOf(
                        context,
                      ).withValues(alpha: 0.16),
                      selectedForegroundColor: AppColors.accentTextOf(context),
                      foregroundColor: AppColors.secondaryText(context),
                      side: BorderSide(color: AppColors.hairline(context)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _userCtrl,
              focusNode: _userFocus,
              textInputAction: TextInputAction.next,
              onSubmitted: (_) => _passFocus.requestFocus(),
              enableInteractiveSelection: true,
              contextMenuBuilder: (context, state) =>
                  AdaptiveTextSelectionToolbar.editableText(
                    editableTextState: state,
                  ),
              style: TextStyle(color: AppColors.onScaffold(context)),
              decoration: InputDecoration(
                labelText: S.of(context).username,
                prefixIcon: Icon(
                  Icons.person_outline_rounded,
                  color: AppColors.mutedText(context),
                  size: 20,
                ),
                labelStyle: TextStyle(color: AppColors.mutedText(context)),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passCtrl,
              focusNode: _passFocus,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) {
                if (!_busy) _submitAuth();
              },
              obscureText: _obscurePass,
              enableInteractiveSelection: true,
              contextMenuBuilder: (context, state) =>
                  AdaptiveTextSelectionToolbar.editableText(
                    editableTextState: state,
                  ),
              style: TextStyle(color: AppColors.onScaffold(context)),
              decoration: InputDecoration(
                labelText: S.of(context).password,
                prefixIcon: Icon(
                  Icons.lock_outline_rounded,
                  color: AppColors.mutedText(context),
                  size: 20,
                ),
                suffixIcon: FxIconButton(
                  tooltip: _obscurePass
                      ? S.of(context).showPassword
                      : S.of(context).hidePassword,
                  icon: Icon(
                    _obscurePass
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 19,
                    color: AppColors.mutedText(context),
                  ),
                  onPressed: () => setState(() => _obscurePass = !_obscurePass),
                ),
                labelStyle: TextStyle(color: AppColors.mutedText(context)),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _busy ? null : _submitAuth,
              icon: _busy
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: AppLoadingIndicator(
                        strokeWidth: 2,
                        color: AppColors.onAccentOf(context),
                      ),
                    )
                  : Icon(
                      _isLoginMode
                          ? Icons.login_rounded
                          : Icons.person_add_alt_1_rounded,
                      size: 18,
                    ),
              label: Text(
                _busy
                    ? S.of(context).pleaseWait
                    : (_isLoginMode
                          ? S.of(context).login
                          : S.of(context).register),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoggedInActions(CloudSessionState session) {
    final sync = ref.watch(cloudSyncProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KoyzeSectionHeader(
          title: S.of(context).eventSync,
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        ),
        _card(
          child: ListTile(
            leading: const SettingsRowIconBadge(icon: Icons.sync_rounded),
            title: Text(
              S.of(context).syncNow,
              style: TextStyle(
                color: AppColors.onScaffold(context),
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text(
              sync.phase == CloudSyncPhase.syncing
                  ? S.of(context).mergingEvents
                  : S.of(context).syncDoesNotOverwrite,
              style: TextStyle(
                color: AppColors.mutedText(context),
                fontSize: 12,
              ),
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: AppColors.mutedText(context),
            ),
            onTap: _busy ? null : _runSync,
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            sync.message ?? S.of(context).offlineUntilNetwork,
            style: TextStyle(color: AppColors.mutedText(context), fontSize: 12),
          ),
        ),
        if (sync.report case final report?) ...[
          const SizedBox(height: 10),
          _card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    S.of(context).deviceLine(report.deviceId),
                    style: TextStyle(
                      color: AppColors.secondaryText(context),
                      fontSize: 12,
                      fontFeatures: AppText.tabular,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    S.of(context).timeLine(_fmtTimestamp(report.completedAt)),
                    style: TextStyle(
                      color: AppColors.mutedText(context),
                      fontSize: 11.5,
                      fontFeatures: AppText.tabular,
                    ),
                  ),
                  if (report.counts.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final entry in report.counts.entries)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.fill(context),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.fromBorderSide(
                                AppGlass.hairline(context),
                              ),
                            ),
                            child: Text(
                              '${entry.key} ${entry.value}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.onScaffold(context),
                                fontFeatures: AppText.tabular,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  String _fmtTimestamp(DateTime dt) {
    final l = dt.toLocal();
    final y = l.year.toString().padLeft(4, '0');
    final m = l.month.toString().padLeft(2, '0');
    final d = l.day.toString().padLeft(2, '0');
    final h = l.hour.toString().padLeft(2, '0');
    final min = l.minute.toString().padLeft(2, '0');
    final sec = l.second.toString().padLeft(2, '0');
    return '$y-$m-$d $h:$min:$sec';
  }

  Widget _buildLogout() {
    return _card(
      child: ListTile(
        leading: const SettingsRowIconBadge(
          icon: Icons.logout_rounded,
          tone: AppColors.error,
        ),
        title: Text(
          S.of(context).logOut,
          style: const TextStyle(
            color: AppColors.error,
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          S.of(context).logOutHint,
          style: TextStyle(color: AppColors.mutedText(context), fontSize: 12),
        ),
        onTap: _busy
            ? null
            : () async {
                await ref.read(cloudSessionProvider.notifier).logout();
                if (!mounted) return;
                setState(() {
                  _message = S.of(context).loggedOut;
                  _messageIsError = false;
                });
              },
      ),
    );
  }

  Widget _buildAdminSection() {
    return _card(
      child: ListTile(
        leading: const SettingsRowIconBadge(
          icon: Icons.admin_panel_settings_rounded,
        ),
        title: Text(
          S.of(context).userAdmin,
          style: TextStyle(
            color: AppColors.onScaffold(context),
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          S.of(context).userAdminHint,
          style: TextStyle(color: AppColors.mutedText(context), fontSize: 12),
        ),
        trailing: Icon(
          Icons.chevron_right_rounded,
          color: AppColors.mutedText(context),
        ),
        onTap: _openAdminUsers,
      ),
    );
  }

  Future<void> _editServerUrl() async {
    final ctrl = TextEditingController(
      text: ref.read(cloudSessionProvider).baseUrl ?? '',
    );
    final urlFocus = FocusNode();
    final url =
        await showKoyzeDialog<String>(
          context: context,
          builder: (ctx) {
            return KoyzeDialog(
              backgroundColor: AppColors.dialogBg(context),
              title: Text(
                S.of(context).workersAddress,
                style: TextStyle(color: AppColors.onScaffold(context)),
              ),
              content: SingleChildScrollView(
                child: TextField(
                  controller: ctrl,
                  focusNode: urlFocus,
                  keyboardType: desktopSafeKeyboardType(TextInputType.url),
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  enableInteractiveSelection: true,
                  contextMenuBuilder: (context, state) =>
                      AdaptiveTextSelectionToolbar.editableText(
                        editableTextState: state,
                      ),
                  style: TextStyle(color: AppColors.onScaffold(context)),
                  decoration: InputDecoration(
                    hintText: 'https://lx-music-api.xxx.workers.dev',
                    hintStyle: TextStyle(color: AppColors.mutedText(context)),
                  ),
                  onSubmitted: (_) => Navigator.pop(ctx, ctrl.text.trim()),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(S.of(context).cancel),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                  child: Text(S.of(context).save),
                ),
              ],
            );
          },
        ).whenComplete(() {
          ctrl.dispose();
          urlFocus.dispose();
        });
    if (url != null) {
      try {
        await ref.read(cloudSessionProvider.notifier).setBaseUrl(url);
        final alive = await _api.ping();
        if (!mounted) return;
        setState(() {
          _message = alive
              ? S.of(context).serverReachable
              : S.of(context).savedHealthFailed;
          _messageIsError = !alive;
        });
      } on ArgumentError catch (error) {
        if (!mounted) return;
        setState(() {
          _message = error.message?.toString() ?? S.of(context).httpsRequired;
          _messageIsError = true;
        });
      }
    }
  }

  Future<void> _submitAuth() async {
    if ((ref.read(cloudSessionProvider).baseUrl ?? '').isEmpty) {
      setState(() {
        _message = S.of(context).enterServerFirst;
        _messageIsError = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
      _messageIsError = false;
    });
    final user = _userCtrl.text.trim();
    final pass = _passCtrl.text;
    final ok = _isLoginMode
        ? await ref.read(cloudSessionProvider.notifier).login(user, pass)
        : await ref.read(cloudSessionProvider.notifier).register(user, pass);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = ok
          ? S.of(context).loginSucceeded
          : (ref.read(cloudSessionProvider).error ?? S.of(context).failed);
      _messageIsError = !ok;
    });
  }

  Future<void> _runSync() async {
    setState(() {
      _busy = true;
      _message = null;
      _messageIsError = false;
    });
    try {
      await ref.read(cloudSyncProvider.notifier).sync();
      if (!mounted) return;
      final sync = ref.read(cloudSyncProvider);
      setState(() {
        _message = sync.message ?? S.of(context).syncFinished;
        _messageIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = S.of(context).syncFailed(e);
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openAdminUsers() async {
    setState(() => _busy = true);
    try {
      final users = await _api.adminListUsers();
      if (!mounted) return;
      await showKoyzeSheet(
        context: context,
        isScrollControlled: true,
        builder: (ctx) {
          return SafeArea(
            top: false,
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.7,
              child: Column(
                children: [
                  const KoyzeSheetGrabber(),
                  KoyzeSheetTitle(
                    title: S.of(context).userList,
                    onClose: () => Navigator.pop(ctx),
                  ),
                  Expanded(
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: users.length,
                      itemBuilder: (_, i) {
                        final u = users[i];
                        final role = u['role']?.toString() ?? 'user';
                        return ListTile(
                          leading: CircleAvatar(
                            radius: 18,
                            backgroundColor: role == 'admin'
                                ? AppColors.accentOf(
                                    context,
                                  ).withValues(alpha: 0.2)
                                : AppColors.fill(context),
                            child: Icon(
                              role == 'admin'
                                  ? Icons.admin_panel_settings_rounded
                                  : Icons.person_rounded,
                              size: 20,
                              color: role == 'admin'
                                  ? AppColors.accentOf(context)
                                  : AppColors.mutedText(context),
                            ),
                          ),
                          title: Text(
                            '${u['username']}',
                            style: TextStyle(
                              color: AppColors.onScaffold(context),
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            role == 'admin'
                                ? S.of(context).adminUser('${u['id']}')
                                : S.of(context).normalUser('${u['id']}'),
                            style: TextStyle(
                              color: AppColors.mutedText(context),
                              fontSize: 12,
                            ),
                          ),
                          trailing: FxIconButton(
                            tooltip: S
                                .of(context)
                                .deleteUser('${u['username']}'),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: AppColors.error,
                              size: 20,
                            ),
                            onPressed: () async {
                              try {
                                await _api.adminDeleteUser(
                                  int.parse(u['id'].toString()),
                                );
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (!mounted) return;
                                setState(
                                  () => _message = S
                                      .of(context)
                                      .deletedUser('${u['username']}'),
                                );
                              } catch (e) {
                                if (!mounted) return;
                                setState(
                                  () => _message =
                                      '${S.of(context).deleteFailed}: $e',
                                );
                              }
                            },
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                    child: SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () async {
                        final u = TextEditingController();
                        final p = TextEditingController();
                        final userFocus = FocusNode();
                        final passFocus = FocusNode();
                        final credentials =
                            await showKoyzeDialog<List<String>>(
                              context: ctx,
                              builder: (d) {
                                return KoyzeDialog(
                                  backgroundColor: AppColors.dialogBg(context),
                                  title: Text(
                                    S.of(context).newUser,
                                    style: TextStyle(
                                      color: AppColors.onScaffold(context),
                                    ),
                                  ),
                                  content: SingleChildScrollView(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        TextField(
                                          controller: u,
                                          focusNode: userFocus,
                                          textInputAction: TextInputAction.next,
                                          onSubmitted: (_) =>
                                              passFocus.requestFocus(),
                                          style: TextStyle(
                                            color: AppColors.onScaffold(
                                              context,
                                            ),
                                          ),
                                          decoration: InputDecoration(
                                            labelText: S.of(context).username,
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        TextField(
                                          controller: p,
                                          focusNode: passFocus,
                                          textInputAction: TextInputAction.done,
                                          onSubmitted: (_) => Navigator.pop(d, [
                                            u.text.trim(),
                                            p.text,
                                          ]),
                                          obscureText: true,
                                          style: TextStyle(
                                            color: AppColors.onScaffold(
                                              context,
                                            ),
                                          ),
                                          decoration: InputDecoration(
                                            labelText: S.of(context).password,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(d),
                                      child: Text(S.of(context).cancel),
                                    ),
                                    FilledButton(
                                      onPressed: () => Navigator.pop(d, [
                                        u.text.trim(),
                                        p.text,
                                      ]),
                                      child: Text(S.of(context).create),
                                    ),
                                  ],
                                );
                              },
                            ).whenComplete(() {
                              u.dispose();
                              p.dispose();
                              userFocus.dispose();
                              passFocus.dispose();
                            });
                        if (credentials != null) {
                          try {
                            await _api.adminCreateUser(
                              credentials[0],
                              credentials[1],
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (!mounted) return;
                            setState(
                              () => _message = S.of(context).userCreated,
                            );
                          } catch (e) {
                            if (!mounted) return;
                            setState(
                              () => _message =
                                  '${S.of(context).createFailed}: $e',
                            );
                          }
                        }
                      },
                        child: Text(S.of(context).newUser),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = S.of(context).usersLoadFailed(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
