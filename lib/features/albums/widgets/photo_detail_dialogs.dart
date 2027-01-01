import 'package:flutter/material.dart';

import '../../../core/utils/media_path_guard.dart';
import '../../../core/utils/naming_formatter.dart';
import '../../../data/services/physical_organizer_service.dart';
import '../../../shared/widgets/asset_thumbnail.dart';

/// 媒体详情页底部悬浮动作胶囊按钮。
class ViewerActionButton extends StatelessWidget {
  const ViewerActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
    this.selected = false,
    this.darkSurface = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool destructive;
  final bool selected;
  final bool darkSurface;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = darkSurface
        ? (destructive ? const Color(0xFFFF6B6B) : Colors.white)
        : (destructive ? scheme.error : scheme.onSurface);
    final isDark =
        darkSurface || Theme.of(context).brightness == Brightness.dark;
    final selectedBg = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.black.withValues(alpha: 0.08);
    return Expanded(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: selected ? selectedBg : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: onTap == null ? fg.withValues(alpha: 0.45) : fg,
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: onTap == null ? fg.withValues(alpha: 0.45) : fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 媒体详情页右上角更多菜单单项。
class MoreMenuTile extends StatelessWidget {
  const MoreMenuTile({
    super.key,
    required this.icon,
    required this.label,
    this.subtitle,
    required this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.loading = false,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool enabled;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = enabled
        ? scheme.onSurface
        : scheme.onSurface.withValues(alpha: 0.42);
    return InkWell(
      onTap: enabled ? onTap : null,
      onLongPress: enabled ? onLongPress : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Row(
            children: [
              if (loading)
                SizedBox(
                  width: 20,
                  height: 20,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.primary,
                    ),
                  ),
                )
              else
                Icon(icon, size: 20, color: fg),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        color: fg,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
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

/// 现场纠偏“教 AI”悬浮条数据模型。
class TeachAiPrompt {
  TeachAiPrompt({
    required this.photoId,
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  }) : id = DateTime.now().microsecondsSinceEpoch;

  final int id;
  final String photoId;
  final IconData icon;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;
}

/// 编辑 AI 智能标题对话框。
class EditAiTitleDialog extends StatefulWidget {
  const EditAiTitleDialog({super.key, required this.initialTitle});

  final String initialTitle;

  @override
  State<EditAiTitleDialog> createState() => _EditAiTitleDialogState();
}

class _EditAiTitleDialogState extends State<EditAiTitleDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) return;
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final canSubmit = _controller.text.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('编辑智能标题'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '修改后的标题会同步更新本地搜索索引，并保留为人工确认结果。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            maxLength: 60,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: '智能标题',
              hintText: '输入更准确的角色名、场景或主题',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: canSubmit ? _submit : null,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

/// 磁盘文件改名对话框（自动保留原扩展名）。
class RenameMediaDialog extends StatefulWidget {
  const RenameMediaDialog({
    super.key,
    required this.initialStem,
    required this.preservedExtension,
    required this.isVideo,
  });

  final String initialStem;
  final String preservedExtension;
  final bool isVideo;

  @override
  State<RenameMediaDialog> createState() => _RenameMediaDialogState();
}

class _RenameMediaDialogState extends State<RenameMediaDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialStem);
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initialStem.length,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = _controller.text.trim();
    final sanitized = NamingFormatter.sanitizeSegment(raw, fallback: '');
    if (raw.isEmpty || sanitized.isEmpty) {
      setState(() => _errorText = '请输入包含有效字符的文件名');
      return;
    }
    Navigator.of(context).pop(raw);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasExt = widget.preservedExtension.isNotEmpty;

    return AlertDialog(
      title: const Text('修改文件名'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) {
                      if (_errorText != null) {
                        setState(() => _errorText = null);
                      }
                    },
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: '新文件名',
                      hintText: '输入文件名（不含扩展名）',
                      errorText: _errorText,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                if (hasExt) ...[
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        widget.preservedExtension,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Text(
              hasExt
                  ? '将直接修改磁盘原文件名并自动保留扩展名 ${widget.preservedExtension}，记录可随时在整理账本中撤销。'
                  : '将直接修改磁盘原文件名，记录会写入整理账本，可随时一键撤销。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('确认修改'),
        ),
      ],
    );
  }
}

/// 物理移动候选目标目录模型。
class FolderCandidate {
  const FolderCandidate({
    required this.name,
    required this.relativePath,
    required this.assetCount,
    required this.sampleMediaStoreId,
    required this.isCategoryPreset,
  });

  final String name;
  final String relativePath;
  final int assetCount;
  final String sampleMediaStoreId;
  final bool isCategoryPreset;
}

/// 物理移动目标文件夹选择底部抽屉。
class MoveTargetFolderSheet extends StatefulWidget {
  const MoveTargetFolderSheet({
    super.key,
    required this.candidates,
    required this.currentRelativeFolderLower,
  });

  final List<FolderCandidate> candidates;
  final String currentRelativeFolderLower;

  @override
  State<MoveTargetFolderSheet> createState() => _MoveTargetFolderSheetState();
}

class _MoveTargetFolderSheetState extends State<MoveTargetFolderSheet> {
  Future<void> _createNewFolder() async {
    final created = await showDialog<String>(
      context: context,
      builder: (_) => const _NewFolderDialog(),
    );
    if (created == null || created.trim().isEmpty || !mounted) return;
    Navigator.of(context).pop(created.trim());
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '物理移动到文件夹',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _createNewFolder,
                    icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                    label: const Text('新建文件夹'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                itemCount: widget.candidates.length,
                itemBuilder: (ctx, index) {
                  final item = widget.candidates[index];
                  final isCurrent = item.relativePath.toLowerCase() ==
                      widget.currentRelativeFolderLower;
                  return ListTile(
                    enabled: !isCurrent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: item.sampleMediaStoreId.trim().isNotEmpty
                            ? AssetThumbnail(
                                mediaStoreId: item.sampleMediaStoreId,
                                size: 120,
                                fit: BoxFit.cover,
                              )
                            : DecoratedBox(
                                decoration: BoxDecoration(
                                  color: scheme.primaryContainer
                                      .withValues(alpha: 0.65),
                                ),
                                child: Icon(
                                  Icons.folder_outlined,
                                  color: scheme.primary,
                                  size: 22,
                                ),
                              ),
                      ),
                    ),
                    title: Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      item.relativePath,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                    trailing: isCurrent
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              '当前所在',
                              style: Theme.of(ctx).textTheme.labelSmall,
                            ),
                          )
                        : Text(
                            item.assetCount > 0
                                ? '${item.assetCount} 张'
                                : (item.isCategoryPreset ? '分类目录' : ''),
                            style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                    onTap: isCurrent
                        ? null
                        : () => Navigator.of(ctx).pop(item.relativePath),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NewFolderDialog extends StatefulWidget {
  const _NewFolderDialog();

  @override
  State<_NewFolderDialog> createState() => _NewFolderDialogState();
}

class _NewFolderDialogState extends State<_NewFolderDialog> {
  final _ctrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = _ctrl.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = '请输入文件夹名称或相对路径');
      return;
    }
    final sanitized = PhysicalOrganizerService.sanitizeTargetRelativeFolder(
      raw.contains('/') || raw.contains('\\') ? raw : 'Pictures/$raw',
    );
    if (sanitized.isEmpty ||
        MediaPathGuard.isAppOrCacheResourcePath(sanitized, sanitized)) {
      setState(() => _error = '路径无效或不允许使用应用缓存目录');
      return;
    }
    Navigator.of(context).pop(sanitized);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('新建目标文件夹'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: InputDecoration(
          labelText: '文件夹名称或相对路径',
          hintText: '例如：收藏壁纸 或 Pictures/壁纸',
          helperText: '仅输入名称时默认创建于 Pictures/ 下',
          errorText: _error,
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('移动至此'),
        ),
      ],
    );
  }
}
