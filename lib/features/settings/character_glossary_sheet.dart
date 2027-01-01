import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:uuid/uuid.dart';

import '../../app/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/domain_models.dart';
import '../pipeline/classification_pipeline.dart';
import '../rules/gallery_picker_dialog.dart';

/// 打开「常驻角色词典」管理底部弹窗（列表、手动添加、选图 AI 提取、编辑、删除）。
Future<void> showCharacterGlossarySheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _CharacterGlossarySheet(),
  );
}

/// 打开「添加 / 编辑角色词典条目」弹窗。
/// 若传入 [initialAsset]，打开后会自动触发一次 AI 提取（作品不确定时写「未知」，外貌侧重跨换装核心特征）。
Future<bool?> showCharacterProfileEditorDialog(
  BuildContext context, {
  CharacterProfile? existing,
  AssetEntity? initialAsset,
  String? initialHintName,
}) {
  return showDialog<bool>(
    context: context,
    builder: (_) => _CharacterProfileEditorDialog(
      existing: existing,
      initialAsset: initialAsset,
      initialHintName: initialHintName,
    ),
  );
}

class _CharacterGlossarySheet extends ConsumerWidget {
  const _CharacterGlossarySheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final glossary = settings.characterGlossary;
    final customCategories =
        ref.watch(customCategoriesProvider).valueOrNull ?? const [];
    final categoryNameMap = <String, String>{
      for (final c in customCategories) c.id: c.name,
    };
    final activeExtractModel = settings.secondaryModel.trim().isNotEmpty
        ? settings.secondaryModel.trim()
        : settings.primaryModel.trim();
    final scheme = Theme.of(context).colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.82;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '常驻角色词典',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                '用于边缘角色、二创与原创 OC 精准命名与归类；服装背景等易变特征会自动降低权重，避免换装失配。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                '选图 AI 提取使用复判模型（当前：$activeExtractModel），可在设置中调整。',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.85),
                    ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  onPressed: () => showCharacterProfileEditorDialog(context),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('添加'),
                ),
              ),
              const Divider(height: 20),
              Expanded(
                child: glossary.isEmpty
                    ? Center(
                        child: Text(
                          '还没有记录常驻角色。\n可点击上方「添加」并在弹窗内选图 AI 提取，或在看图详情页一键「记入角色词典」。',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: glossary.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (ctx, index) {
                          final item = glossary[index];
                          final workText = item.work.trim();
                          final workLabel =
                              workText.isEmpty ? '未知' : workText;
                          final isUnknownWork = workLabel == '未知';
                          final boundCategoryName =
                              item.preferredCategoryId.trim().isNotEmpty
                                  ? categoryNameMap[
                                      item.preferredCategoryId.trim()]
                                  : null;

                          return Material(
                            color: scheme.surfaceContainerHighest
                                .withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(14),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                              item.name,
                                              style: Theme.of(ctx)
                                                  .textTheme
                                                  .bodyMedium
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                            ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 7,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: isUnknownWork
                                                    ? scheme
                                                        .surfaceContainerHigh
                                                    : scheme.primaryContainer,
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                workLabel,
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: isUnknownWork
                                                      ? scheme.onSurfaceVariant
                                                      : scheme
                                                          .onPrimaryContainer,
                                                ),
                                              ),
                                            ),
                                            if (boundCategoryName != null &&
                                                boundCategoryName.isNotEmpty)
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 7,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color:
                                                      scheme.tertiaryContainer,
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  '→ $boundCategoryName',
                                                  style: TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: scheme
                                                        .onTertiaryContainer,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        if (item.traits.trim().isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            item.traits.trim(),
                                            maxLines: 3,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(ctx)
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
                                  IconButton(
                                    tooltip: '编辑',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () =>
                                        showCharacterProfileEditorDialog(
                                      ctx,
                                      existing: item,
                                    ),
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 18,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: '删除',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => ref
                                        .read(settingsProvider.notifier)
                                        .deleteCharacterProfile(item.id),
                                    icon: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                      color: scheme.error,
                                    ),
                                  ),
                                ],
                              ),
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
}

class _CharacterProfileEditorDialog extends ConsumerStatefulWidget {
  const _CharacterProfileEditorDialog({
    this.existing,
    this.initialAsset,
    this.initialHintName,
  });

  final CharacterProfile? existing;
  final AssetEntity? initialAsset;
  final String? initialHintName;

  @override
  ConsumerState<_CharacterProfileEditorDialog> createState() =>
      _CharacterProfileEditorDialogState();
}

