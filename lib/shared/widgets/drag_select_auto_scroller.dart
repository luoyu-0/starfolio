import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// 基于 `Ticker` 的帧同步多选拖拽边缘自动滚动引擎。
///
/// 相比在 `onLongPressMoveUpdate` 中单次 `jumpTo` 固定步长，本组件仅在手指停留在
/// 上下边缘热区且未抵达边界时按真实帧间隔（`dt`）连续推进滚动偏移，并在每次推进后
/// 回调 [onAutoScrollStep] 同步扩展选区；离开热区、抵达尽头或松手时立即 `stop()` 零空转。
class DragSelectAutoScroller {
  DragSelectAutoScroller({
    required TickerProvider vsync,
    required this.scrollController,
    required this.viewportKey,
    required this.onAutoScrollStep,
    this.edgeExtent = 88.0,
    this.minSpeedPxPerSec = 140.0,
    this.maxSpeedPxPerSec = 1280.0,
  }) {
    _ticker = vsync.createTicker(_onTick);
  }

  final ScrollController scrollController;
  final GlobalKey viewportKey;
  final ValueChanged<Offset> onAutoScrollStep;
  final double edgeExtent;
  final double minSpeedPxPerSec;
  final double maxSpeedPxPerSec;

  late final Ticker _ticker;
  bool _active = false;
  Offset _pointerGlobalPosition = Offset.zero;
  double _currentVelocity = 0.0;
  Duration? _lastElapsed;

  /// 计算手指位于视口边缘热区时的目标滚动速度（px/s）：
  /// 负值向上滚、正值向下滚、`0.0` 不滚；越贴近边界按二次缓入曲线加速。
  static double computeAutoScrollVelocity({
    required double pointerDy,
    required double viewportTop,
    required double viewportBottom,
    double edgeExtent = 88.0,
    double minSpeed = 140.0,
    double maxSpeed = 1280.0,
  }) {
    final height = viewportBottom - viewportTop;
    if (height <= 0 || edgeExtent <= 0) return 0.0;
    final effectiveEdge = edgeExtent.clamp(1.0, height * 0.45);
    final topEdgeEnd = viewportTop + effectiveEdge;
    final bottomEdgeStart = viewportBottom - effectiveEdge;

    if (pointerDy < topEdgeEnd) {
      final raw = ((topEdgeEnd - pointerDy) / effectiveEdge).clamp(0.0, 1.0);
      final eased = raw * raw;
      return -(minSpeed + (maxSpeed - minSpeed) * eased);
    }
    if (pointerDy > bottomEdgeStart) {
      final raw =
          ((pointerDy - bottomEdgeStart) / effectiveEdge).clamp(0.0, 1.0);
      final eased = raw * raw;
      return minSpeed + (maxSpeed - minSpeed) * eased;
    }
    return 0.0;
  }

  bool get isScrolling => _ticker.isActive;

  void updatePointer(Offset globalPosition) {
    _active = true;
    _pointerGlobalPosition = globalPosition;
    _currentVelocity = _resolveVelocity(globalPosition);
    if (_canScrollForVelocity(_currentVelocity)) {
      if (!_ticker.isActive) {
        _lastElapsed = null;
        _ticker.start();
      }
    } else {
      _stopTicker();
    }
  }

  void stop() {
    _active = false;
    _currentVelocity = 0.0;
    _stopTicker();
  }

  void dispose() {
    stop();
    _ticker.dispose();
  }

  void _stopTicker() {
    _lastElapsed = null;
    if (_ticker.isActive) {
      _ticker.stop();
    }
  }

  double _resolveVelocity(Offset globalPosition) {
    final ro = viewportKey.currentContext?.findRenderObject();
    if (ro is! RenderBox || !ro.hasSize || !ro.attached) return 0.0;
    final top = ro.localToGlobal(Offset.zero).dy;
    final bottom = top + ro.size.height;
    return computeAutoScrollVelocity(
      pointerDy: globalPosition.dy,
      viewportTop: top,
      viewportBottom: bottom,
      edgeExtent: edgeExtent,
      minSpeed: minSpeedPxPerSec,
      maxSpeed: maxSpeedPxPerSec,
    );
  }

  bool _canScrollForVelocity(double velocity) {
    if (velocity == 0.0 || !scrollController.hasClients) return false;
    final pos = scrollController.position;
    if (!pos.hasContentDimensions) return false;
    if (velocity < 0) return pos.pixels > pos.minScrollExtent + 0.5;
    return pos.pixels < pos.maxScrollExtent - 0.5;
  }

