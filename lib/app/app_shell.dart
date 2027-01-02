import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';

import '../core/constants/system_categories.dart';
import '../core/theme/app_theme.dart';
import '../features/albums/albums_page.dart';
import '../features/pipeline/classification_pipeline.dart';
import '../features/rules/rules_page.dart';
import '../features/settings/settings_page.dart';
import '../shared/widgets/asset_thumbnail.dart';
import '../shared/widgets/liquid_glass.dart';
import 'providers.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  final PageController _pageController = PageController();
  final GlobalKey _pageViewKey = GlobalKey();
  int _selectedIndex = 0;
  bool _observingMediaChanges = false;
  Timer? _realtimeDebounceTimer;
  Timer? _silentSyncTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 首帧渲染后预热其他 Tab 依赖的数据，避免首次滑到右侧「规则/设置」Tab 时卡顿；
    // 同时错峰启动前台 MediaStore 监听与一次纯本地无感增量同步（不弹窗、零 AI 扣费）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(customCategoriesProvider);
      ref.read(libraryStatsProvider);
      _registerMediaObserver();
      _scheduleSilentSync(delay: const Duration(milliseconds: 600));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _realtimeDebounceTimer?.cancel();
    _realtimeDebounceTimer = null;
    _silentSyncTimer?.cancel();
    _silentSyncTimer = null;
    _unregisterMediaObserver();
    _pageController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _registerMediaObserver();
      ref.read(settingsProvider.notifier).refreshUsageFromDisk();
      _scheduleSilentSync(
        delay: const Duration(milliseconds: 500),
        force: false,
      );
      final mode = ref.read(settingsProvider).backgroundAutoClassifyMode;
      if (mode == BackgroundAutoClassifyMode.realtime) {
        _scheduleRealtimeAutoOrganize();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      // 退后台立即注销 MediaStore 监听、取消防抖定时器并回收图像缓存与闲置 OCR 原生堆。
      _realtimeDebounceTimer?.cancel();
      _realtimeDebounceTimer = null;
      _silentSyncTimer?.cancel();
      _silentSyncTimer = null;
      _unregisterMediaObserver();
      _trimMemoryForBackground();
    }
  }

  @override
  void didHaveMemoryPressure() {
    super.didHaveMemoryPressure();
    _trimMemoryForBackground();
  }

  void _trimMemoryForBackground() {
    AssetThumbImageProvider.clearMemoryCache();
    PaintingBinding.instance.imageCache.clear();
    if (!ref.read(classificationPipelineProvider).isBusy) {
      unawaited(ref.read(ocrServiceProvider).releaseIfIdle());
    }
  }

  void _registerMediaObserver() {
    if (_observingMediaChanges) return;
    try {
      PhotoManager.addChangeCallback(_onMediaStoreChanged);
      PhotoManager.startChangeNotify();
      _observingMediaChanges = true;
    } catch (_) {
      // 单元测试或无原生通道环境忽略注册失败。
    }
  }

  void _unregisterMediaObserver() {
    if (!_observingMediaChanges) return;
    _observingMediaChanges = false;
    try {
      PhotoManager.removeChangeCallback(_onMediaStoreChanged);
      PhotoManager.stopChangeNotify();
    } catch (_) {}
  }

  void _onMediaStoreChanged(MethodCall _) {
    if (!mounted) return;
    _scheduleSilentSync(
      delay: const Duration(milliseconds: 700),
      force: true,
    );
    final mode = ref.read(settingsProvider).backgroundAutoClassifyMode;
    if (mode == BackgroundAutoClassifyMode.realtime) {
      _scheduleRealtimeAutoOrganize();
    }
  }

  void _scheduleSilentSync({
    Duration delay = const Duration(milliseconds: 500),
    bool force = false,
  }) {
    _silentSyncTimer?.cancel();
    _silentSyncTimer = Timer(delay, () {
      if (!mounted) return;
      unawaited(
        ref
            .read(classificationPipelineProvider.notifier)
            .silentSyncNewMedia(force: force),
      );
    });
  }

  void _scheduleRealtimeAutoOrganize() {
    _realtimeDebounceTimer?.cancel();
    _realtimeDebounceTimer = Timer(const Duration(milliseconds: 2500), () {
      if (!mounted) return;
      final settings = ref.read(settingsProvider);
      if (settings.backgroundAutoClassifyMode !=
              BackgroundAutoClassifyMode.realtime ||
          !settings.hasApiKey) {
        return;
      }
      final pipelineState = ref.read(classificationPipelineProvider);
      if (pipelineState.isBusy || pipelineState.phase == PipelinePhase.paused) {
        return;
      }
      unawaited(
        ref.read(classificationPipelineProvider.notifier).scanAndPrepare(),
      );
    });
  }

  void _navigateTo(int index) {
    final target = index.clamp(0, _navItems.length - 1);
    if (_selectedIndex == target) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final span = (target - _selectedIndex).abs();
    setState(() => _selectedIndex = target);
    if (_pageController.hasClients) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _pageController.jumpToPage(target);
      } else {
        _pageController.animateToPage(
          target,
          duration: Duration(milliseconds: span > 1 ? 440 : 380),
          curve: const Cubic(0.16, 1.0, 0.3, 1.0),
        );
      }
    }
  }

  void _onPageChanged(int index) {
    if (_selectedIndex == index) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String>(
      settingsProvider.select((s) => s.backgroundAutoClassifyMode),
      (_, next) {
        if (next != BackgroundAutoClassifyMode.realtime) {
          _realtimeDebounceTimer?.cancel();
          _realtimeDebounceTimer = null;
        }
      },
    );
    final width = MediaQuery.sizeOf(context).width;
    final useRail = width >= 720;

    final pageView = PageView(
      key: _pageViewKey,
      controller: _pageController,
      allowImplicitScrolling: true,
      physics: const _DeceleratingPageScrollPhysics(),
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

    // 使用恒定的 viewPadding.bottom 固定底栏位置，避免键盘弹起/收回时 SafeArea 触发底栏位移与重算 Blur。
    final navBottomInset = MediaQuery.viewPaddingOf(context).bottom;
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
              bottom: navBottomInset + 12,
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

/// 主视图左右滑动变速物理：快启缓刹、零回弹抖动。
class _DeceleratingPageScrollPhysics extends PageScrollPhysics {
  const _DeceleratingPageScrollPhysics({super.parent});

  @override
  _DeceleratingPageScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _DeceleratingPageScrollPhysics(parent: buildParent(ancestor));
  }

  @override
  SpringDescription get spring => SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 220.0,
        ratio: 1.08,
      );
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
                // 严格校验 positions.length == 1，避免切页或断点切换帧触发 ScrollController 断言。
                final hasSinglePos = controller.positions.length == 1 &&
                    controller.positions.single.haveDimensions;
                final double page = hasSinglePos
                    ? (controller.page ?? selectedIndex.toDouble())
                        .clamp(0.0, (count - 1).toDouble())
                    : selectedIndex.toDouble();
                // 保持原版通透浅蓝样式，仅在滑动中段做轻微液态拉伸修饰。
                final frac = (page - page.floorToDouble()).clamp(0.0, 1.0);
                final wave = math.sin(math.pi * frac);
                final stretchX = 14.0 * wave;
                final squeezeY = 3.0 * wave;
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
                          color: g.navActiveBg,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < count; i++)
                          Expanded(
                            child: _LiquidNavLabel(
                              spec: _navItems[i],
                              proximity:
                                  (1.0 - (page - i).abs()).clamp(0.0, 1.0),
                              activeColor: g.accent,
                              inactiveColor: g.isDark
                                  ? scheme.onSurfaceVariant
                                  : scheme.onSurface.withValues(alpha: 0.76),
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

    // 已有液态滑块动效，去掉点击波纹避免视觉叠加干扰。
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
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
                  inactiveColor: g.isDark
                      ? scheme.onSurfaceVariant
                      : scheme.onSurface.withValues(alpha: 0.76),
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
