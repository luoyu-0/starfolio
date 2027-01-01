import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../app/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/config_backup_codec.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/prompt_builder.dart';
import '../../../data/models/domain_models.dart';
import '../../../data/repositories/settings_repository.dart';
import '../../../shared/widgets/app_toast.dart';
import '../../../shared/widgets/liquid_glass.dart';

class _LocalBackupFileEntry {
  const _LocalBackupFileEntry({
    required this.file,
    required this.fileName,
    required this.sizeBytes,
    required this.modifiedAt,
  });

  final File file;
  final String fileName;
  final int sizeBytes;
  final DateTime modifiedAt;
}

/// 配置备份与恢复弹窗：支持复制压缩短码（`SFBK1:`）、保存本机 JSON 文件、
/// 枚举本机 `backups/*.json` 一键恢复、剪贴板完整粘贴校验预览与合并/覆盖导入（严禁包含 API Key）。
class ConfigBackupSheet extends ConsumerStatefulWidget {
  const ConfigBackupSheet({
    super.key,
    this.backupDirectoryResolver,
  });

  /// 可选自定义备份目录解析器（测试环境可注入临时目录，生产环境默认 `<appDocs>/backups`）。
  final Future<Directory> Function()? backupDirectoryResolver;

  @override
  ConsumerState<ConfigBackupSheet> createState() => _ConfigBackupSheetState();
}

class _ConfigBackupSheetState extends ConsumerState<ConfigBackupSheet> {
  final _importController = TextEditingController();
  bool _exporting = false;
  bool _importing = false;
  bool _loadingLocalBackups = false;
  String? _savedFilePath;
  String _pastedPayload = '';
  String? _payloadSourceLabel;
  String? _parseError;
  ConfigBackupPayload? _parsedBackup;
  BackupImportMode _mode = BackupImportMode.mergeKeepExisting;
  List<_LocalBackupFileEntry> _localBackups = const [];

  @override
  void initState() {
    super.initState();
    _loadLocalBackups();
  }

  @override
  void dispose() {
    _importController.dispose();
    super.dispose();
  }

