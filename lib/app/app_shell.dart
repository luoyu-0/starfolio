import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/albums/albums_page.dart';
import '../features/inbox/inbox_page.dart';
import '../features/rules/rules_page.dart';
import '../features/settings/settings_page.dart';
import 'providers.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _selectedIndex = 0;

  void _navigateTo(int index) {
    if (_selectedIndex == index) return;
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final statsAsync = ref.watch(libraryStatsProvider);
    final inboxCount = statsAsync.valueOrNull?.inboxCount ?? 0;
    final width = MediaQuery.sizeOf(context).width;
    final useRail = width >= 720;

    final pages = [
      AlbumsPage(onNavigateTab: _navigateTo),
      InboxPage(onNavigateTab: _navigateTo),
      const RulesPage(),
      const SettingsPage(),
    ];

    Widget inboxIcon(bool selected) {
      final icon = Icon(
        selected ? Icons.fact_check_rounded : Icons.fact_check_outlined,
      );
      if (inboxCount <= 0) return icon;
      return Badge.count(count: inboxCount, child: icon);
    }

    if (useRail) {
      final scheme = Theme.of(context).colorScheme;
      return Scaffold(
        body: Row(
          children: [
            Material(
              color: scheme.surface,
              child: SafeArea(
                right: false,
                child: NavigationRail(
                  selectedIndex: _selectedIndex,
                  onDestinationSelected: _navigateTo,
                  labelType: NavigationRailLabelType.all,
                  leading: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [scheme.primary, scheme.secondary],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.auto_awesome_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                  destinations: [
                    const NavigationRailDestination(
                      icon: Icon(Icons.photo_library_outlined),
                      selectedIcon: Icon(Icons.photo_library_rounded),
                      label: Text('相册'),
                    ),
                    NavigationRailDestination(
                      icon: inboxIcon(false),
                      selectedIcon: inboxIcon(true),
                      label: const Text('审阅'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.tune_outlined),
                      selectedIcon: Icon(Icons.tune_rounded),
                      label: Text('规则'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.settings_outlined),
                      selectedIcon: Icon(Icons.settings_rounded),
                      label: Text('设置'),
                    ),
                  ],
                ),
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: IndexedStack(
                index: _selectedIndex,
                children: pages,
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: _navigateTo,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.photo_library_outlined),
            selectedIcon: Icon(Icons.photo_library_rounded),
            label: '相册',
          ),
          NavigationDestination(
            icon: inboxIcon(false),
            selectedIcon: inboxIcon(true),
            label: '审阅',
          ),
          const NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune_rounded),
            label: '规则',
          ),
          const NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings_rounded),
            label: '设置',
          ),
        ],
      ),
    );
  }
}
