import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'gradient_bar_backgrounds.dart';

/// 独立子页面（从设置、歌单、搜索等位置 push 出来的整页）的统一标题栏。
///
/// 背景直接复用根 Tab 栏的整块 chrome 材质；只有标题、返回键和页面操作不同。
///
/// * 工具栏高度走 [koyzeToolbarHeight]，跟根 Tab 栏的导航行同为 60；
/// * 标题 18 / w600、居中，颜色取 [AppColors.onScaffold]；
/// * 返回键用 Material 默认的 `BackButton`，不再各页手搓一个图标按钮；
/// * 背景使用与根 Tab 栏完全相同的整块材质：同一基色、模糊、透明度和下缘
///   液态折射，不额外叠加状态栏遮罩；
/// * 页面自己开 `extendBodyBehindAppBar`，滚动内容从栏下穿过。
///
/// 以前每个页面各写一遍 AppBar，字号在 17 / 18 / 20 之间飘，字重在
/// w400 / w600 / w700 之间飘，返回键一半是默认的、一半是自绘的——同一个
/// 「返回上一级」的动作，在不同页面看起来像两套设计。现在统一从这里出。
class KoyzePageAppBar extends StatelessWidget implements PreferredSizeWidget {
  const KoyzePageAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.actions,
    this.bottom,
    this.leading,
    this.showGlassBackground = true,
    this.automaticallyImplyLeading = true,
    this.customTitle,
    this.centerTitle = true,
  });

  /// 标题文字。字号 / 字重 / 颜色由本组件统一决定，调用方不要再覆盖。
  final String title;

  /// 用自定义控件替换标题文字（例如搜索页把输入框放进标题栏）。
  ///
  /// 返回键、玻璃背景与工具栏高度仍由本组件统一负责；调用方只提供中间那块
  /// 内容，避免每页各写一遍 AppBar 后又各画一套背景。
  final Widget? customTitle;

  /// 标题下方的一行小字（例如 AI 助手当前使用的模型）。
  final Widget? subtitle;

  final List<Widget>? actions;

  final PreferredSizeWidget? bottom;

  /// 默认留给 `AppBar` 的自动返回键；只有确实需要自定义时才传。
  final Widget? leading;

  /// 是否在 AppBar 内绘制玻璃。外层壳需要承接状态栏玻璃时可关闭。
  final bool showGlassBackground;

  final bool automaticallyImplyLeading;

  /// 标题是否居中。少数页面（例如平台接口）需要标题贴着左侧返回键。
  /// 默认仍是居中，其他页面不必改。
  final bool centerTitle;

  /// 标题字号。
  static const double titleSize = 18;

  /// 标题字重。
  static const FontWeight titleWeight = FontWeight.w600;

  @override
  Size get preferredSize =>
      Size.fromHeight(koyzeToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    final color = AppColors.onScaffold(context);
    final baseStyle = TextStyle(
      fontSize: titleSize,
      fontWeight: titleWeight,
      color: color,
    );

    final Widget titleWidget =
        customTitle ??
        (subtitle == null
            ? Text(title, style: baseStyle)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: baseStyle,
                  ),
                  const SizedBox(height: 2),
                  subtitle!,
                ],
              ));

    return AppBar(
      // 显式给高度：`AppBar.preferredSize` 只看这个参数，不读主题里的
      // `AppBarTheme.toolbarHeight`。不传的话外框按 60 排版、内层却按 56
      // 计算，栏底会多出 4 点缝。
      toolbarHeight: koyzeToolbarHeight,
      // 主题里也是 true，这里显式写出来：标题栏的排版是这份实现的契约，
      // 不该被某个页面单独改掉。
      centerTitle: centerTitle,
      // 自定义标题（搜索框）要吃掉返回键右侧的全部空间；左对齐标题也要
      // 贴着返回键，默认 16pt 间距会凭空多出一块空白。
      titleSpacing: customTitle == null && centerTitle ? null : 0,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      flexibleSpace: showGlassBackground
          ? GradientAppBarBackground(background: koyzeAppBarBackground(context))
          : null,
      leading: leading,
      automaticallyImplyLeading: automaticallyImplyLeading,
      title: titleWidget,
      actions: actions,
      bottom: bottom,
    );
  }
}
