import 'package:flutter/material.dart';

/// 悬浮浮板、胶囊与操作栏的统一轻盈显隐动效（自动尊重系统降动效设置）。
///
/// 隐藏完成后会彻底移除子树，避免空转 `BackdropFilter` 或干扰布局与无障碍焦点。
class AnimatedFloatingOverlay extends StatelessWidget {
  const AnimatedFloatingOverlay({
    super.key,
    required this.visible,
    required this.child,
    this.duration = const Duration(milliseconds: 210),
    this.reverseDuration = const Duration(milliseconds: 160),
    this.slideBegin = const Offset(0, 0.14),
    this.scaleBegin = 0.94,
    this.scaleAlignment = Alignment.bottomCenter,
  });

  final bool visible;
  final Widget child;
  final Duration duration;
  final Duration reverseDuration;
  final Offset slideBegin;
  final double scaleBegin;
  final Alignment scaleAlignment;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final effectiveDuration = reduceMotion ? Duration.zero : duration;
    final effectiveReverse = reduceMotion ? Duration.zero : reverseDuration;

    return AnimatedSwitcher(
      duration: effectiveDuration,
      reverseDuration: effectiveReverse,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (node, animation) {
        if (reduceMotion) return node;
        final isHiddenPlaceholder = node.key == const ValueKey('__hidden__');
        if (isHiddenPlaceholder) {
          return FadeTransition(opacity: animation, child: node);
        }
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: slideBegin,
              end: Offset.zero,
            ).animate(animation),
            child: ScaleTransition(
              scale: Tween<double>(
                begin: scaleBegin,
                end: 1.0,
              ).animate(animation),
              alignment: scaleAlignment,
              child: node,
            ),
          ),
        );
      },
      child: visible
          ? KeyedSubtree(
              key: const ValueKey('__visible__'),
              child: child,
            )
          : const SizedBox.shrink(key: ValueKey('__hidden__')),
    );
  }
}

/// 折叠设置区、高级选项与状态横幅的丝滑展开/收起动效（`AnimatedSize` + 柔和淡入淡出）。
class AnimatedExpandableSection extends StatelessWidget {
  const AnimatedExpandableSection({
    super.key,
    required this.expanded,
    required this.child,
    this.duration = const Duration(milliseconds: 220),
    this.alignment = Alignment.topCenter,
  });

  final bool expanded;
  final Widget child;
  final Duration duration;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final effectiveDuration = reduceMotion ? Duration.zero : duration;

    return ClipRect(
      child: AnimatedSize(
        duration: effectiveDuration,
        reverseDuration:
            reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        alignment: alignment,
        child: AnimatedSwitcher(
          duration: effectiveDuration,
          reverseDuration:
              reduceMotion ? Duration.zero : const Duration(milliseconds: 150),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: expanded
              ? KeyedSubtree(
                  key: const ValueKey('__expanded__'),
                  child: child,
                )
              : const SizedBox(
                  key: ValueKey('__collapsed__'),
                  width: double.infinity,
                  height: 0,
                ),
        ),
      ),
    );
  }
}

/// 折叠标题栏的 180° 平滑旋转箭头。
class AnimatedExpandArrow extends StatelessWidget {
  const AnimatedExpandArrow({
    super.key,
    required this.expanded,
    this.size = 18,
    this.color,
  });

  final bool expanded;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedRotation(
      turns: expanded ? 0.5 : 0.0,
      duration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      child: Icon(
        Icons.expand_more_rounded,
        size: size,
        color: color,
      ),
    );
  }
}
