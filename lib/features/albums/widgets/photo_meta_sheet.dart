import 'package:flutter/material.dart';

import '../../../core/constants/system_categories.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/naming_formatter.dart';
import '../../../data/models/domain_models.dart';
import 'collapsible_ocr_section.dart';

/// 照片/视频详情与 AI 信息底部抽屉。
class PhotoMetaSheet extends StatelessWidget {
  const PhotoMetaSheet({
    super.key,
    required this.photo,
    required this.namingTemplate,
    this.reclassifyFeedback,
    this.reclassifyOk,
    required this.onPlayVideo,
    required this.onOpenFolder,
    required this.onChooseFolderOpener,
    this.onEditSuggestedTitle,
  });

  final PhotoWithClassification photo;
  final String namingTemplate;
  final String? reclassifyFeedback;
  final bool? reclassifyOk;
  final VoidCallback onPlayVideo;
  final VoidCallback onOpenFolder;
  final VoidCallback onChooseFolderOpener;
  final VoidCallback? onEditSuggestedTitle;

  @override
  Widget build(BuildContext context) {
    final isVideo = photo.isVideo;
    final isTrashed = photo.isTrashed;
    final trimmedPrivacyReason = photo.privacyHitReason.trim();
    final showPrivacyReason = trimmedPrivacyReason.isNotEmpty ||
        photo.status == PhotoStatus.excluded ||
        photo.status == PhotoStatus.sensitive;
    final privacyReasonText = trimmedPrivacyReason.isNotEmpty
        ? trimmedPrivacyReason
        : '命中系统路径或排除相册规则';
    final renamedPreview = isVideo
        ? photo.displayName
        : NamingFormatter.formatFileName(
            template: namingTemplate,
            categoryName:
                photo.categoryName ?? SystemCategories.uncategorizedName,
            suggestedTitle: photo.suggestedName ?? photo.displayName,
            originalFileName: photo.displayName,
            dateTaken: photo.dateTaken,
            dateModified: photo.dateModified,
          );
    final catColor = Color(
      isVideo
          ? SystemCategories.videosColor
          : (photo.categoryColorValue ?? SystemCategories.uncategorizedColor),
    );
    final sizeText = AppFormatters.formatBytes(
      photo.fileSize,
      zeroLabel: '未知',
      showBytesUnit: false,
      kbDecimals: 0,
      mbDecimals: 2,
      showGb: false,
    );

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isVideo ? '视频详情' : '照片详情与 AI 信息',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                if (isTrashed)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(SystemCategories.trashColor)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const Text(
                      '回收站',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Color(SystemCategories.trashColor),
                      ),
                    ),
                  )
                else if (!isVideo && photo.isManualOverride)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: catColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '已手动确认',
                      style: TextStyle(fontSize: 11, color: catColor),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (isVideo) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: catColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      SystemCategories.videosName,
                      style: TextStyle(
                        color: catColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (photo.durationMs > 0)
                    Text(
                      '时长 ${AppFormatters.formatDurationMs(photo.durationMs)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
              if (!isTrashed) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  onPressed: onPlayVideo,
                  icon: const Icon(Icons.play_arrow_rounded, size: 17),
                  label: const Text(
                    '播放视频',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ] else ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: catColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      photo.categoryName ?? SystemCategories.uncategorizedName,
                      style: TextStyle(
                        color: catColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (photo.confidence != null && photo.confidence! > 0)
                    Text(
                      '把握度 ${(photo.confidence! * 100).toStringAsFixed(0)}%',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ],
            if (reclassifyFeedback != null &&
                reclassifyFeedback!.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Builder(
                builder: (context) {
                  final scheme = Theme.of(context).colorScheme;
                  final isOk = reclassifyOk ?? true;
                  final accent = isOk ? scheme.primary : scheme.error;
                  final isDark =
                      Theme.of(context).brightness == Brightness.dark;
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: isDark ? 0.16 : 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: accent.withValues(alpha: isDark ? 0.34 : 0.22),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isOk
                              ? Icons.check_circle_outline_rounded
                              : Icons.info_outline_rounded,
                          size: 15,
                          color: accent,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            reclassifyFeedback!.trim(),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: scheme.onSurface.withValues(
                                    alpha: 0.88,
                                  ),
                                ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
            if (showPrivacyReason) ...[
              const SizedBox(height: 12),
              Builder(
                builder: (context) {
                  final scheme = Theme.of(context).colorScheme;
                  final isDark =
                      Theme.of(context).brightness == Brightness.dark;
                  final isSensitive =
                      photo.status == PhotoStatus.sensitive ||
                          photo.privacyFlag;
                  final accent = Color(
                    isSensitive
                        ? SystemCategories.duplicatesColor
                        : SystemCategories.excludedColor,
                  );
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: isDark ? 0.16 : 0.09),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: accent.withValues(alpha: isDark ? 0.34 : 0.24),
                        width: 0.9,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            isSensitive
                                ? Icons.privacy_tip_outlined
                                : Icons.visibility_off_outlined,
                            size: 17,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '隐私/排除原因',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelMedium
                                    ?.copyWith(
                                      color: accent,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                              const SizedBox(height: 3),
                              SelectableText(
                                privacyReasonText,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: scheme.onSurface.withValues(
                                        alpha: 0.88,
                                      ),
                                      height: 1.35,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
            const SizedBox(height: 14),
            PhotoDetailInfoRow(
              label: isVideo ? '文件名' : '原文件名',
              value: photo.displayName,
            ),
            if (!isVideo) ...[
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: PhotoDetailInfoRow(
                      label: '智能标题',
                      value: photo.displayTitle,
                    ),
                  ),
                  if (onEditSuggestedTitle != null)
                    IconButton(
                      tooltip: '编辑智能标题',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 30,
                        minHeight: 30,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: onEditSuggestedTitle,
                      icon: Icon(
                        Icons.edit_outlined,
                        size: 16,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              PhotoDetailInfoRow(label: '命名预览', value: renamedPreview),
            ] else ...[
              const SizedBox(height: 6),
              PhotoDetailInfoRow(
                label: '视频时长',
                value: photo.durationMs > 0
                    ? AppFormatters.formatDurationMs(photo.durationMs)
                    : '未知',
              ),
              const SizedBox(height: 6),
              PhotoDetailInfoRow(
                label: '媒体类型',
                value: photo.mimeType.isEmpty ? 'video/*' : photo.mimeType,
              ),
            ],
            const SizedBox(height: 6),
            PhotoDetailInfoRow(
              label: '尺寸大小',
              value:
                  '${photo.width > 0 ? '${photo.width}×${photo.height}' : '未知'} · $sizeText',
            ),
            if (isTrashed && photo.deletedAt != null) ...[
              const SizedBox(height: 6),
              PhotoDetailInfoRow(
                label: '删除时间',
                value: AppFormatters.formatDateTimeMinute(photo.deletedAt!),
              ),
            ],
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 72,
                  child: Text(
                    '所在文件夹',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ),
                Expanded(
                  child: photo.relativePath.trim().isEmpty
                      ? Text(
                          '—',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        )
                      : InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: onOpenFolder,
                          onLongPress: onChooseFolderOpener,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  photo.relativePath,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                        decoration: TextDecoration.underline,
                                        decorationColor: Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: 0.55),
                                      ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.open_in_new_rounded,
                                size: 13,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
            if (!isVideo && (photo.reason ?? '').isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                '归类说明',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 4),
              Text(photo.reason!),
            ],
            if (!isVideo && photo.tags.isNotEmpty) ...[
              const SizedBox(height: 10),
              Builder(
                builder: (context) {
                  final scheme = Theme.of(context).colorScheme;
                  final isDark =
                      Theme.of(context).brightness == Brightness.dark;
                  return Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final tag in photo.tags)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3.5,
                          ),
                          decoration: BoxDecoration(
                            color: catColor.withValues(
                              alpha: isDark ? 0.16 : 0.08,
                            ),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(
                              color: catColor.withValues(
                                alpha: isDark ? 0.28 : 0.16,
                              ),
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '#',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: catColor.withValues(
                                    alpha: isDark ? 0.85 : 0.72,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 2),
                              Text(
                                tag,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: scheme.onSurface.withValues(
                                    alpha: 0.88,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
            if (!isVideo) ...[
              const Divider(height: 24),
              CollapsibleOcrSection(ocrText: photo.ocrText),
            ],
          ],
        ),
      ),
    );
  }
}

/// 详情抽屉键值对行。
class PhotoDetailInfoRow extends StatelessWidget {
  const PhotoDetailInfoRow({
    super.key,
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ),
        Expanded(
          child: SelectableText(
            value.isEmpty ? '—' : value,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
        ),
      ],
    );
  }
}
