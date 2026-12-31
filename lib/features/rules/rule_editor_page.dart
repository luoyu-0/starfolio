import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../data/models/domain_models.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../pipeline/classification_pipeline.dart';
import 'gallery_picker_dialog.dart';

class RuleEditorPage extends ConsumerStatefulWidget {
  const RuleEditorPage({super.key, this.existing});

  final CategoryRuleModel? existing;

  @override
  ConsumerState<RuleEditorPage> createState() => _RuleEditorPageState();
}

class _RuleEditorPageState extends ConsumerState<RuleEditorPage> {
  static const _inspirationPresets = <(String, String)>[
    ('账单票据', '电子发票、外卖小票、火车票、订单支付截图'),
    ('宠物日常', '猫咪狗狗等宠物的日常拍照或玩耍画面'),
    ('旅行风景', '自然风光、海边、山川、城市地标与夜景'),
    ('美食探店', '餐桌食物、饮品、咖啡甜点或餐厅打卡照'),
    ('截图资料', '聊天记录、学习笔记、待办清单与网页截图'),
  ];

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
  bool _showAdvanced = false;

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
    _targetFolderController = TextEditingController(text: e?.targetFolder ?? '');
    _targetFolderManuallyEdited = e != null && e.targetFolder.isNotEmpty;
    _colorValue = e?.colorValue ?? AppDefaults.categoryPalette.first;
    _enabled = e?.enabled ?? true;
    _referenceImages = List<String>.from(e?.referenceImages ?? const []);
    _showAdvanced = e != null &&
        (e.referenceImages.isNotEmpty ||
            e.visualAnchorSummary.isNotEmpty ||
            e.negativeHint.isNotEmpty);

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
    if (!refDir.existsSync()) await refDir.create(recursive: true);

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
        const SnackBar(content: Text('已提炼视觉特征，请核对后保存')),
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
      final name = _nameController.text.trim();
      final targetFolder = _targetFolderController.text.trim().isEmpty
          ? '${AppDefaults.defaultTargetFolderRoot}/$name'
          : _targetFolderController.text.trim();

      await db.upsertCategory(
        CategoryRuleModel(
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
          updatedAt: DateTime.now(),
        ),
      );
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
      backgroundColor: Colors.transparent,
      body: LiquidGlassBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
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
                28 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!isEdit) ...[
                          Text(
                            '灵感模板（点击快速填入，不自动入库）',
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final (name, desc) in _inspirationPresets)
                                ActionChip(
                                  label: Text(name),
                                  onPressed: () {
                                    _nameController.text = name;
                                    _descriptionController.text = desc;
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                        ],
                        GlassSurfaceCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextFormField(
                                controller: _nameController,
                                decoration: const InputDecoration(
                                  labelText: '分类名称 *',
                                  hintText: '例如：票据账单、宠物日常',
                                ),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                        ? '请输入分类名称'
                                        : null,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _descriptionController,
                                minLines: 2,
                                maxLines: 4,
                                decoration: const InputDecoration(
                                  labelText: '什么样的照片属于这里？ *',
                                  hintText: '用一句大白话描述画面特征即可',
                                ),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                        ? '请填写判定标准描述'
                                        : null,
                              ),
                              const SizedBox(height: 14),
                              Text(
                                '分类色标',
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  for (final colorVal
                                      in AppDefaults.categoryPalette)
                                    InkWell(
                                      borderRadius: BorderRadius.circular(99),
                                      onTap: () =>
                                          setState(() => _colorValue = colorVal),
                                      child: Container(
                                        width: 30,
                                        height: 30,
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
                                                size: 16,
                                                color: Colors.white,
                                              )
                                            : null,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        GlassSurfaceCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => setState(
                                    () => _showAdvanced = !_showAdvanced),
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 6),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '进阶选项（参考样图、排除边界、目标目录）',
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleSmall
                                              ?.copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ),
                                      Icon(
                                        _showAdvanced
                                            ? Icons.expand_less_rounded
                                            : Icons.expand_more_rounded,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (_showAdvanced) ...[
                                const SizedBox(height: 10),
                                TextFormField(
                                  controller: _negativeHintController,
                                  minLines: 1,
                                  maxLines: 3,
                                  decoration: const InputDecoration(
                                    labelText: '排除边界（可选）',
                                    hintText: '例如：不包含商品广告或游戏截图',
                                  ),
                                ),
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _targetFolderController,
                                  onChanged: (_) =>
                                      _targetFolderManuallyEdited = true,
                                  decoration: const InputDecoration(
                                    labelText: '物理整理目标目录',
                                    hintText: 'Pictures/Sorted/分类名',
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '参考样图（0~3 张，用于特定角色或物体）',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: _referenceImages.length >= 3
                                          ? null
                                          : _pickReferenceImages,
                                      icon: const Icon(
                                        Icons.add_photo_alternate_outlined,
                                        size: 16,
                                      ),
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
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              child: Image.file(
                                                File(imgPath),
                                                width: 78,
                                                height: 78,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, _, _) =>
                                                    Container(
                                                  width: 78,
                                                  height: 78,
                                                  color:
                                                      scheme.surfaceContainer,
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
                                                onTap: () => setState(() =>
                                                    _referenceImages
                                                        .remove(imgPath)),
                                                child: CircleAvatar(
                                                  radius: 10,
                                                  backgroundColor: Colors.black
                                                      .withValues(alpha: 0.65),
                                                  child: const Icon(
                                                    Icons.close_rounded,
                                                    size: 12,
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
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _anchorController,
                                  minLines: 2,
                                  maxLines: 4,
                                  decoration: InputDecoration(
                                    labelText: '视觉特征锚点（可编辑）',
                                    hintText: '根据参考样图自动提炼高密度特征，也可手动填写',
                                    suffixIcon: IconButton(
                                      tooltip: 'AI 提炼视觉特征',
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
                                          : const Icon(
                                              Icons.auto_fix_high_rounded,
                                            ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('启用此分类'),
                                  value: _enabled,
                                  onChanged: (v) =>
                                      setState(() => _enabled = v),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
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
        ),
      ),
    );
  }
}
