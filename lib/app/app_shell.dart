import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../features/albums/albums_page.dart';
import '../features/inbox/inbox_page.dart';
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
        duration: const Duration(milliseconds: 260),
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
    final inboxCount = ref.watch(
      libraryStatsProvider.select((a) => a.valueOrNull?.inboxCount ?? 0),
    );
    final width = MediaQuery.sizeOf(context).width;
    final useRail = width >= 720;

    final pageView = PageView(
      controller: _pageController,
      physics: const PageScrollPhysics(),
      onPageChanged: _onPageChanged,
      children: [
        AlbumsPage(onNavigateTab: _navigateTo),
        InboxPage(onNavigateTab: _navigateTo),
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
                    inboxCount: inboxCount,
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
                      selectedIndex: _selectedIndex,
                      inboxCount: inboxCount,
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
  _NavSpec('待审', Icons.fact_check_outlined, Icons.fact_check_rounded),
  _NavSpec('规则', Icons.tune_outlined, Icons.tune_rounded),
  _NavSpec('设置', Icons.settings_outlined, Icons.settings_rounded),
];

class _FloatingGlassBottomBar extends StatelessWidget {
  const _FloatingGlassBottomBar({
    required this.selectedIndex,
    required this.inboxCount,
    required this.onSelect,
  });

  final int selectedIndex;
  final int inboxCount;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    final scheme = Theme.of(context).colorScheme;

    return LiquidGlassSurface(
      borderRadius: BorderRadius.circular(99),
      padding: const EdgeInsets.all(6),
      child: SizedBox(
        height: 52,
        child: Row(
          children: [
            for (var i = 0; i < _navItems.length; i++)
              Expanded(
                child: _GlassNavButton(
                  spec: _navItems[i],
                  selected: selectedIndex == i,
                  badgeCount: i == 1 ? inboxCount : 0,
                  activeBg: g.navActiveBg,
                  activeColor: g.accent,
                  inactiveColor: scheme.onSurfaceVariant,
                  onTap: () => onSelect(i),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FloatingGlassRail extends StatelessWidget {
  const _FloatingGlassRail({
    required this.selectedIndex,
    required this.inboxCount,
    required this.onSelect,
  });

  final int selectedIndex;
  final int inboxCount;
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
                  badgeCount: i == 1 ? inboxCount : 0,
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
    required this.badgeCount,
    required this.activeBg,
    required this.activeColor,
    required this.inactiveColor,
    required this.onTap,
  });

  final _NavSpec spec;
  final bool selected;
  final int badgeCount;
  final Color activeBg;
  final Color activeColor;
  final Color inactiveColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? activeColor : inactiveColor;
    final iconWidget = Icon(
      selected ? spec.selectedIcon : spec.icon,
      size: 20,
      color: fg,
    );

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
              badgeCount > 0
                  ? Badge.count(count: badgeCount, child: iconWidget)
                  : iconWidget,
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
