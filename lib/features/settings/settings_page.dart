import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/utils/naming_formatter.dart';
import '../../data/repositories/settings_repository.dart';
import '../../shared/widgets/section_card.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final _baseUrlController = TextEditingController();
  final _apiKeyController = TextEditingController();
  final _primaryModelController = TextEditingController();
  final _secondaryModelController = TextEditingController();
  final _templateController = TextEditingController();
  final _budgetController = TextEditingController();
  final _keywordController = TextEditingController();

  bool _obscureApiKey = true;
  bool _testingConnection = false;
  String? _testMessage;
  bool _testOk = false;
  bool _syncedFromSettings = false;

  @override
  void dispose() {
    _baseUrlController.dispose();
    _apiKeyController.dispose();
    _primaryModelController.dispose();
    _secondaryModelController.dispose();
    _templateController.dispose();
    _budgetController.dispose();
    _keywordController.dispose();
    super.dispose();
  }

  void _syncControllers(AppSettings s) {
    if (_syncedFromSettings) return;
    _baseUrlController.text = s.baseUrl;
    _apiKeyController.text = s.apiKey;
    _primaryModelController.text = s.primaryModel;
    _secondaryModelController.text = s.secondaryModel;
    _templateController.text = s.namingTemplate;
    _budgetController.text =
        s.budgetLimitCny > 0 ? s.budgetLimitCny.toString() : '';
    _syncedFromSettings = true;
  }

  Future<void> _saveApiAndTemplate() async {
    final current = ref.read(settingsProvider);
    final budget = double.tryParse(_budgetController.text.trim()) ?? 0.0;
    await ref.read(settingsProvider.notifier).update(
          current.copyWith(
            baseUrl: _baseUrlController.text.trim(),
            apiKey: _apiKeyController.text.trim(),
            primaryModel: _primaryModelController.text.trim(),
            secondaryModel: _secondaryModelController.text.trim(),
            namingTemplate: _templateController.text.trim(),
            budgetLimitCny: budget < 0 ? 0.0 : budget,
          ),
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('配置已保存（API Key 已加密存储于 Keystore）')),
    );
  }

  Future<void> _testConnection() async {
    setState(() {
      _testingConnection = true;
      _testMessage = null;
    });
    final result = await ref.read(bailianApiClientProvider).testConnection(
          baseUrl: _baseUrlController.text.trim(),
          apiKey: _apiKeyController.text.trim(),
          model: _primaryModelController.text.trim(),
        );
    if (!mounted) return;
    setState(() {
      _testingConnection = false;
      _testOk = result.ok;
      _testMessage = result.message;
    });
  }

  Future<void> _pickExcludedAlbums() async {
    final albums = await ref.read(mediaScanServiceProvider).fetchAlbums();
    if (!mounted) return;
    if (albums.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('未读取到相册目录（请确认相册权限）')),
      );
      return;
    }
    final current = ref.read(settingsProvider);
    final selected = Set<String>.from(current.excludedAlbums);

    final updated = await showDialog<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('选择排除目录'),
          content: SizedBox(
            width: 360,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final album in albums)
                  CheckboxListTile(
                    value: selected.contains(album.name),
                    title: Text(album.name),
                    subtitle: Text('${album.assetCount} 张'),
                    onChanged: (checked) {
                      setDialogState(() {
                        if (checked == true) {
                          selected.add(album.name);
                        } else {
                          selected.remove(album.name);
                        }
                      });
                    },
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(selected),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
    if (updated == null || !mounted) return;
    await ref
        .read(settingsProvider.notifier)
        .update(current.copyWith(excludedAlbums: updated.toList()));
  }

  void _addSensitiveKeyword() {
    final kw = _keywordController.text.trim();
    if (kw.isEmpty) return;
    final current = ref.read(settingsProvider);
    if (current.customSensitiveKeywords.contains(kw)) {
      _keywordController.clear();
      return;
    }
    ref.read(settingsProvider.notifier).update(
          current.copyWith(
            customSensitiveKeywords: [...current.customSensitiveKeywords, kw],
          ),
        );
    _keywordController.clear();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(libraryStatsProvider).valueOrNull;
    final notifier = ref.read(settingsProvider.notifier);

    ref.listen<AppSettings>(settingsProvider, (prev, next) {
      if (prev?.apiKey != next.apiKey && _apiKeyController.text.isEmpty) {
        _apiKeyController.text = next.apiKey;
      }
      if (!_syncedFromSettings) {
        _syncControllers(next);
      }
    });
    _syncControllers(settings);

    final previewName = NamingFormatter.formatFileName(
      template: _templateController.text.trim().isEmpty
          ? settings.namingTemplate
          : _templateController.text.trim(),
      categoryName: '日常记录',
      suggestedTitle: '阳光下的橘猫打盹',
      originalFileName: 'IMG_20261230.jpg',
      dateModified: DateTime(2026, 12, 30),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('设置与任务'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _saveApiAndTemplate,
              child: const Text('保存配置'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            32 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionCard(
                      title: '百炼 OpenAI 兼容 API',
                      subtitle: '直连云端视觉模型，API Key 加密存储于设备 Keystore',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _baseUrlController,
                            decoration: const InputDecoration(
                              labelText: 'Base URL',
                              hintText:
                                  'https://dashscope.aliyuncs.com/compatible-mode/v1',
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _apiKeyController,
                            obscureText: _obscureApiKey,
                            decoration: InputDecoration(
                              labelText: 'API Key',
                              hintText: 'sk-...',
                              suffixIcon: IconButton(
                                onPressed: () => setState(
                                  () => _obscureApiKey = !_obscureApiKey,
                                ),
                                icon: Icon(
                                  _obscureApiKey
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _primaryModelController,
                                  decoration: const InputDecoration(
                                    labelText: '主力模型',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextField(
                                  controller: _secondaryModelController,
                                  decoration: const InputDecoration(
                                    labelText: '复判模型（M2）',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed:
                                    _testingConnection ? null : _testConnection,
                                icon: _testingConnection
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.wifi_tethering_rounded,
                                        size: 18),
                                label: Text(
                                  _testingConnection ? '测试中…' : '连通性测试',
                                ),
                              ),
                              FilledButton.tonalIcon(
                                onPressed: _saveApiAndTemplate,
                                icon: const Icon(Icons.save_outlined, size: 18),
                                label: const Text('保存参数'),
                              ),
                            ],
                          ),
                          if (_testMessage != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: _testOk
                                    ? Colors.green.withValues(alpha: 0.12)
                                    : Theme.of(context)
                                        .colorScheme
                                        .errorContainer,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                _testMessage!,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    SectionCard(
                      title: '识别阈值、并发与成本控制',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Expanded(child: Text('置信度阈值')),
                              Text(
                                settings.confidenceThreshold
                                    .toStringAsFixed(2),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          Slider(
                            value: settings.confidenceThreshold,
                            min: 0.4,
                            max: 0.95,
                            divisions: 11,
                            onChanged: (v) => notifier.update(
                              settings.copyWith(confidenceThreshold: v),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Expanded(child: Text('并发请求数')),
                              Text(
                                '${settings.concurrency}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          Slider(
                            value: settings.concurrency.toDouble(),
                            min: 1,
                            max: 5,
                            divisions: 4,
                            onChanged: (v) => notifier.update(
                              settings.copyWith(concurrency: v.round()),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _budgetController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: '单次任务预算上限（元，留空或 0 不限制）',
                              prefixText: '¥ ',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    SectionCard(
                      title: '隐私防线与排除目录',
                      subtitle: '命中排除目录或本地敏感规则的照片严禁上传云端',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('启用本地隐私正则拦截'),
                            subtitle: const Text('自动检测身份证校验位、银行卡 Luhn 与敏感词'),
                            value: settings.privacyFilterEnabled,
                            onChanged: (v) => notifier.update(
                              settings.copyWith(privacyFilterEnabled: v),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _keywordController,
                                  decoration: const InputDecoration(
                                    labelText: '新增自定义敏感词',
                                    hintText: '例如：合同、病历、密码',
                                  ),
                                  onSubmitted: (_) => _addSensitiveKeyword(),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonal(
                                onPressed: _addSensitiveKeyword,
                                child: const Text('添加'),
                              ),
                            ],
                          ),
                          if (settings.customSensitiveKeywords.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                for (final kw
                                    in settings.customSensitiveKeywords)
                                  InputChip(
                                    label: Text(kw),
                                    onDeleted: () {
                                      final next = List<String>.from(
                                        settings.customSensitiveKeywords,
                                      )..remove(kw);
                                      notifier.update(
                                        settings.copyWith(
                                          customSensitiveKeywords: next,
                                        ),
                                      );
                                    },
                                  ),
                              ],
                            ),
                          ],
                          const Divider(height: 24),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '排除目录（${settings.excludedAlbums.length}）',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: _pickExcludedAlbums,
                                icon: const Icon(Icons.folder_off_outlined,
                                    size: 18),
                                label: const Text('选择目录'),
                              ),
                            ],
                          ),
                          if (settings.excludedAlbums.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                for (final album in settings.excludedAlbums)
                                  Chip(label: Text(album)),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    SectionCard(
                      title: '智能命名模板',
                      subtitle: '支持占位符：{YYYYMMDD} {YYYY} {MM} {DD} {分类} {AI标题}',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _templateController,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: '命名模板',
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '预览：$previewName',
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                    ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    SectionCard(
                      title: '外观主题',
                      child: SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<ThemeMode>(
                          segments: const [
                            ButtonSegment(
                              value: ThemeMode.system,
                              label: Text('跟随系统'),
                            ),
                            ButtonSegment(
                              value: ThemeMode.light,
                              label: Text('浅色画廊'),
                            ),
                            ButtonSegment(
                              value: ThemeMode.dark,
                              label: Text('深色暗房'),
                            ),
                          ],
                          selected: {settings.themeMode},
                          onSelectionChanged: (next) => notifier.update(
                            settings.copyWith(themeMode: next.first),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SectionCard(
                      title: 'Token / 费用统计与索引概览',
                      trailing: TextButton(
                        onPressed: () => notifier.resetUsageStats(),
                        child: const Text('清零统计'),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '累计 Prompt Tokens：${settings.totalPromptTokens}  ·  '
                            'Completion Tokens：${settings.totalCompletionTokens}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '累计预估费用：¥${settings.estimatedCostCny.toStringAsFixed(4)}',
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          if (stats != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              '本地索引：共 ${stats.totalPhotos} 张（已分类 ${stats.classifiedCount} · 待处理 ${stats.pendingCount} · 敏感拦截 ${stats.sensitiveCount} · 已排除 ${stats.excludedCount}）',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    const SectionCard(
                      title: '物理整理与后台扫描（Milestone 2）',
                      subtitle: '当前版本为安全虚拟索引模式，未申请全盘文件管理权限',
                      child: Text(
                        'Kotlin 四步原子物理移动/重命名事务、move_ledger 一键撤销及 Wi-Fi + 充电后台增量扫描将在 Milestone 2 接入。',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