  Future<Directory> _resolveBackupDir({bool create = false}) async {
    final dir = widget.backupDirectoryResolver != null
        ? await widget.backupDirectoryResolver!()
        : Directory(
            p.join((await getApplicationDocumentsDirectory()).path, 'backups'),
          );
    if (create && !dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> _loadLocalBackups() async {
    if (!mounted) return;
    setState(() => _loadingLocalBackups = true);
    try {
      final backupDir = await _resolveBackupDir();
      if (!backupDir.existsSync()) {
        if (!mounted) return;
        setState(() {
          _localBackups = const [];
          _loadingLocalBackups = false;
        });
        return;
      }
      final entries = <_LocalBackupFileEntry>[];
      for (final entity in backupDir.listSync(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (!name.toLowerCase().endsWith('.json')) continue;
        try {
          final stat = entity.statSync();
          entries.add(
            _LocalBackupFileEntry(
              file: entity,
              fileName: name,
              sizeBytes: stat.size,
              modifiedAt: stat.modified,
            ),
          );
        } catch (_) {
          // 跳过不可读的单条文件
        }
      }
      entries.sort((a, b) {
        final timeCmp = b.modifiedAt.compareTo(a.modifiedAt);
        if (timeCmp != 0) return timeCmp;
        return b.fileName.compareTo(a.fileName);
      });
      if (!mounted) return;
      setState(() {
        _localBackups = entries;
        _loadingLocalBackups = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _localBackups = const [];
        _loadingLocalBackups = false;
      });
    }
  }

  Future<({String compactCode, String prettyJson})> _buildBackupOutputs() async {
    final settings = ref.read(settingsProvider);
    final rules = await ref
        .read(appDatabaseProvider)
        .getAllCategories(includeSystem: false);
    final now = DateTime.now();
    return (
      compactCode: ConfigBackupCodec.encodeCompact(
        customRules: rules,
        settings: settings,
        exportedAt: now,
      ),
      prettyJson: ConfigBackupCodec.encode(
        customRules: rules,
        settings: settings,
        exportedAt: now,
        pretty: true,
      ),
    );
  }

  Future<void> _copyBackupCode() async {
    setState(() => _exporting = true);
    try {
      final out = await _buildBackupOutputs();
      await Clipboard.setData(ClipboardData(text: out.compactCode));
      if (!mounted) return;
      showAppSnackBar(
        context,
        '已复制压缩备份码到剪贴板（${out.compactCode.length} 字符，不含 API Key）',
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, '导出失败：$e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _saveBackupFile() async {
    setState(() => _exporting = true);
    try {
      final out = await _buildBackupOutputs();
      final backupDir = await _resolveBackupDir(create: true);
      final now = DateTime.now();
      final stamp = '${now.year.toString().padLeft(4, '0')}'
          '${now.month.toString().padLeft(2, '0')}'
          '${now.day.toString().padLeft(2, '0')}_'
          '${now.hour.toString().padLeft(2, '0')}'
          '${now.minute.toString().padLeft(2, '0')}'
          '${now.second.toString().padLeft(2, '0')}';
      final filePath =
          p.join(backupDir.path, 'starfolio_backup_$stamp.json');
      await File(filePath).writeAsString(out.prettyJson, encoding: utf8);
      if (!mounted) return;
      setState(() => _savedFilePath = filePath);
      await _loadLocalBackups();
      if (!mounted) return;
      showAppSnackBar(context, '已写入备份文件：starfolio_backup_$stamp.json');
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, '写入文件失败：$e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String _safePreviewText(String fullText) {
    if (fullText.runes.length <= 1600) {
      return fullText;
    }
    final head = String.fromCharCodes(fullText.runes.take(140));
    return '$head…（已完整读取 ${fullText.length} 字符，校验时将使用完整原文）';
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.replaceFirst('\uFEFF', '').trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      showAppSnackBar(context, '剪贴板中没有文本内容');
      return;
    }
    _pastedPayload = text;
    _payloadSourceLabel = ConfigBackupCodec.isCompactCode(text)
        ? '已读取剪贴板压缩备份码（${text.length} 字符）'
        : '已读取剪贴板完整内容（${text.length} 字符）';
    _importController.text = _safePreviewText(text);
    _validatePayload(text);
  }

  void _loadFromLocalBackupFile(_LocalBackupFileEntry entry) {
    try {
      final raw = entry.file.readAsStringSync(encoding: utf8);
      final cleaned = raw.replaceFirst('\uFEFF', '').trim();
      _pastedPayload = cleaned;
      _payloadSourceLabel = '已加载本机文件：${entry.fileName}';
      _importController.text = _safePreviewText(cleaned);
      _validatePayload(cleaned);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _parsedBackup = null;
        _parseError = '读取本机备份文件失败：$e';
      });
    }
  }

  Future<void> _copyCompactCodeFromLocalFile(
    _LocalBackupFileEntry entry,
  ) async {
    try {
      final raw = entry.file.readAsStringSync(encoding: utf8);
      final parsed = ConfigBackupCodec.decode(raw);
      final compact = ConfigBackupCodec.encodeCompact(
        customRules: parsed.rules
            .map(
              (item) => CategoryRuleModel(
                id: item.id,
                name: item.name,
                description: item.description,
                negativeHint: item.negativeHint,
                priority: item.priority,
                referenceImages: item.referenceImageNames,
                visualAnchorSummary: item.visualAnchorSummary,
                targetFolder: item.targetFolder,
                colorValue: item.colorValue,
                enabled: item.enabled,
                isSystem: false,
                pinned: item.pinned,
                sortOrder: item.sortOrder,
                updatedAt: item.updatedAt,
              ),
            )
            .toList(growable: false),
        settings: AppSettings(
          characterGlossary: parsed.characterGlossary,
          customSensitiveKeywords: parsed.customSensitiveKeywords,
          namingTemplate: parsed.namingTemplate,
          confidenceThreshold: parsed.confidenceThreshold,
          referenceVerifyMaxConfidence: parsed.referenceVerifyMaxConfidence,
        ),
        exportedAt: parsed.exportedAt,
      );
      await Clipboard.setData(ClipboardData(text: compact));
      if (!mounted) return;
      showAppSnackBar(
        context,
        '已复制 ${entry.fileName} 的压缩备份码（${compact.length} 字符）',
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, '读取失败：$e');
    }
  }

  void _validateInput() {
    final effective = _pastedPayload.trim().isNotEmpty
        ? _pastedPayload
        : _importController.text;
    _validatePayload(effective);
  }

  void _validatePayload(String rawPayload) {
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      final parsed = ConfigBackupCodec.decode(rawPayload);
      if (!mounted) return;
      setState(() {
        _parsedBackup = parsed;
        _parseError = null;
      });
    } on ConfigBackupException catch (e) {
      if (!mounted) return;
      setState(() {
        _parsedBackup = null;
        _parseError = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _parsedBackup = null;
        _parseError = '校验失败：$e';
      });
    }
  }

  Future<void> _applyImport() async {
    final backup = _parsedBackup;
    if (backup == null || _importing) return;
    setState(() => _importing = true);
    try {
      final db = ref.read(appDatabaseProvider);
      final existingSettings = ref.read(settingsProvider);
      final existingRules = await db.getAllCategories(includeSystem: false);
      if (!mounted) return;
      final plan = ConfigBackupCodec.buildImportPlan(
        backup: backup,
        existingRules: existingRules,
        existingSettings: existingSettings,
        mode: _mode,
      );

      for (final deleteId in plan.ruleIdsToDelete) {
        await db.deleteCustomCategory(deleteId);
      }
      for (final rule in plan.rulesToUpsert) {
        await db.upsertCategory(rule);
      }

      final latestRules = await db.getAllCategories(includeSystem: false);
      if (!mounted) return;
      final newHash = PromptBuilder.computeRuleSetHash(
        latestRules,
        characterGlossary: plan.nextSettings.characterGlossary,
      );
      await ref.read(settingsProvider.notifier).update(
            plan.nextSettings.copyWith(lastRuleSetHash: newHash),
          );
      if (!mounted) return;
      ref.read(dataRevisionProvider.notifier).state++;

      Navigator.of(context).pop();
      final msg = StringBuffer('已恢复配置：');
      msg.write('规则新增 ${plan.addedRuleCount} 条');
      if (plan.updatedRuleCount > 0) {
        msg.write('、覆盖 ${plan.updatedRuleCount} 条');
      }
      if (plan.skippedRuleCount > 0) {
        msg.write('、跳过 ${plan.skippedRuleCount} 条');
      }
      msg.write('；角色词典共 ${plan.nextSettings.characterGlossary.length} 个');
      showAppSnackBar(context, msg.toString());
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, '导入失败：$e');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final g = StarfolioGlassTheme.of(context);
    final settings = ref.watch(settingsProvider);
    final customRules = ref.watch(customCategoriesProvider).valueOrNull ??
        const <CategoryRuleModel>[];
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;

    final previewPlan = _parsedBackup == null
        ? null
        : ConfigBackupCodec.buildImportPlan(
            backup: _parsedBackup!,
            existingRules: customRules,
            existingSettings: settings,
            mode: _mode,
          );

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: viewInsets),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight, maxWidth: 680),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '配置备份与恢复',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  '支持复制单行压缩备份码（防剪贴板截断）与写入本机 JSON 备份文件；严禁且绝不导出本机 API Key。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 12),
                GlassSurfaceCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '导出当前配置',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '自定义规则 ${customRules.length} 条 · 角色词典 ${settings.characterGlossary.length} 个 · 敏感词 ${settings.customSensitiveKeywords.length} 个',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: _exporting ? null : _copyBackupCode,
                            icon: const Icon(Icons.copy_rounded, size: 17),
                            label: const Text('复制备份码'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _exporting ? null : _saveBackupFile,
                            icon: const Icon(Icons.save_alt_rounded, size: 17),
                            label: const Text('写入本机备份文件'),
                          ),
                        ],
                      ),
                      if (_savedFilePath != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: g.accentSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '已保存至：$_savedFilePath',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: g.accent,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                GlassSurfaceCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '从本机备份文件恢复',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          IconButton(
                            tooltip: '刷新本机备份列表',
                            visualDensity: VisualDensity.compact,
                            onPressed:
                                _loadingLocalBackups ? null : _loadLocalBackups,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                          ),
                        ],
                      ),
                      if (_loadingLocalBackups)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            '正在读取本机备份列表…',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        )
                      else if (_localBackups.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '暂无本机备份文件，点击上方「写入本机备份文件」即可保存到本地列表。',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        )
                      else ...[
                        const SizedBox(height: 6),
                        for (var i = 0; i < _localBackups.length; i++) ...[
                          if (i > 0) const SizedBox(height: 6),
                          Material(
                            type: MaterialType.transparency,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () =>
                                  _loadFromLocalBackupFile(_localBackups[i]),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: g.subtleFill,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.description_outlined,
                                      size: 18,
                                      color: g.accent,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _localBackups[i].fileName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${AppFormatters.formatBytes(_localBackups[i].sizeBytes)} · ${AppFormatters.formatDateTimeMinute(_localBackups[i].modifiedAt, toLocal: true)}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: '复制压缩备份码',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () =>
                                          _copyCompactCodeFromLocalFile(
                                        _localBackups[i],
                                      ),
                                      icon: const Icon(
                                        Icons.copy_rounded,
                                        size: 16,
                                      ),
                                    ),
                                    Text(
                                      '加载',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: g.accent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                GlassSurfaceCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '从备份码或 JSON 恢复',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: _pasteFromClipboard,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                            ),
                            icon: const Icon(
                              Icons.content_paste_rounded,
                              size: 16,
                            ),
                            label: const Text('粘贴剪贴板'),
                          ),
                        ],
                      ),
                      if (_payloadSourceLabel != null) ...[
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: g.accentSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _payloadSourceLabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: g.accent,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      TextField(
                        controller: _importController,
                        minLines: 3,
                        maxLines: 6,
                        style: const TextStyle(
                          fontSize: 12,
                          fontFamily: 'monospace',
                        ),
                        decoration: const InputDecoration(
                          hintText: '在此粘贴 SFBK1: 备份码或完整 JSON 配置文本…',
                          isDense: true,
                        ),
                        onChanged: (value) {
                          _pastedPayload = value;
                          if (_payloadSourceLabel != null ||
                              _parsedBackup != null ||
                              _parseError != null) {
                            setState(() {
                              _payloadSourceLabel = null;
                              _parsedBackup = null;
                              _parseError = null;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonalIcon(
                          onPressed: _validateInput,
                          icon: const Icon(Icons.verified_outlined, size: 17),
                          label: const Text('校验并预览'),
                        ),
                      ),
                      if (_parseError != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: scheme.errorContainer.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _parseError!,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                      if (_parsedBackup != null && previewPlan != null) ...[
                        const Divider(height: 20),
                        Row(
                          children: [
                            const Icon(
                              Icons.check_circle_rounded,
                              size: 18,
                              color: Color(0xFF169963),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '校验通过（v${_parsedBackup!.schemaVersion} · ${AppFormatters.formatDateTimeMinute(_parsedBackup!.exportedAt, toLocal: true)}）',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF169963),
                                    ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '内含：规则 ${_parsedBackup!.rules.length} 条 · 角色词典 ${_parsedBackup!.characterGlossary.length} 个 · 敏感词 ${_parsedBackup!.customSensitiveKeywords.length} 个',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '命名模板：${_parsedBackup!.namingTemplate} · 置信度 ${_parsedBackup!.confidenceThreshold.toStringAsFixed(2)} / 复判上限 ${_parsedBackup!.referenceVerifyMaxConfidence.toStringAsFixed(2)}',
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        if (_parsedBackup!
                            .rulesWithReferenceNotice.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer
                                  .withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '提示：有 ${_parsedBackup!.rulesWithReferenceNotice.length} 条规则原配置了参考样图（仅保留文件名提醒与视觉锚点，换机后可按需重新选图）。',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: scheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Text(
                          '恢复模式',
                          style: Theme.of(context)
                              .textTheme
                              .labelMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            ChoiceChip(
                              showCheckmark: false,
                              label: const Text('合并（跳过同名）'),
                              selected:
                                  _mode == BackupImportMode.mergeKeepExisting,
                              onSelected: (_) => setState(
                                () => _mode = BackupImportMode.mergeKeepExisting,
                              ),
                            ),
                            ChoiceChip(
                              showCheckmark: false,
                              label: const Text('合并（覆盖同名）'),
                              selected: _mode ==
                                  BackupImportMode.mergeOverwriteSameName,
                              onSelected: (_) => setState(
                                () => _mode =
                                    BackupImportMode.mergeOverwriteSameName,
                              ),
                            ),
                            ChoiceChip(
                              showCheckmark: false,
                              label: const Text('覆盖恢复'),
                              selected: _mode == BackupImportMode.replaceAll,
                              onSelected: (_) => setState(
                                () => _mode = BackupImportMode.replaceAll,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _mode == BackupImportMode.replaceAll
                              ? '将替换现有 ${customRules.length} 条自定义规则与角色词典为备份内容（已归类照片不会被删除，本机 API Key 保持不变）。'
                              : '预计新增 ${previewPlan.addedRuleCount} 条规则、覆盖 ${previewPlan.updatedRuleCount} 条、跳过 ${previewPlan.skippedRuleCount} 条；角色新增 ${previewPlan.addedCharacterCount} 个（本机 API Key 保持不变）。',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: _mode == BackupImportMode.replaceAll
                                    ? scheme.error
                                    : scheme.onSurfaceVariant,
                              ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _importing ? null : _applyImport,
                          icon: _importing
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.restore_rounded, size: 18),
                          label: Text(_importing ? '正在恢复…' : '确认导入'),
                        ),
                      ],
                    ],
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
