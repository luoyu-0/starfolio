import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// 液态玻璃全局背景画布：柔和多层环境光晕，为悬浮玻璃提供细腻通透的折射基底。
class LiquidGlassBackground extends StatelessWidget {
  const LiquidGlassBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: g.backgroundBase),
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
          child,
        ],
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

/// 真实光学液态玻璃容器（仅用于悬浮 Chrome：导航胶囊、搜索胶囊、动作胶囊、待审浮板）。
/// 自动尊重系统高对比度设置进行不透明降级。
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.padding,
    this.blurSigma = 22.0,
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
    final fillColor = highContrast
        ? (g.isDark ? const Color(0xEB151A28) : const Color(0xF5FFFFFF))
        : g.glassTint;

    final inner = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: borderRadius,
        border: Border.all(color: g.glassHighlightBorder, width: 1.0),
        boxShadow: [
          BoxShadow(
            color: g.glassShadowColor,
            blurRadius: 24,
            offset: const Offset(0, 10),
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
