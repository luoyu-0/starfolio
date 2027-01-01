import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/widgets/app_toast.dart';

/// 图片离线识别 OCR 文本区：统一整块简洁展示，支持长按自由划词、一键折叠与全文复制。
class CollapsibleOcrSection extends StatefulWidget {
  const CollapsibleOcrSection({super.key, required this.ocrText});

  final String ocrText;

  @override
  State<CollapsibleOcrSection> createState() => _CollapsibleOcrSectionState();
}

class _CollapsibleOcrSectionState extends State<CollapsibleOcrSection> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final normalizedText =
        widget.ocrText.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
    final hasText = normalizedText.isNotEmpty;
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final runeCount = normalizedText.runes.length;
    final animDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: hasText
                    ? () => setState(() => _expanded = !_expanded)
                    : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          '图片文字（离线识别）',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (hasText) ...[
                        const SizedBox(width: 6),
                        Text(
                          _expanded ? '收起' : '展开',
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                        Icon(
                          _expanded
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 18,
                          color: scheme.primary,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            if (hasText)
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: normalizedText));
                  showAppSnackBar(context, '已复制文字');
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text(
                  '复制文字',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (!hasText)
          SelectableText(
            '（未识别到明显文字）',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          )
        else
          AnimatedSize(
            duration: animDuration,
            alignment: Alignment.topCenter,
            child: _expanded
                ? Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest.withValues(
                        alpha: isDark ? 0.36 : 0.50,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: SelectableText(
                      normalizedText,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            height: 1.48,
                          ),
                    ),
                  )
                : InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _expanded = true),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        '已收起 · 共 $runeCount 字，点击展开',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ),
                  ),
          ),
      ],
    );
  }
}
