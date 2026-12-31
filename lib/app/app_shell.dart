import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../features/albums/albums_page.dart';
import '../features/rules/rules_page.dart';
import '../features/settings/settings_page.dart';
import '../shared/widgets/liquid_glass.dart';
import 'providers.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  final PageController _pageController = PageController();
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    // 首帧渲染后预热其他 Tab 依赖的数据，避免首次滑到右侧「规则/设置」Tab 时卡顿。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(settingsProvider);
      ref.read(customCategoriesProvider);
      ref.read(libraryStatsProvider);
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _navigateTo(int index) {
    final target = index.clamp(0, _navItems.length - 1);
    if (_selectedIndex == target) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _selectedIndex = target);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _onPageChanged(int index) {
    if (_selectedIndex == index) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final useRail = width >= 720;

    final pageView = PageView(
      controller: _pageController,
      allowImplicitScrolling: true,
      physics: const PageScrollPhysics(),
      onPageChanged: _onPageChanged,
      children: [
        AlbumsPage(onNavigateTab: _navigateTo),
        const RulesPage(),
        const SettingsPage(),
      ],
    );

    if (useRail) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: false,
        body: LiquidGlassBackground(
          child: Row(
            children: [
              SafeArea(
                right: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                  child: _FloatingGlassRail(
                    selectedIndex: _selectedIndex,
                    onSelect: _navigateTo,
                  ),
                ),
              ),
              Expanded(child: pageView),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      body: LiquidGlassBackground(
        child: Stack(
          children: [
            Positioned.fill(child: pageView),
            Positioned(
              left: 16,
              right: 16,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: GestureDetector(
                    onHorizontalDragEnd: (details) {
                      final v = details.primaryVelocity ?? 0;
                      if (v < -180 && _selectedIndex < _navItems.length - 1) {
                        _navigateTo(_selectedIndex + 1);
                      } else if (v > 180 && _selectedIndex > 0) {
                        _navigateTo(_selectedIndex - 1);
                      }
                    },
                    child: _FloatingGlassBottomBar(
                      controller: _pageController,
                      selectedIndex: _selectedIndex,
                      onSelect: _navigateTo,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavSpec {
  const _NavSpec(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

const _navItems = <_NavSpec>[
  _NavSpec('相册', Icons.photo_library_outlined, Icons.photo_library_rounded),
  _NavSpec('规则', Icons.tune_outlined, Icons.tune_rounded),
  _NavSpec('设置', Icons.settings_outlined, Icons.settings_rounded),
];

class _FloatingGlassBottomBar extends StatelessWidget {
  const _FloatingGlassBottomBar({
    required this.controller,
    required this.selectedIndex,
    required this.onSelect,
  });

  final PageController controller;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    final count = _navItems.length;

    return LiquidGlassSurface(
      borderRadius: BorderRadius.circular(99),
      padding: const EdgeInsets.all(6),
      child: SizedBox(
        height: 52,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = constraints.maxWidth / count;
            return AnimatedBuilder(
              animation: controller,
              builder: (context, _) {
                final double page = (controller.hasClients &&
                        controller.position.haveDimensions &&
                        controller.page != null)
                    ? controller.page!.clamp(0.0, (count - 1).toDouble())
                    : selectedIndex.toDouble();
                // 移动中段触发水滴水平拉伸与垂直轻收，静止时回落圆润胶囊。
                final frac = (page - page.floorToDouble()).clamp(0.0, 1.0);
                final wave = math.sin(math.pi * frac);
                final stretchX = 18.0 * wave;
                final squeezeY = 4.5 * wave;
                final dropWidth = itemWidth + stretchX;
                final dropHeight = 52.0 - squeezeY;
                final centerX = (page + 0.5) * itemWidth;
                final left = (centerX - dropWidth / 2)
                    .clamp(0.0, constraints.maxWidth - dropWidth);
                final top = (52.0 - dropHeight) / 2;

                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: left,
                      top: top,
                      width: dropWidth,
                      height: dropHeight,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              g.navActiveBg.withValues(
                                alpha: g.isDark ? 0.92 : 0.98,
                              ),
                              g.navActiveBg.withValues(
                                alpha: g.isDark ? 0.68 : 0.80,
                              ),
                            ],
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(
                              alpha: g.isDark ? 0.22 : 0.72,
                            ),
                            width: 1.0,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: g.accent.withValues(
                                alpha: g.isDark ? 0.24 : 0.16,
                              ),
                              blurRadius: 10 + 4 * wave,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < count; i++)
                          Expanded(
                            child: _LiquidNavLabel(
                              spec: _navItems[i],
                              proximity: (1.0 - (page - i).abs()).clamp(0.0, 1.0),
                              activeColor: g.accent,
                              inactiveColor: scheme.onSurfaceVariant,
                              onTap: () => onSelect(i),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _LiquidNavLabel extends StatelessWidget {
  const _LiquidNavLabel({
    required this.spec,
    required this.proximity,
    required this.activeColor,
    required this.inactiveColor,
    required this.onTap,
  });

  final _NavSpec spec;
  final double proximity;
  final Color activeColor;
  final Color inactiveColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = Color.lerp(inactiveColor, activeColor, proximity) ?? inactiveColor;
    final selected = proximity >= 0.5;
    final iconScale = 1.0 + 0.08 * proximity;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onTap,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Transform.scale(
                scale: iconScale,
                child: Icon(
                  selected ? spec.selectedIcon : spec.icon,
                  size: 20,
                  color: fg,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                spec.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FloatingGlassRail extends StatelessWidget {
  const _FloatingGlassRail({
    required this.selectedIndex,
    required this.onSelect,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    final scheme = Theme.of(context).colorScheme;

    return LiquidGlassSurface(
      borderRadius: BorderRadius.circular(28),
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      child: SizedBox(
        width: 68,
        child: Column(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: g.accent,
                borderRadius: BorderRadius.circular(13),
                boxShadow: [
                  BoxShadow(
                    color: g.accent.withValues(alpha: 0.32),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Icon(
                Icons.auto_awesome_rounded,
                color: scheme.onPrimary,
                size: 20,
              ),
            ),
            const SizedBox(height: 18),
            for (var i = 0; i < _navItems.length; i++) ...[
              SizedBox(
                height: 58,
                width: double.infinity,
                child: _GlassNavButton(
                  spec: _navItems[i],
                  selected: selectedIndex == i,
                  activeBg: g.navActiveBg,
                  activeColor: g.accent,
                  inactiveColor: scheme.onSurfaceVariant,
                  onTap: () => onSelect(i),
                ),
              ),
              if (i < _navItems.length - 1) const SizedBox(height: 6),
            ],
          ],
        ),
      ),
    );
  }
}

class _GlassNavButton extends StatelessWidget {
  const _GlassNavButton({
    required this.spec,
    required this.selected,
    required this.activeBg,
    required this.activeColor,
    required this.inactiveColor,
    required this.onTap,
  });

  final _NavSpec spec;
  final bool selected;
  final Color activeBg;
  final Color activeColor;
  final Color inactiveColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? activeColor : inactiveColor;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: selected ? activeBg : Colors.transparent,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? spec.selectedIcon : spec.icon,
                size: 20,
                color: fg,
              ),
              const SizedBox(height: 2),
              Text(
                spec.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
