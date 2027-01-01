import 'package:flutter/material.dart';

import '../../../data/services/native_file_ops_service.dart';
import '../../../shared/widgets/liquid_glass.dart';

/// 定位文件夹应用选择结果。
class FolderOpenerPickResult {
  const FolderOpenerPickResult({
    required this.option,
    required this.setAsDefault,
  });

  final FolderOpenerOption option;
  final bool setAsDefault;
}

/// 定位文件夹外部应用选择弹窗。
class FolderOpenerPickerSheet extends StatefulWidget {
  const FolderOpenerPickerSheet({
    super.key,
    required this.folderPath,
    required this.options,
    required this.currentDefaultId,
    required this.onCopyPath,
    required this.onClearDefault,
  });

  final String folderPath;
  final List<FolderOpenerOption> options;
  final String currentDefaultId;
  final VoidCallback onCopyPath;
  final Future<void> Function() onClearDefault;

  @override
  State<FolderOpenerPickerSheet> createState() =>
      _FolderOpenerPickerSheetState();
}

class _FolderOpenerPickerSheetState extends State<FolderOpenerPickerSheet> {
  late bool _setAsDefault;
  late String _activeDefaultId;

  @override
  void initState() {
    super.initState();
    _activeDefaultId = widget.currentDefaultId.trim();
    _setAsDefault = false;
  }

  Widget _buildAppIcon(BuildContext context, FolderOpenerOption opt) {
    final scheme = Theme.of(context).colorScheme;
    final isMt = opt.isMtManager;
    final isSystem = opt.isSystemChooser;
    final bytes = opt.iconBytes;

    if (bytes != null && bytes.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: Image.memory(
          bytes,
          width: 40,
          height: 40,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _buildFallbackIcon(scheme, isMt, isSystem),
        ),
      );
    }
    return _buildFallbackIcon(scheme, isMt, isSystem);
  }

  Widget _buildFallbackIcon(ColorScheme scheme, bool isMt, bool isSystem) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: isMt
            ? scheme.primary.withValues(alpha: 0.16)
            : scheme.surfaceContainerHighest.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(
        isMt
            ? Icons.my_location_rounded
            : (isSystem ? Icons.apps_rounded : Icons.folder_open_rounded),
        size: 20,
        color: isMt ? scheme.primary : scheme.onSurfaceVariant,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = widget.options.isEmpty
        ? const [FolderOpenerOption.systemChooserFallback]
        : widget.options;
    final hasDefault = _activeDefaultId.isNotEmpty;

    return SafeArea(
      child: Center(
        heightFactor: 1.0,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 540,
              maxHeight: MediaQuery.sizeOf(context).height * 0.76,
            ),
            child: LiquidGlassSurface(
              borderRadius: BorderRadius.circular(28),
              blurSigma: 16,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.32),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '选择应用定位文件位置',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.folderPath,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: '复制路径',
                        onPressed: widget.onCopyPath,
                        icon: const Icon(Icons.copy_rounded, size: 19),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (ctx, index) {
                        final opt = items[index];
                        final isMt = opt.isMtManager;
                        final isDefault =
                            hasDefault && opt.id == _activeDefaultId;
                        final subtitleText = opt.subtitle.trim().isNotEmpty
                            ? opt.subtitle.trim()
                            : (isMt
                                ? '官方适配 · 直达高亮定位'
                                : opt.packageName.trim());

                        return Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => Navigator.of(ctx).pop(
                              FolderOpenerPickResult(
                                option: opt,
                                setAsDefault: _setAsDefault,
                              ),
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: (isDefault || isMt)
                                    ? scheme.primary.withValues(
                                        alpha: isDefault ? 0.14 : 0.09,
                                      )
                                    : scheme.surface.withValues(alpha: 0.36),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: (isDefault || isMt)
                                      ? scheme.primary.withValues(
                                          alpha: isDefault ? 0.45 : 0.28,
                                        )
                                      : scheme.outlineVariant
                                          .withValues(alpha: 0.45),
                                  width: isDefault ? 1.1 : 0.9,
                                ),
                              ),
                              child: Row(
                                children: [
                                  _buildAppIcon(context, opt),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                opt.label,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodyMedium
                                                    ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                              ),
                                            ),
                                            if (isDefault) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 1.5,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: scheme.primary,
                                                  borderRadius:
                                                      BorderRadius.circular(99),
                                                ),
                                                child: Text(
                                                  '当前默认',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: scheme.onPrimary,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        if (subtitleText.isNotEmpty) ...[
                                          const SizedBox(height: 3),
                                          if (isMt)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 7,
                                                vertical: 1.5,
                                              ),
                                              decoration: BoxDecoration(
                                                color: scheme.primary
                                                    .withValues(alpha: 0.14),
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                              ),
                                              child: Text(
                                                subtitleText,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: scheme.primary,
                                                ),
                                              ),
                                            )
                                          else
                                            Text(
                                              subtitleText,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    color:
                                                        scheme.onSurfaceVariant,
                                                  ),
                                            ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    size: 20,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: 0.34),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.42),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () =>
                                setState(() => _setAsDefault = !_setAsDefault),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: Checkbox(
                                      value: _setAsDefault,
                                      visualDensity: VisualDensity.compact,
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      onChanged: (v) => setState(
                                        () => _setAsDefault = v == true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '设为默认，下次直接打开',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (hasDefault)
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                            ),
                            onPressed: () async {
                              await widget.onClearDefault();
                              if (!mounted) return;
                              setState(() => _activeDefaultId = '');
                            },
                            child: const Text(
                              '改为每次询问',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
