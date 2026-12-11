import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';

/// 统一的空状态 / 错误提示面板：柔和光晕图标徽章 + 清晰主副文案 + 圆角胶囊 CTA。
class EmptyWidget extends StatelessWidget {
  final String message;
  final String? subtitle;
  final String? actionText;
  final VoidCallback? onAction;
  final IconData icon;
  final Color? iconColor;

  const EmptyWidget({
    super.key,
    required this.message,
    this.subtitle,
    this.actionText,
    this.onAction,
    this.icon = Icons.inbox_outlined,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final accent = iconColor ?? AppColors.accentOf(context);
    final isDark = AppColors.isDark(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.14 : 0.10),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: accent.withValues(alpha: isDark ? 0.24 : 0.18),
                    width: 1,
                  ),
                ),
                child: Icon(
                  icon,
                  size: 32,
                  color: iconColor ?? AppColors.accentTextOf(context),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                message,
                style: AppText.cardTitle(AppColors.onScaffold(context))
                    .copyWith(fontSize: 16),
                textAlign: TextAlign.center,
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  subtitle!,
                  style: AppText.caption(AppColors.mutedText(context))
                      .copyWith(fontSize: 13, height: 1.45),
                  textAlign: TextAlign.center,
                ),
              ],
              if (actionText != null && onAction != null) ...[
                const SizedBox(height: 20),
                SizedBox(
                  height: 40,
                  child: FilledButton(
                    onPressed: onAction,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.accentOf(context),
                      foregroundColor: AppColors.onAccentOf(context),
                      elevation: 0,
                      minimumSize: const Size(124, 40),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 22),
                    ),
                    child: Text(
                      actionText!,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
