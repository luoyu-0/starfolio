import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';

/// 液态玻璃全局背景画布：柔和多层环境光晕 + 状态栏亮度适配 + RepaintBoundary 纹理缓存。
class LiquidGlassBackground extends StatelessWidget {
  const LiquidGlassBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    final overlayStyle = g.isDark
        ? SystemUiOverlayStyle.light.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: Brightness.light,
          )
        : SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: Brightness.dark,
          );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: DecoratedBox(
        decoration: BoxDecoration(color: g.backgroundBase),
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned(
                    top: -120,
                    left: -80,
                    child: _AmbientGlow(size: 360, color: g.ambientColors[0]),
                  ),
                  Positioned(
                    top: 80,
                    right: -110,
                    child: _AmbientGlow(size: 340, color: g.ambientColors[1]),
                  ),
                  Positioned(
                    bottom: -90,
                    left: -60,
                    child: _AmbientGlow(size: 360, color: g.ambientColors[2]),
                  ),
                  Positioned(
                    bottom: -60,
                    right: -60,
                    child: _AmbientGlow(size: 300, color: g.ambientColors[3]),
                  ),
                ],
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

class _AmbientGlow extends StatelessWidget {
  const _AmbientGlow({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ),
        ),
      ),
    );
  }
}

/// 真实光学液态玻璃容器（仅用于悬浮 Chrome：导航胶囊、搜索胶囊、动作胶囊）。
/// 自动尊重系统高对比度设置进行不透明降级。
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.padding,
    this.blurSigma = 20.0,
    this.enableBlur = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final double blurSigma;
  final bool enableBlur;

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final shouldBlur = enableBlur && !highContrast && blurSigma > 0;
    final solidFallbackColor =
        g.isDark ? const Color(0xEB151A28) : const Color(0xEBFFFFFF);

    final inner = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: shouldBlur ? null : solidFallbackColor,
        gradient: shouldBlur
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: g.isDark
                    ? [
                        const Color(0x2EFFFFFF),
                        g.glassTint,
                        const Color(0x14FFFFFF),
                      ]
                    : [
                        const Color(0x75FFFFFF),
                        g.glassTint,
                        const Color(0x4CEAF0FC),
                      ],
              )
            : null,
        borderRadius: borderRadius,
        border: Border.all(
          color: g.glassHighlightBorder,
          width: shouldBlur ? 1.1 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: g.glassShadowColor,
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );

    if (!shouldBlur) {
      return ClipRRect(borderRadius: borderRadius, child: inner);
    }

    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: inner,
      ),
    );
  }
}

/// 高透无实时 Blur 内容卡片：保持与液态玻璃一致的镜面高光质感，同时保障滚动网格满帧流畅。
class GlassSurfaceCard extends StatelessWidget {
  const GlassSurfaceCard({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(20)),
    this.padding = const EdgeInsets.all(16),
    this.onTap,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    final body = Padding(padding: padding, child: child);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: g.cardTint,
        borderRadius: borderRadius,
        border: Border.all(color: g.cardBorder, width: 1),
        boxShadow: [
          BoxShadow(
            color: g.glassShadowColor.withValues(alpha: g.isDark ? 0.28 : 0.06),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: borderRadius,
        clipBehavior: Clip.antiAlias,
        child: onTap != null ? InkWell(onTap: onTap, child: body) : body,
      ),
    );
  }
}

/// 紧凑无边框液态微胶囊：未选中为轻柔半透明底色，选中态无勾勾直接切为强调色实底。
class CompactGlassPill extends StatelessWidget {
  const CompactGlassPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    final bgColor = selected
        ? g.accent
        : (g.isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.055));
    final fgColor = selected
        ? Colors.white
        : scheme.onSurface.withValues(alpha: 0.88);

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5.5),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              height: 1.2,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: fgColor,
            ),
          ),
        ),
      ),
    );
  }
}

/// 隔离式软键盘底部避让占位组件：避免 `viewInsets.bottom` 动画期间重建整个父表单树。
class KeyboardInsetSpacer extends StatelessWidget {
  const KeyboardInsetSpacer({super.key, this.extra = 0});

  final double extra;

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (innerCtx) {
        final inset = MediaQuery.viewInsetsOf(innerCtx).bottom;
        return SizedBox(height: inset + extra);
      },
    );
  }
}
