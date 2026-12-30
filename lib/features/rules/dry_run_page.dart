import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../data/models/domain_models.dart';
import '../../shared/widgets/asset_thumbnail.dart';
import '../../shared/widgets/section_card.dart';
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
  String? _error;

  Future<void> _pickSamples() async {
    final picked = await showGalleryAssetPicker(
      context: context,
      maxSelection: 5,
      title: '选择 1~5 张样图试测',
    );
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _samples = picked;
      _results = null;
      _error = null;
    });
  }

  Future<void> _runTest() async {
    if (_samples.isEmpty) return;
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final results = await ref
          .read(classificationPipelineProvider.notifier)
          .runDryRun(_samples);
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
    return Scaffold(
      appBar: AppBar(title: const Text('Dry-Run 规则试测')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SectionCard(
              title: '选择样图（1~5 张）',
              subtitle: '试测结果不会写入正式索引，也不会改动原文件',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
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
                        icon: const Icon(Icons.photo_library_outlined, size: 18),
                        label: Text(_samples.isEmpty ? '选择试测图片' : '重选图片'),
                      ),
                      FilledButton.icon(
                        onPressed: (_samples.isEmpty || _running)
                            ? null
                            : _runTest,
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
                        label: Text(_running ? '试测中…' : '开始试测'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ),
            ],
            if (_results != null) ...[
              const SizedBox(height: 16),
              for (final item in _results!) ...[
                _DryRunResultCard(result: item),
                const SizedBox(height: 10),
              ],
            ],
          ],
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
    return Card(
      child: Padding(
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
                borderRadius: BorderRadius.circular(10),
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
                            result.categoryName ?? '未分类',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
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
                      ],
                    ),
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
                    if (result.tags.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final t in result.tags)
                            Text(
                              '#$t',
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.primary,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
