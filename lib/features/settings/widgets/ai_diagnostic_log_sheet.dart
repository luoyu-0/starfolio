import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/services/ai_trace_logger.dart';
import '../../../shared/widgets/app_toast.dart';

/// 开发者 AI 脱敏诊断日志查看、复制与清空弹窗。
class AiDiagnosticLogSheet extends ConsumerStatefulWidget {
  const AiDiagnosticLogSheet({super.key});

  @override
  ConsumerState<AiDiagnosticLogSheet> createState() =>
      _AiDiagnosticLogSheetState();
}

class _AiDiagnosticLogSheetState extends ConsumerState<AiDiagnosticLogSheet> {
  bool _loading = true;
  AiTraceLogStats? _stats;
  List<Map<String, dynamic>> _entries = const [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final logger = ref.read(aiTraceLoggerProvider);
    final stats = await logger.getStats();
    final entries = await logger.readRecentEntries(limit: 100);
    if (!mounted) return;
    setState(() {
      _stats = stats;
      _entries = entries;
      _loading = false;
    });
  }

  Future<void> _copyAllJsonl() async {
    final raw = await ref.read(aiTraceLoggerProvider).readRawJsonl();
    if (!mounted) return;
    if (raw.trim().isEmpty) {
      showAppSnackBar(context, '当前没有可复制的诊断日志');
      return;
    }
    await Clipboard.setData(ClipboardData(text: raw));
    if (!mounted) return;
    showAppSnackBar(context, '已复制全部 JSONL 诊断日志到剪贴板');
  }

  Future<void> _clearAll() async {
    await ref.read(aiTraceLoggerProvider).clear();
    if (!mounted) return;
    setState(() => _loading = true);
    await _reload();
    if (!mounted) return;
    showAppSnackBar(context, '已清空诊断日志');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.8;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'AI 诊断日志（本地脱敏）',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                _stats == null
                    ? '正在统计…'
                    : '共 ${_stats!.entryCount} 条 · ${AppFormatters.formatBytes(_stats!.fileSizeBytes)}（最多滚动保留 ${AiTraceLogger.defaultMaxEntries} 条）',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              if (_stats != null && _stats!.filePath.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  _stats!.filePath,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilledButton.icon(
                    onPressed: _copyAllJsonl,
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('复制全部 JSONL'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _reload,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('刷新'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _clearAll,
                    icon: const Icon(Icons.delete_outline_rounded, size: 16),
                    label: const Text('清空'),
                  ),
                ],
              ),
              const Divider(height: 18),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _entries.isEmpty
                        ? Center(
                            child: Text(
                              '暂无诊断日志。\n开启「开发者 AI 诊断日志」后执行试测或分类即可记录。',
                              textAlign: TextAlign.center,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          )
                        : ListView.separated(
                            itemCount: _entries.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 6),
                            itemBuilder: (ctx, index) {
                              final item = _entries[index];
                              final stage = item['stage']?.toString() ?? '-';
                              final photoName =
                                  item['photo_name']?.toString() ?? '';
                              final model = item['model']?.toString() ?? '';
                              final latency = item['latency_ms'];
                              final error = item['error']?.toString();
                              final parsed = item['parsed'];
                              final conf =
                                  parsed is Map ? parsed['confidence'] : null;
                              final title = [
                                stage,
                                if (photoName.isNotEmpty) photoName,
                              ].join(' · ');
                              final subtitle = [
                                if (model.isNotEmpty) model,
                                if (conf != null) '置信度 $conf',
                                if (latency != null) '${latency}ms',
                                if (error != null && error.isNotEmpty) '异常',
                              ].join(' · ');

                              return Material(
                                color: scheme.surfaceContainerHighest
                                    .withValues(alpha: 0.45),
                                borderRadius: BorderRadius.circular(12),
                                child: ExpansionTile(
                                  tilePadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 2,
                                  ),
                                  childrenPadding: const EdgeInsets.fromLTRB(
                                    12,
                                    0,
                                    12,
                                    10,
                                  ),
                                  shape: const Border(),
                                  title: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(ctx)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  subtitle: subtitle.isNotEmpty
                                      ? Text(
                                          subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(ctx)
                                              .textTheme
                                              .labelSmall,
                                        )
                                      : null,
                                  children: [
                                    if (item['verify_trigger_reason'] != null)
                                      _buildTraceField(
                                        ctx,
                                        '复判触发',
                                        '${item['verify_trigger_reason']} ${item['verify_candidates'] ?? ''}',
                                      ),
                                    if (item['hit_reason'] != null)
                                      _buildTraceField(
                                        ctx,
                                        '拦截类型',
                                        item['hit_reason'].toString(),
                                      ),
                                    if (item['user_prompt'] != null)
                                      _buildTraceField(
                                        ctx,
                                        'User Prompt',
                                        item['user_prompt'].toString(),
                                      ),
                                    if (item['raw_response'] != null)
                                      _buildTraceField(
                                        ctx,
                                        'Raw Response',
                                        item['raw_response'].toString(),
                                      ),
                                    if (parsed is Map)
                                      _buildTraceField(
                                        ctx,
                                        'Parsed',
                                        const JsonEncoder.withIndent('  ')
                                            .convert(parsed),
                                      ),
                                    if (error != null && error.isNotEmpty)
                                      _buildTraceField(ctx, 'Error', error),
                                  ],
                                ),
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTraceField(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 2),
          SelectableText(
            value,
            style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
          ),
        ],
      ),
    );
  }
}