  void _onTick(Duration elapsed) {
    if (!_active || !scrollController.hasClients) {
      _stopTicker();
      return;
    }
    final velocity = _resolveVelocity(_pointerGlobalPosition);
    _currentVelocity = velocity;
    if (!_canScrollForVelocity(velocity)) {
      _stopTicker();
      return;
    }
    final prev = _lastElapsed;
    _lastElapsed = elapsed;
    if (prev == null) {
      return;
    }
    final rawDt = (elapsed - prev).inMicroseconds / 1000000.0;
    final dt = rawDt.clamp(0.001, 0.05);
    final pos = scrollController.position;
    final nextOffset =
        (pos.pixels + velocity * dt).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    if ((nextOffset - pos.pixels).abs() < 0.1) {
      _stopTicker();
      return;
    }
    scrollController.jumpTo(nextOffset);
    onAutoScrollStep(_pointerGlobalPosition);
  }
}

/// 仅维护屏幕**当前已挂载**网格卡片的轻量命中注册表（`O(可见卡片数)`）。
/// 配合 45ms 触觉反馈节流，避免扫过间隙断选与全量扫描数千个 GlobalKey。
class DragSelectItemRegistry {
  final Map<int, BuildContext> _mountedContexts = <int, BuildContext>{};
  DateTime _lastHapticAt = DateTime.fromMillisecondsSinceEpoch(0);

  void register(int index, BuildContext context) {
    _mountedContexts[index] = context;
  }

  void unregister(int index, BuildContext context) {
    if (_mountedContexts[index] == context) {
      _mountedContexts.remove(index);
    }
  }

  void clear() {
    _mountedContexts.clear();
  }

  /// 触发节流后的轻触反馈（最小间隔 45ms，滑选顺滑不震手）。
  void triggerSelectionHaptic({Duration minInterval = const Duration(milliseconds: 45)}) {
    final now = DateTime.now();
    if (now.difference(_lastHapticAt) < minInterval) return;
    _lastHapticAt = now;
    HapticFeedback.selectionClick();
  }

  /// 命中测试：优先精确包含；若位于网格间距/行尾空白，则按 [allowNearestFallback] 回退至最近同水平带或最近可见项。
  int hitTestIndex(
    Offset globalPosition, {
    bool allowNearestFallback = false,
  }) {
    int nearestIdx = -1;
    double nearestDistSq = double.infinity;

    for (final entry in _mountedContexts.entries) {
      final ctx = entry.value;
      if (!ctx.mounted) continue;
      final ro = ctx.findRenderObject();
      if (ro is! RenderBox || !ro.hasSize || !ro.attached) continue;
      final rect = ro.localToGlobal(Offset.zero) & ro.size;
      if (rect.contains(globalPosition)) {
        return entry.key;
      }
      if (allowNearestFallback) {
        final dx = globalPosition.dx < rect.left
            ? rect.left - globalPosition.dx
            : (globalPosition.dx > rect.right
                ? globalPosition.dx - rect.right
                : 0.0);
        final dy = globalPosition.dy < rect.top
            ? rect.top - globalPosition.dy
            : (globalPosition.dy > rect.bottom
                ? globalPosition.dy - rect.bottom
                : 0.0);
        // 轻微偏重纵向距离，保证跨列滑动贴合直觉且不会误跳到上下远行。
        final distSq = dx * dx + (dy * 1.35) * (dy * 1.35);
        if (distSq < nearestDistSq) {
          nearestDistSq = distSq;
          nearestIdx = entry.key;
        }
      }
    }

    if (allowNearestFallback && nearestDistSq <= 160.0 * 160.0) {
      return nearestIdx;
    }
    return -1;
  }
}

/// 将网格卡片自动注册到 [DragSelectItemRegistry]，卸载时自动注销，杜绝内存泄漏。
class DragSelectTileTracker extends StatefulWidget {
  const DragSelectTileTracker({
    super.key,
    required this.registry,
    required this.index,
    required this.child,
  });

  final DragSelectItemRegistry registry;
  final int index;
  final Widget child;

  @override
  State<DragSelectTileTracker> createState() => _DragSelectTileTrackerState();
}

class _DragSelectTileTrackerState extends State<DragSelectTileTracker> {
  @override
  void initState() {
    super.initState();
    widget.registry.register(widget.index, context);
  }

  @override
  void didUpdateWidget(covariant DragSelectTileTracker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.registry != widget.registry ||
        oldWidget.index != widget.index) {
      oldWidget.registry.unregister(oldWidget.index, context);
      widget.registry.register(widget.index, context);
    }
  }

  @override
  void dispose() {
    widget.registry.unregister(widget.index, context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
