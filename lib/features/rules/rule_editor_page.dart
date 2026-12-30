import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../data/models/domain_models.dart';
import '../pipeline/classification_pipeline.dart';
import 'gallery_picker_dialog.dart';

class RuleEditorPage extends ConsumerStatefulWidget {
  const RuleEditorPage({super.key, this.existing});

  final CategoryRuleModel? existing;

  @override
  ConsumerState<RuleEditorPage> createState() => _RuleEditorPageState();
}

class _RuleEditorPageState extends ConsumerState<RuleEditorPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _negativeHintController;
  late final TextEditingController _anchorController;
  late final TextEditingController _targetFolderController;

  late int _colorValue;
  late bool _enabled;
  late List<String> _referenceImages;
  bool _targetFolderManuallyEdited = false;
  bool _saving = false;
  bool _extractingAnchor = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameController = TextEditingController(text: e?.name ?? '');
    _descriptionController = TextEditingController(text: e?.description ?? '');
    _negativeHintController =
        TextEditingController(text: e?.negativeHint ?? '');
    _anchorController =
        TextEditingController(text: e?.visualAnchorSummary ?? '');
    _targetFolderController = TextEditingController(
      text: e?.targetFolder ?? '',
    );
    _targetFolderManuallyEdited = e != null && e.targetFolder.isNotEmpty;
    _colorValue = e?.colorValue ?? AppDefaults.categoryPalette.first;
    _enabled = e?.enabled ?? true;
    _referenceImages = List<String>.from(e?.referenceImages ?? const []);

    _nameController.addListener(() {
      if (!_targetFolderManuallyEdited) {
        final name = _nameController.text.trim();
        _targetFolderController.text = name.isEmpty
            ? ''
            : '${AppDefaults.defaultTargetFolderRoot}/$name';
      }
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _negativeHintController.dispose();
    _anchorController.dispose();
    _targetFolderController.dispose();
    super.dispose();
  }

  Future<void> _pickReferenceImages() async {
    final remaining = 3 - _referenceImages.length;
    if (remaining <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('每个分类最多添加 3 张参考样图')),
      );
      return;
    }
    final assets = await showGalleryAssetPicker(
      context: context,
      maxSelection: remaining,
      title: '选择参考样图（最多再选 $remaining 张）',
    );
    if (assets.isEmpty || !mounted) return;

    final appDir = await getApplicationDocumentsDirectory();
    final refDir = Directory(p.join(appDir.path, 'reference_images'));
    if (!refDir.existsSync()) {
      await refDir.create(recursive: true);
    }

    final copied = <String>[];
    for (final asset in assets) {
      final file = await asset.file;
      if (file == null || !await file.exists()) continue;
      final ext = p.extension(file.path).isEmpty ? '.jpg' : p.extension(file.path);
      final targetPath = p.join(refDir.path, '${const Uuid().v4()}$ext');
      await file.copy(targetPath);
      copied.add(targetPath);
    }
    if (!mounted) return;
    setState(() => _referenceImages.addAll(copied));
  }

  Future<void> _extractAnchorSummary() async {
    if (_referenceImages.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先添加 1~3 张参考样图')),
      );
      return;
    }
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先填写分类名称')),
      );
      return;
    }
    setState(() => _extractingAnchor = true);
    try {
      final summary = await ref
          .read(classificationPipelineProvider.notifier)
          .extractVisualAnchor(
            categoryName: name,
            description: _descriptionController.text.trim(),
            imagePaths: _referenceImages,
          );
      if (!mounted) return;
      setState(() => _anchorController.text = summary);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已提炼视觉锚点，请核对后保存')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('提炼失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _extractingAnchor = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final db = ref.read(appDatabaseProvider);
      final existingAll = await db.getAllCategories(includeSystem: false);
      final nextOrder = existingAll.length + 1;
      final now = DateTime.now();
      final name = _nameController.text.trim();
      final targetFolder = _targetFolderController.text.trim().isEmpty
          ? '${AppDefaults.defaultTargetFolderRoot}/$name'
          : _targetFolderController.text.trim();

      final model = CategoryRuleModel(
        id: widget.existing?.id ?? const Uuid().v4(),
        name: name,
        description: _descriptionController.text.trim(),
        negativeHint: _negativeHintController.text.trim(),
        priority: widget.existing?.priority ?? nextOrder,
        referenceImages: _referenceImages,
        visualAnchorSummary: _anchorController.text.trim(),
        targetFolder: targetFolder,
        colorValue: _colorValue,
        enabled: _enabled,
        isSystem: false,
        sortOrder: widget.existing?.sortOrder ?? nextOrder,
        updatedAt: now,
      );
      await db.upsertCategory(model);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit ? '编辑分类规则' : '新建分类规则'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? '保存中…' : '保存'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            24 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: _nameController,
                      decoration: const InputDecoration(
                        labelText: '分类名称 *',
                        hintText: '例如：账单凭证、表情包、猫猫日常',
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? '请输入分类名称' : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _descriptionController,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: '判定标准（自然语言描述） *',
                        hintText: '描述哪些画面或截图特征应当归入此分类',
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? '请填写判定标准描述'
                          : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _negativeHintController,
                      minLines: 1,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: '排除边界（可选）',
                        hintText: '例如：不包含游戏截图或纯风景照',
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _targetFolderController,
                      onChanged: (_) => _targetFolderManuallyEdited = true,
                      decoration: const InputDecoration(
                        labelText: '目标目录（M2 物理整理使用）',
                        hintText: 'Pictures/Sorted/分类名',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '分类色标',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final colorVal in AppDefaults.categoryPalette)
                          InkWell(
                            borderRadius: BorderRadius.circular(99),
                            onTap: () =>
                                setState(() => _colorValue = colorVal),
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: Color(colorVal),
                                shape: BoxShape.circle,
                                border: _colorValue == colorVal
                                    ? Border.all(
                                        color: scheme.onSurface,
                                        width: 2.5,
                                      )
                                    : null,
                              ),
                              child: _colorValue == colorVal
                                  ? const Icon(
                                      Icons.check_rounded,
                                      size: 18,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('启用此规则'),
                      subtitle: const Text('停用后不会参与 AI 分类提示词编排'),
                      value: _enabled,
                      onChanged: (v) => setState(() => _enabled = v),
                    ),
                    const Divider(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '参考样图（0~3 张）',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              Text(
                                '用于特定角色/吉祥物等难以纯靠文字描述的分类',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _referenceImages.length >= 3
                              ? null
                              : _pickReferenceImages,
                          icon: const Icon(Icons.add_photo_alternate_outlined,
                              size: 18),
                          label: const Text('添加'),
                        ),
                      ],
                    ),
                    if (_referenceImages.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final imgPath in _referenceImages)
                            Stack(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Image.file(
                                    File(imgPath),
                                    width: 84,
                                    height: 84,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Container(
                                      width: 84,
                                      height: 84,
                                      color: scheme.surfaceContainer,
                                      child: const Icon(
                                        Icons.broken_image_outlined,
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  top: 4,
                                  right: 4,
                                  child: InkWell(
                                    onTap: () => setState(
                                      () => _referenceImages.remove(imgPath),
                                    ),
                                    child: CircleAvatar(
                                      radius: 11,
                                      backgroundColor:
                                          Colors.black.withValues(alpha: 0.65),
                                      child: const Icon(
                                        Icons.close_rounded,
                                        size: 14,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _anchorController,
                      minLines: 2,
                      maxLines: 4,
                      decoration: InputDecoration(
                        labelText: '视觉锚点摘要（可编辑）',
                        hintText: '高密度视觉特征文本，将随规则拼入 System Prompt',
                        suffixIcon: IconButton(
                          tooltip: '根据参考样图 AI 提炼视觉锚点',
                          onPressed: _extractingAnchor
                              ? null
                              : _extractAnchorSummary,
                          icon: _extractingAnchor
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.auto_fix_high_rounded),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: const Icon(Icons.check_rounded),
                      label: Text(_saving ? '保存中…' : '保存分类规则'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
