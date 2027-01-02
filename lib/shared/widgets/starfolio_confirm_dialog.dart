import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// 统一视觉风格的确认弹窗组件：圆角大卡片、居中图标徽章、清晰主次按钮层级。
class StarfolioConfirmDialog extends StatelessWidget {
  const StarfolioConfirmDialog({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.iconColor,
    this.iconBackgroundColor,
    this.extraBadge,
    required this.actions,
  });

  final IconData icon;
  final String title;
  final String message;
  final Color? iconColor;
  final Color? iconBackgroundColor;
  final Widget? extraBadge;
  final Widget actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final glass = StarfolioGlassTheme.of(context);
    final resolvedIconColor = iconColor ?? scheme.primary;
    final resolvedIconBg = iconBackgroundColor ??
        resolvedIconColor.withValues(alpha: glass.isDark ? 0.22 : 0.12);
    final surfaceColor =
        glass.isDark ? const Color(0xFF1A2033) : const Color(0xFFFFFFFF);

    return Dialog(
      backgroundColor: surfaceColor,
      surfaceTintColor: Colors.transparent,
      elevation: glass.isDark ? 16 : 8,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
          color: glass.isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.05),
          width: 1,
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: resolvedIconBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 24, color: resolvedIconColor),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      color: scheme.onSurface,
                    ),
              ),
              if (extraBadge != null) ...[
                const SizedBox(height: 10),
                extraBadge!,
              ],
              const SizedBox(height: 10),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      height: 1.48,
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 22),
              actions,
            ],
          ),
        ),
      ),
    );
  }
}

/// 统一的「移入回收站」二级确认弹窗（明确说明 30 天内可恢复、到期自动清理）。
Future<bool> showMoveToTrashConfirmDialog(
  BuildContext context, {
  required int count,
  bool isVideoOnly = false,
  String? customTitle,
  String? customMessage,
}) async {
  final unitLabel = isVideoOnly ? '个视频' : '项';
  final resolvedTitle = customTitle ??
      (count <= 1
          ? (isVideoOnly ? '将这个视频移入回收站？' : '移入回收站？')
          : '移入回收站（$count $unitLabel）？');
  final resolvedMessage = customMessage ??
      '移入回收站后可在 30 天内随时恢复，超过 30 天将自动彻底清理。';

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      final glass = StarfolioGlassTheme.of(ctx);
      final cancelBg = glass.isDark
          ? Colors.white.withValues(alpha: 0.09)
          : scheme.surfaceContainerHigh;

      return StarfolioConfirmDialog(
        icon: Icons.delete_outline_rounded,
        iconColor: scheme.error,
        iconBackgroundColor: scheme.errorContainer.withValues(
          alpha: glass.isDark ? 0.55 : 0.72,
        ),
        title: resolvedTitle,
        message: resolvedMessage,
        actions: Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 46,
                child: TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: cancelBg,
                    foregroundColor: scheme.onSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('取消'),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SizedBox(
                height: 46,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: scheme.primary,
                    foregroundColor: scheme.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('移入回收站'),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
  return confirmed == true;
}

/// 重复与相似图专用清理确认弹窗（主行动「移入回收站」通栏突出，次行等宽「取消 / 彻底删除」）。
///
/// 返回 `'trash'`（移入回收站）、`'permanent'`（彻底删除）或 `null`（取消）。
Future<String?> showDuplicateDeleteConfirmDialog(
  BuildContext context, {
  required int count,
  String? reclaimSizeLabel,
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      final glass = StarfolioGlassTheme.of(ctx);
      final cancelBg = glass.isDark
          ? Colors.white.withValues(alpha: 0.09)
          : scheme.surfaceContainerHigh;
      final dangerBg = scheme.errorContainer.withValues(
        alpha: glass.isDark ? 0.55 : 0.85,
      );

      return StarfolioConfirmDialog(
        icon: Icons.auto_delete_outlined,
        iconColor: scheme.primary,
        title: '处理选中的 $count 张重复照片',
        extraBadge: (reclaimSizeLabel != null && reclaimSizeLabel.trim().isNotEmpty)
            ? Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: glass.accentSoft,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '预计释放 $reclaimSizeLabel',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: glass.accent,
                  ),
                ),
              )
            : null,
        message: '默认保留每组未勾选的照片。移入回收站后可在 30 天内随时恢复，超过 30 天将自动彻底清理。',
        actions: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: double.infinity,
              height: 46,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.primary,
                  foregroundColor: scheme.onPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onPressed: () => Navigator.of(ctx).pop('trash'),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('移入回收站'),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        backgroundColor: cancelBg,
                        foregroundColor: scheme.onSurface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('取消'),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        backgroundColor: dangerBg,
                        foregroundColor: scheme.error,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: () => Navigator.of(ctx).pop('permanent'),
                      child: const Text('彻底删除'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
