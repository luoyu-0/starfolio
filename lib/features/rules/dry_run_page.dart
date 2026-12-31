import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../core/constants/system_categories.dart';
import '../../data/models/domain_models.dart';
import '../../shared/widgets/asset_thumbnail.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../pipeline/classification_pipeline.dart';
import 'gallery_picker_dialog.dart';

class DryRunPage extends ConsumerStatefulWidget {
  const DryRunPage({super.key});

  @override
  ConsumerState<DryRunPage> createState() => _DryRunPageState();
}

class _DryRunPageState extends ConsumerState<DryRunPage> {
  List<AssetEntity> _samples = const [];
  List<DryRunResult>? _results;
  bool _running = false;
  int _doneCount = 0;
  String? _error;
  CancelToken? _cancelToken;

  @override
  void dispose() {
    _cancelToken?.cancel('离开效果试测页面');
    super.dispose();
  }

  Future<void> _pickSamples() async {
    final picked = await showGalleryAssetPicker(
      context: context,
      maxSelection: AppDefaults.maxDryRunSamples,
      title: '选择 1~${AppDefaults.maxDryRunSamples} 张样图试测',
    );
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _samples = picked;
      _results = null;
      _doneCount = 0;
      _error = null;
    });
  }

  Future<void> _runTest() async {
    if (_samples.isEmpty) return;
    setState(() {
      _running = true;
      _doneCount = 0;
      _error = null;
    });
    _cancelToken?.cancel('重新发起试测');
    final token = CancelToken();
    _cancelToken = token;
    try {
      final results = await ref
          .read(classificationPipelineProvider.notifier)
          .runDryRun(
            _samples,
            cancelToken: token,
            onProgress: (done, _) {
              if (!mounted) return;
              setState(() => _doneCount = done);
            },
          );
      if (!mounted) return;
      setState(() {
        _results = results;
        _running = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _running = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return LiquidGlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('效果试测')),
        body: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              GlassSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '选择 1~${AppDefaults.maxDryRunSamples} 张样图预览效果',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '仅用于预览分类与标题结果，不会改动你的相册索引和原文件',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                    const SizedBox(height: 12),
                    if (_samples.isNotEmpty) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final asset in _samples)
                            SizedBox(
                              width: 64,
                              height: 64,
                              child: AssetThumbnail(
                                mediaStoreId: asset.id,
                                size: 160,
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _running ? null : _pickSamples,
                          icon: const Icon(Icons.photo_library_outlined,
                              size: 18),
                          label: Text(_samples.isEmpty ? '选择图片' : '重选图片'),
                        ),
                        FilledButton.icon(
                          onPressed:
                              (_samples.isEmpty || _running) ? null : _runTest,
                          icon: _running
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.play_arrow_rounded, size: 18),
                          label: Text(
                            _running
                                ? '试测中 ($_doneCount/${_samples.length})…'
                                : '开始试测',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                GlassSurfaceCard(
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
              if (_results != null) ...[
                const SizedBox(height: 14),
                for (final item in _results!) ...[
                  _DryRunResultCard(result: item),
                  const SizedBox(height: 10),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DryRunResultCard extends StatelessWidget {
  const _DryRunResultCard({required this.result});

  final DryRunResult result;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GlassSurfaceCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            height: 72,
            child: AssetThumbnail(
              mediaStoreId: result.assetId,
              size: 200,
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  result.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 4),
                if (result.errorMessage != null)
                  Text(
                    '试测失败：${result.errorMessage}',
                    style: TextStyle(color: scheme.error),
                  )
                else ...[
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: result.isSensitiveBlocked
                              ? scheme.errorContainer
                              : scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          result.categoryName ?? '待归类',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: result.isSensitiveBlocked
                                ? scheme.onErrorContainer
                                : scheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                      if (result.confidence != null)
                        Text(
                          '${(result.confidence! * 100).toStringAsFixed(0)}%',
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      if (result.wasVerified)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.tertiaryContainer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '样图复判',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: scheme.onTertiaryContainer,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if ((result.modelName ?? '').isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      '模型：${result.modelName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                  if ((result.renamedPreview ?? '').isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      '命名预览：${result.renamedPreview}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ],
                  if ((result.reason ?? '').isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      '理由：${result.reason}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
