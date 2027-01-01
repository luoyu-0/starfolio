import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../data/services/native_file_ops_service.dart';
import '../../../shared/widgets/app_toast.dart';

/// 文件定位方式配置弹窗：支持切回「每次手动选择」或将任意已安装文件管理器设为默认。
class DefaultFolderOpenerSheet extends ConsumerStatefulWidget {
  const DefaultFolderOpenerSheet({super.key});

  @override
  ConsumerState<DefaultFolderOpenerSheet> createState() =>
      _DefaultFolderOpenerSheetState();
}

class _DefaultFolderOpenerSheetState
    extends ConsumerState<DefaultFolderOpenerSheet> {
  bool _loading = true;
  List<FolderOpenerOption> _options = const [];

  @override
  void initState() {
    super.initState();
    _loadOpeners();
  }

  Future<void> _loadOpeners() async {
    final options = await ref
        .read(nativeFileOpsServiceProvider)
        .queryFolderOpeners(folderPath: 'Pictures');
    if (!mounted) return;
    setState(() {
      _options = options;
      _loading = false;
    });
  }

  Widget _buildIcon(BuildContext context, FolderOpenerOption opt) {
    final scheme = Theme.of(context).colorScheme;
    final bytes = opt.iconBytes;
    if (bytes != null && bytes.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.memory(
          bytes,
          width: 36,
          height: 36,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _fallbackIcon(scheme, opt),
        ),
      );
    }
    return _fallbackIcon(scheme, opt);
  }

  Widget _fallbackIcon(ColorScheme scheme, FolderOpenerOption opt) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: opt.isMtManager
            ? scheme.primary.withValues(alpha: 0.16)
            : scheme.surfaceContainerHighest.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(
        opt.isMtManager
            ? Icons.my_location_rounded
            : (opt.isSystemChooser
                ? Icons.apps_rounded
                : Icons.folder_open_rounded),
        size: 19,
        color: opt.isMtManager ? scheme.primary : scheme.onSurfaceVariant,
      ),
    );
  }

  Future<void> _select(String id, String label) async {
    final current = ref.read(settingsProvider);
    await ref.read(settingsProvider.notifier).update(
          current.copyWith(
            defaultFolderOpenerId: id,
            defaultFolderOpenerLabel: label,
          ),
        );
    if (!mounted) return;
    Navigator.of(context).pop();
    showAppSnackBar(
      context,
      id.isEmpty ? '已切换为：每次手动选择' : '已将「$label」设为默认文件定位方式',
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final settings = ref.watch(settingsProvider);
    final activeId = settings.defaultFolderOpenerId.trim();
    final maxHeight = MediaQuery.sizeOf(context).height * 0.76;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '文件定位方式',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                '设为默认后，点击「定位文件所在位置」将直接跳转；长按按钮仍可临时重选。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      leading: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.touch_app_rounded,
                          size: 19,
                          color: scheme.primary,
                        ),
                      ),
                      title: const Text(
                        '每次手动选择',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text('定位文件时弹出已安装应用列表'),
                      trailing: activeId.isEmpty
                          ? Icon(Icons.check_rounded, color: scheme.primary)
                          : null,
                      onTap: () => _select('', ''),
                    ),
                    const Divider(height: 14),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 20),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else
                      for (final opt in _options)
                        ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          leading: _buildIcon(context, opt),
                          title: Text(
                            opt.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: opt.subtitle.trim().isNotEmpty
                              ? Text(
                                  opt.subtitle.trim(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                )
                              : null,
                          trailing: activeId == opt.id
                              ? Icon(Icons.check_rounded, color: scheme.primary)
                              : null,
                          onTap: () => _select(opt.id, opt.label),
                        ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
