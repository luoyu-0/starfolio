import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';

/// 独立 StatefulWidget 弹窗，确保 TextEditingController 在关闭动画完成后安全 dispose，避免 `_dependents.isEmpty` 报错。
class SensitiveKeywordsSheet extends ConsumerStatefulWidget {
  const SensitiveKeywordsSheet({super.key});

  @override
  ConsumerState<SensitiveKeywordsSheet> createState() =>
      _SensitiveKeywordsSheetState();
}

class _SensitiveKeywordsSheetState
    extends ConsumerState<SensitiveKeywordsSheet> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '自定义敏感词',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              '照片 OCR 命中以下词汇时将拦截在本地，绝不上传云端。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    decoration: const InputDecoration(
                      hintText: '如：病历、合同、密码',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () {
                    final kw = _ctrl.text.trim();
                    if (kw.isEmpty || s.customSensitiveKeywords.contains(kw)) {
                      return;
                    }
                    ref.read(settingsProvider.notifier).update(
                          s.copyWith(
                            customSensitiveKeywords: [
                              ...s.customSensitiveKeywords,
                              kw,
                            ],
                          ),
                        );
                    _ctrl.clear();
                  },
                  child: const Text('添加'),
                ),
              ],
            ),
            if (s.customSensitiveKeywords.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final kw in s.customSensitiveKeywords)
                    InputChip(
                      label: Text(kw),
                      onDeleted: () {
                        final next = List<String>.from(
                          s.customSensitiveKeywords,
                        )..remove(kw);
                        ref.read(settingsProvider.notifier).update(
                              s.copyWith(customSensitiveKeywords: next),
                            );
                      },
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
