import 'package:flutter/material.dart';
import 'package:koyze/l10n/app_strings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_notification.dart';
import '../../../core/widgets/empty_widget.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../core/widgets/favorite_button.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../../../core/widgets/song_artwork.dart';
import '../../ai/presentation/ai_provider.dart';
import '../../player/presentation/player_provider.dart';
import '../domain/recommendation_tuning.dart';
import 'recommendation_provider.dart';
import '../../../core/widgets/adaptive_song_list.dart';
import '../../../core/widgets/fx_icon_button.dart';
import '../../../core/widgets/loading_widget.dart';

const Color kRecommendColor = Color(0xFFFF8F1F);
const Color _kRecommendColorLight = Color(0xFFC86400);

class RecommendationScreen extends ConsumerStatefulWidget {
  const RecommendationScreen({super.key});

  @override
  ConsumerState<RecommendationScreen> createState() =>
      _RecommendationScreenState();
}

class _RecommendationScreenState extends ConsumerState<RecommendationScreen> {
  @override
  void initState() {
    super.initState();
    // 进来就问一句：歌单或收藏在上次见面之后变过的话，立刻重算，不再
    // 等 12 小时 TTL 或下一次冷启动。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(recommendationProvider.notifier).refreshIfStale(urgent: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final recommendationsAsync = ref.watch(recommendationProvider);
    final tuning = ref.watch(recommendationTuningProvider);
    final aiConfig = ref.watch(aiConfigProvider);
    final aiApiKey = ref.watch(aiApiKeyProvider);
    final aiReady =
        aiConfig.validate() == null &&
        aiApiKey.valueOrNull?.trim().isNotEmpty == true;
    final playProvider = ref.read(playerServiceProvider);

    return Scaffold(
      backgroundColor: AppColors.scaffold(context),
      appBar: KoyzePageAppBar(
        // 调校提示条挂在 AppBar 的 bottom 上，而不是塞进 body 的 Column。
        //
        // 这一条决定标题栏的磨砂看不看得见：`extendBodyBehindAppBar` 打开时，
        // Scaffold 把「AppBar 总高（含 bottom）」并进 body 的
        // `MediaQuery.padding.top`，[koyzeAppBarExtent] 读的就是它。挂在
        // bottom 上，这个高度自动含进提示条；挂在 body 里，body 就得自己
        // 让出这段，列表视口被压到栏下沿，内容永远钻不到栏背后——
        // 模糊一层纯色底和什么都不做逐像素相同，栏看起来就是「没虚化」。
        bottom: tuning.isEmpty
            ? null
            : PreferredSize(
                preferredSize: Size.fromHeight(_tuningBarHeight(context)),
                child: _tuningBar(context, ref, tuning),
              ),
        title: S.of(context).forYou,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: FxIconButton(
              tooltip: S.of(context).aiRecommend,
              color: aiReady
                  ? AppColors.accentOf(context)
                  : AppColors.mutedText(context),
              icon: const Icon(Icons.auto_awesome_rounded),
              onPressed: () => _requestAiRecommendation(context, ref),
            ),
          ),
        ],
      ),
      // 列表滚到底 / 空态 / 键盘让位时，底下露出来的必须是页面底色。
      // 只靠 Scaffold.backgroundColor 时，body 里那些透明片段会落到上层
      // 的默认画布上，深色主题下就是一块刺眼的白。
      extendBodyBehindAppBar: true,
      body: Material(
        color: AppColors.scaffold(context),
        // 底部安全区不在这里让位：列表要一直画到屏幕最底边。否则滚动视口
        // 会在 Home 指示条上方就结束，最后一行被齐刷刷砍断，下面还留一条
        // 空带——看起来就像凭空多出一块白。
        // 该留的间距改到列表自己的 bottom padding 里（见 _listPadding）。
        child: SafeArea(
          top: false,
          bottom: false,
          child: recommendationsAsync.when(
            skipLoadingOnReload: true,
            skipLoadingOnRefresh: true,
            loading: () => ShellContentFrame(
              child: Builder(
                builder: (bodyContext) => SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  padding: _listPadding(bodyContext),
                  child: const KoyzeSongListSkeleton(showIndex: true),
                ),
              ),
            ),
            error: (error, _) =>
                SafeArea(top: false, child: _buildError(context, ref, error)),
            // body 内的 MediaQuery 才包含 Scaffold 实际铺开的完整顶栏高度。
            data: (recommendations) => ShellContentFrame(
              child: Builder(
                builder: (bodyContext) => RefreshIndicator(
                  color: kRecommendColor,
                  // 视口现在从屏幕顶开始（为了让内容能钻到标题栏背后），
                  // 指示器默认也会贴着屏幕顶出现，正好压在状态栏和标题上。
                  // 按完整栏高往下推，让它落在栏下沿。
                  edgeOffset: koyzeAppBarExtent(bodyContext),
                  // 手动下拉永远绕过 TTL：用户都已经做出「刷新」这个动作了，
                  // 不该再被缓存挡一次。
                  onRefresh: () =>
                      ref.read(recommendationProvider.notifier).retry(),
                  child: recommendations.isEmpty
                      ? _buildEmptyScrollable(bodyContext)
                      : AdaptiveSongList.builder(
                          padding: _listPadding(bodyContext),
                          physics: const AlwaysScrollableScrollPhysics(),
                          landscapeItemExtent: 76,
                          itemCount: recommendations.length,
                          itemBuilder: (context, index) {
                            final rec = recommendations[index];
                            final rankColor = AppColors.isDark(context)
                                ? kRecommendColor
                                : _kRecommendColorLight;
                            final accentText = AppColors.accentTextOf(context);
                            return Consumer(
                              builder: (context, ref, _) {
                                final isPlaying = ref.watch(
                                  currentMusicProvider.select(
                                    (current) =>
                                        current?.identityKey ==
                                        rec.song.identityKey,
                                  ),
                                );
                                return ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 2,
                                  ),
                                  leading: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(
                                        width: 24,
                                        child: isPlaying
                                            ? Icon(
                                                Icons.play_arrow_rounded,
                                                size: 20,
                                                color: accentText,
                                              )
                                            : Text(
                                                '${index + 1}',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w800,
                                                  fontFeatures: AppText.tabular,
                                                  color: index < 3
                                                      ? rankColor
                                                      : AppColors.mutedText(
                                                          context,
                                                        ),
                                                ),
                                              ),
                                      ),
                                      const SizedBox(width: 8),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(
                                          AppSong.coverRadius,
                                        ),
                                        child: SizedBox(
                                          width: AppSong.coverExtent,
                                          height: AppSong.coverExtent,
                                          child: SongArtwork(
                                            rec.song,
                                            width: AppSong.coverExtent,
                                            height: AppSong.coverExtent,
                                            cacheWidth: 132,
                                            fit: BoxFit.cover,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  title: Text(
                                    rec.song.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppText.body(
                                      isPlaying
                                          ? accentText
                                          : AppColors.onScaffold(context),
                                    ).copyWith(
                                      fontWeight: isPlaying
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                    ),
                                  ),
                                  subtitle: Text(
                                    rec.reasons.isEmpty
                                        ? rec.song.singer
                                        : '${rec.song.singer} · ${rec.reasons.join('、')}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppText.caption(
                                      AppColors.mutedText(context),
                                    ),
                                  ),
                                  trailing: FavoriteButton(song: rec.song),
                                  onTap: () => playProvider.playPlaylist(
                                    recommendations.map((r) => r.song).toList(),
                                    index: index,
                                    manualPlayName:
                                        recommendations[index].song.name,
                                  ),
                                );
                              },
                            );
                          },
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _requestAiRecommendation(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final config = ref.read(aiConfigProvider);
    final problem = config.validate();
    if (problem != null) {
      showAppNotification(
        S.of(context).aiConfigInvalid,
        type: AppNotificationType.error,
      );
      return;
    }

    final key = await ref.read(aiConfigProvider.notifier).loadKey();
    if (!context.mounted) return;
    if (key == null || key.trim().isEmpty) {
      showAppNotification(
        S.of(context).aiConfigInvalid,
        type: AppNotificationType.error,
      );
      return;
    }

    await ref
        .read(aiChatProvider.notifier)
        .send(
          '请在后台为我改进「猜你喜欢」歌单。先查看当前推荐内容、听歌统计和已有口味调校，再结合我的听歌偏好判断应该推荐什么；通过「猜你喜欢」调校工具更新推荐（例如补充合适的口味提示、置顶特别契合的歌曲或屏蔽不合适的内容）。不要播放歌曲或创建新歌单，只调整「猜你喜欢」。完成后简要说明调整结果。',
        );
  }

  /// 调校条的高度。
  ///
  /// 它挂在 `AppBar.bottom` 上，而 `PreferredSize` 必须给一个确定值，不能
  /// 像 body 里的普通 widget 那样由内容自己撑。这里按「顶端 8 的呼吸量 +
  /// 一行 11.5 号字」折算；字号跟着 textScaler 走，所以系统字体放大时
  /// AppBar 总高一起涨，列表的让位量不会漏，也就不会把提示条挤出边界。
  double _tuningBarHeight(BuildContext context) {
    final text = MediaQuery.textScalerOf(context).scale(12);
    return (16 + text * 2.1).clamp(40.0, 64.0);
  }

  /// 被 AI 调整过时，在列表上方留一句话 + 一个重置入口。
  ///
  /// 不弹窗、不打断：用户可能只是想让助手帮着挑，改完之后最需要的是
  /// 「我知道这份推荐被改过，也能一键退回」。
  Widget _tuningBar(
    BuildContext context,
    WidgetRef ref,
    RecommendationTuning tuning,
  ) {
    final accent = AppColors.accentOf(context);
    final accentText = AppColors.accentTextOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 12, 8),
      child: Row(
        children: [
          Icon(Icons.auto_awesome_rounded, size: 14, color: accentText),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '${S.of(context).recommendTunedByAi} · ${tuning.describe()}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.secondaryText(context),
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () async {
              await ref.read(recommendationTuningProvider.notifier).clear();
              await ref.read(recommendationProvider.notifier).refresh();
              if (!context.mounted) return;
              showAppNotification(S.of(context).recommendTuningCleared);
            },
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: const Size(0, 32),
              shape: const StadiumBorder(),
              backgroundColor: accent.withValues(
                alpha: AppColors.isDark(context) ? 0.16 : 0.11,
              ),
              foregroundColor: accentText,
            ),
            child: Text(
              S.of(context).recommendTuningReset,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  /// 列表底部留白：24 的视觉呼吸 + 系统手势条高度。
  ///
  /// 页面已经画到屏幕底边，最后一行靠这段 padding 才不会被 Home 指示条
  /// 压住；同时滚到底时它还能正常露出来，不会被安全区「截断」。
  EdgeInsets _listPadding(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    // 顶部让出整个 AppBar（含调校条）。body 开了 `extendBodyBehindAppBar`，
    // 列表视口从屏幕顶开始，留白只能写进 padding——这是内容能钻进栏背后、
    // 栏上磨砂有东西可糊的前提。让位交给外层容器（比如 KoyzeAppBarBody）
    // 会把视口压到栏下沿，栏背后只剩一块纯色页面底，模糊一层纯色和什么都
    // 不做逐像素相同，看起来就是「这根栏没虚化」。
    return EdgeInsets.fromLTRB(
      16,
      koyzeAppBarExtent(context) + 8,
      16,
      24 + bottom,
    );
  }

  /// 空态也要能下拉：没有候选往往正是最想重试的时候。
  Widget _buildEmptyScrollable(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return LayoutBuilder(
      builder: (context, constraints) {
        final visible = constraints.maxHeight > bottom
            ? constraints.maxHeight - bottom
            : 0.0;
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: visible),
            child: _buildEmpty(context),
          ),
        );
      },
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return EmptyWidget(
      icon: Icons.auto_awesome_rounded,
      iconColor: AppColors.isDark(context)
          ? kRecommendColor
          : _kRecommendColorLight,
      message: S.of(context).noRecommendations,
      subtitle: S.of(context).recommendationsNeedFavorites,
    );
  }

  Widget _buildError(BuildContext context, WidgetRef ref, Object error) {
    return EmptyWidget(
      icon: Icons.error_outline_rounded,
      iconColor: AppColors.error,
      message: S.of(context).loadFailed,
      subtitle: '$error',
      actionText: S.of(context).retry,
      onAction: () => ref.read(recommendationProvider.notifier).retry(),
    );
  }
}
