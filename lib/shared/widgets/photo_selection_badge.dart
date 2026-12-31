import 'package:flutter/material.dart';

/// 统一的圆形照片选择角标：
/// - 选中与未选中态均带与阴影最外边界重合的白色外描边；
/// - 未选中态为空心白边圆圈叠加半透明暗色底；
/// - 选中态填充主题/警示底色并居中绘制白色图标。
class PhotoSelectionBadge extends StatelessWidget {
  const PhotoSelectionBadge({
    super.key,
    required this.selected,
    this.size = 24,
    this.selectedColor,
    this.selectedIcon = Icons.check_rounded,
    this.borderWidth = 1.8,
  });

  final bool selected;
  final double size;
  final Color? selectedColor;
  final IconData selectedIcon;
  final double borderWidth;

  @override
  Widget build(BuildContext context) {
    final fill = selected
        ? (selectedColor ?? Theme.of(context).colorScheme.primary)
        : Colors.black.withValues(alpha: 0.28);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: borderWidth),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.24),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: selected
          ? Icon(
              selectedIcon,
              size: size * 0.60,
              color: Colors.white,
            )
          : null,
    );
  }
}