class _CharacterProfileEditorDialogState
    extends ConsumerState<_CharacterProfileEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _workCtrl;
  late final TextEditingController _traitsCtrl;
  late String _preferredCategoryId;

  bool _extracting = false;
  bool _saving = false;
  String? _extractError;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _workCtrl = TextEditingController(text: e?.work ?? '');
    _traitsCtrl = TextEditingController(text: e?.traits ?? '');
    _preferredCategoryId = e?.preferredCategoryId.trim() ?? '';

    if (e == null && widget.initialAsset != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _extractFromAssets(
            [widget.initialAsset!],
            hintName: widget.initialHintName,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _workCtrl.dispose();
    _traitsCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndExtract() async {
    final picked = await showGalleryAssetPicker(
      context: context,
      maxSelection: 3,
      title: '选择 1~3 张角色参考图',
    );
    if (picked.isEmpty || !mounted) return;
    await _extractFromAssets(picked, hintName: picked.first.title);
  }

  Future<void> _extractFromAssets(
    List<AssetEntity> assets, {
    String? hintName,
  }) async {
    setState(() {
      _extracting = true;
      _extractError = null;
    });
    try {
      final res = await ref
          .read(classificationPipelineProvider.notifier)
          .extractCharacterFromAssets(assets, hintName: hintName);
      if (!mounted) return;
      if (res.name.isNotEmpty) {
        _nameCtrl.text = res.name;
      }
      _workCtrl.text = res.work.trim().isEmpty ? '未知' : res.work.trim();
      if (res.traits.trim().isNotEmpty) {
        _traitsCtrl.text = res.traits.trim();
      }
      setState(() => _extracting = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _extracting = false;
        _extractError = '提取失败：$e';
      });
    }
  }

  Future<void> _pickPreferredCategory(
    List<CategoryRuleModel> customCategories,
    String currentId,
  ) async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final maxHeight = MediaQuery.sizeOf(ctx).height * 0.65;
        final scheme = Theme.of(ctx).colorScheme;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Text(
                  '选择优先归属分类',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  leading: Icon(
                    Icons.block_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                  title: const Text(
                    '不指定（仅辅助命名）',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  trailing: currentId.isEmpty
                      ? Icon(Icons.check_rounded, color: scheme.primary)
                      : null,
                  onTap: () => Navigator.of(ctx).pop(''),
                ),
                for (final cat in customCategories)
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    leading: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: Color(cat.colorValue),
                        shape: BoxShape.circle,
                      ),
                    ),
                    title: Text(
                      cat.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    trailing: currentId == cat.id
                        ? Icon(Icons.check_rounded, color: scheme.primary)
                        : null,
                    onTap: () => Navigator.of(ctx).pop(cat.id),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (chosen == null || !mounted) return;
    setState(() => _preferredCategoryId = chosen);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final workRaw = _workCtrl.text.trim();
      final profile = CharacterProfile(
        id: widget.existing?.id ?? const Uuid().v4(),
        name: _nameCtrl.text.trim(),
        work: workRaw.isEmpty ? '未知' : workRaw,
        traits: _traitsCtrl.text.trim(),
        preferredCategoryId: _preferredCategoryId,
        updatedAt: DateTime.now(),
      );
      await ref.read(settingsProvider.notifier).upsertCharacterProfile(profile);
      if (!mounted) return;
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已保存角色「${profile.name}」到词典')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    final scheme = Theme.of(context).colorScheme;
    final customCategories =
        ref.watch(customCategoriesProvider).valueOrNull ?? const [];
    final availableIds = {for (final c in customCategories) c.id};
    final effectiveCategoryId =
        availableIds.contains(_preferredCategoryId) ? _preferredCategoryId : '';
    final selectedCategory = effectiveCategoryId.isEmpty
        ? null
        : customCategories.firstWhere((c) => c.id == effectiveCategoryId);
    final g = StarfolioGlassTheme.of(context);

    return AlertDialog(
      title: Text(isEdit ? '编辑角色词典' : '记入角色词典'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton.icon(
                  onPressed: _extracting ? null : _pickAndExtract,
                  icon: _extracting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome_outlined, size: 17),
                  label: Text(
                    _extracting ? '正在提取核心外貌与作品…' : '从相册选图 AI 提取（≤3 张）',
                  ),
                ),
                if (_extractError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _extractError!,
                    style: TextStyle(fontSize: 12, color: scheme.error),
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: '角色名称 *',
                    hintText: '例如：空崎日奈、千夏、Gemini猫娘',
                    isDense: true,
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? '请输入角色名称' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _workCtrl,
                  decoration: const InputDecoration(
                    labelText: '所属作品（选填）',
                    hintText: '如蔚蓝档案；原创OC/不确定请填「未知」',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                if (customCategories.isNotEmpty) ...[
                  Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _pickPreferredCategory(
                        customCategories,
                        effectiveCategoryId,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: g.isDark
                              ? const Color(0x14FFFFFF)
                              : const Color(0xB8FFFFFF),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: scheme.outline),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '优先归属分类（选填）',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                if (selectedCategory != null) ...[
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: Color(selectedCategory.colorValue),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Expanded(
                                  child: Text(
                                    selectedCategory?.name ?? '不指定（仅辅助命名）',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ),
                                Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 20,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      '命中该角色特征时优先归入指定相簿（如 AI形象）',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                TextFormField(
                  controller: _traitsCtrl,
                  minLines: 2,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: '核心外貌特征（侧重不易更换特征）',
                    hintText: '如：白发紫瞳、黑色小角、光环（尽量少写衣服）',
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? '保存中…' : '保存'),
        ),
      ],
    );
  }
}
