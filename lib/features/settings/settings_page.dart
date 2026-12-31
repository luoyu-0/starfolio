import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/naming_formatter.dart';
import '../../data/repositories/settings_repository.dart';
import '../../shared/widgets/liquid_glass.dart';
import 'move_ledger_page.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  static const _namingPresets = <(String, String)>[
    ('日期_分类_标题', '{YYYYMMDD}_{分类}_{AI标题}'),
    ('分类_标题', '{分类}_{AI标题}'),
    ('极简标题', '{AI标题}'),
  ];

  final _apiKeyController = TextEditingController();
  final _baseUrlController = TextEditingController();
  final _primaryModelController = TextEditingController();
  final _secondaryModelController = TextEditingController();
  final _budgetController = TextEditingController();

  bool _obscureApiKey = true;
  bool _testingConnection = false;
  String? _testMessage;
  bool _testOk = false;
  bool _apiAdvancedOpen = false;
  bool _classifyAdvancedOpen = false;
  bool _syncedFromSettings = false;

  @override
  void dispose() {
    _apiKeyController.dispose();
    _baseUrlController.dispose();
    _primaryModelController.dispose();
    _secondaryModelController.dispose();
    _budgetController.dispose();
    super.dispose();
  }

  void _syncControllers(AppSettings s) {
    if (_syncedFromSettings) return;
    _apiKeyController.text = s.apiKey;
    _baseUrlController.text = s.baseUrl;
    _primaryModelController.text = s.primaryModel;
    _secondaryModelController.text = s.secondaryModel;
    _budgetController.text =
        s.budgetLimitCny > 0 ? s.budgetLimitCny.toString() : '';
    _syncedFromSettings = true;
  }

  Future<void> _testAndSaveApi() async {
    setState(() {
      _testingConnection = true;
      _testMessage = null;
    });
    final current = ref.read(settingsProvider);
    final apiKey = _apiKeyController.text.trim();
    final baseUrl = _baseUrlController.text.trim().isEmpty
        ? AppDefaults.defaultBaseUrl
        : _baseUrlController.text.trim();
    final primaryModel = _primaryModelController.text.trim().isEmpty
        ? AppDefaults.defaultPrimaryModel
        : _primaryModelController.text.trim();
    final secondaryModel = _secondaryModelController.text.trim().isEmpty
        ? AppDefaults.defaultSecondaryModel
        : _secondaryModelController.text.trim();

    await ref.read(settingsProvider.notifier).update(
          current.copyWith(
            apiKey: apiKey,
            baseUrl: baseUrl,
            primaryModel: primaryModel,
            secondaryModel: secondaryModel,
          ),
        );

    final result = await ref.read(bailianApiClientProvider).testConnection(
          baseUrl: baseUrl,
          apiKey: apiKey,
          model: primaryModel,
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
        const SnackBar(content: Text('未读取到相册目录，请先授权相册读取权限')),
      );
      return;
    }
    final current = ref.read(settingsProvider);
    final selected = Set<String>.from(current.excludedAlbums);

    final updated = await showDialog<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('排除相册'),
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
              child: const Text('完成'),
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

  Future<void> _manageSensitiveKeywords() async {
    final ctrl = TextEditingController();
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (ctx) => Consumer(
          builder: (ctx, modalRef, _) {
            final s = modalRef.watch(settingsProvider);
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  0,
                  16,
                  16 + MediaQuery.viewInsetsOf(ctx).bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '自定义敏感词',
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '照片 OCR 命中以下词汇时将拦截在本地，绝不上传云端。',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: ctrl,
                            decoration: const InputDecoration(
                              hintText: '如：病历、合同、密码',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () {
                            final kw = ctrl.text.trim();
                            if (kw.isEmpty ||
                                s.customSensitiveKeywords.contains(kw)) {
                              return;
                            }
                            modalRef.read(settingsProvider.notifier).update(
                                  s.copyWith(
                                    customSensitiveKeywords: [
                                      ...s.customSensitiveKeywords,
                                      kw,
                                    ],
                                  ),
                                );
                            ctrl.clear();
                          },
                          child: const Text('添加'),
                        ),
                      ],
                    ),
                    if (s.customSensitiveKeywords.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final kw in s.customSensitiveKeywords)
                            InputChip(
                              label: Text(kw),
                              onDeleted: () {
                                final next = List<String>.from(
                                  s.customSensitiveKeywords,
                                )..remove(kw);
                                modalRef
                                    .read(settingsProvider.notifier)
                                    .update(
                                      s.copyWith(customSensitiveKeywords: next),
                                    );
                              },
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      );
    } finally {
      ctrl.dispose();
    }
  }

  Future<void> _toggleAutoPhysical(bool enabled) async {
    final current = ref.read(settingsProvider);
    if (enabled) {
      final hasAccess =
          await ref.read(nativeFileOpsServiceProvider).hasAllFilesAccess();
      if (!mounted) return;
      if (!hasAccess) {
        final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('开启所有文件访问权限'),
            content: const Text(
              '开启自动整理需要文件管理权限。仅在 AI 把握度 ≥ 85% 时执行，且全程记录账本支持一键撤销。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('暂不'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('去授权'),
              ),
            ],
          ),
        );
        if (go == true) {
          await ref.read(nativeFileOpsServiceProvider).requestAllFilesAccess();
        }
        return;
      }
    }
    await ref
        .read(settingsProvider.notifier)
        .update(current.copyWith(autoPhysicalOrganize: enabled));
  }

  Future<void> _toggleBackgroundScan(bool enabled) async {
    final current = ref.read(settingsProvider);
    await ref
        .read(settingsProvider.notifier)
        .update(current.copyWith(backgroundScanEnabled: enabled));
    try {
      await ref.read(backgroundSyncServiceProvider).syncSchedule(
            enabled: enabled,
            intervalHours: current.backgroundIntervalHours,
          );
    } catch (_) {
      // 忽略测试环境无平台通道
    }
  }

  void _showUsageDetails(BuildContext context, AppSettings settings) {
    final stats = ref.read(libraryStatsProvider).valueOrNull;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '索引与花费明细',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 12),
              Text(
                '累计估算费用：¥${settings.estimatedCostCny.toStringAsFixed(4)}',
                style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 6),
              Text('Prompt Tokens：${settings.totalPromptTokens}'),
              Text('Completion Tokens：${settings.totalCompletionTokens}'),
              if (stats != null) ...[
                const SizedBox(height: 8),
                Text(
                  '已索引 ${stats.totalPhotos} 张 · 已分类 ${stats.classifiedCount} · 待归类 ${stats.pendingCount} · 重复与相似 ${stats.duplicateCount} · 隐私拦截 ${stats.sensitiveCount}',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () {
                  ref.read(settingsProvider.notifier).resetUsageStats();
                  Navigator.of(ctx).pop();
                },
                child: const Text('清零花费统计'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(libraryStatsProvider).valueOrNull;
    final notifier = ref.read(settingsProvider.notifier);
    final g = StarfolioGlassTheme.of(context);
    final useBottomInset = MediaQuery.sizeOf(context).width < 720;
    final bottomPad =
        (useBottomInset ? 104.0 : 32.0) + MediaQuery.viewInsetsOf(context).bottom;

    ref.listen<AppSettings>(settingsProvider, (prev, next) {
      if (prev?.apiKey != next.apiKey && _apiKeyController.text.isEmpty) {
        _apiKeyController.text = next.apiKey;
      }
      if (!_syncedFromSettings) _syncControllers(next);
    });
    _syncControllers(settings);

    final previewName = NamingFormatter.formatFileName(
      template: settings.namingTemplate,
      categoryName: '日常记录',
      suggestedTitle: '阳光下打盹的橘猫',
      originalFileName: 'IMG_20261231.jpg',
      dateModified: DateTime(2026, 12, 31),
    );

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '设置',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                        ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '常用配置一目了然，高阶参数按需展开',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 14),

                  // 1. AI 服务连接（1 个 API Key 即可开箱）
                  GlassSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'AI 服务连接',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: (settings.hasApiKey
                                        ? const Color(0xFF169963)
                                        : Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant)
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                settings.hasApiKey ? '已连接' : '未配置',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: settings.hasApiKey
                                      ? const Color(0xFF169963)
                                      : Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _apiKeyController,
                          obscureText: _obscureApiKey,
                          decoration: InputDecoration(
                            labelText: '阿里云百炼 API Key',
                            hintText: 'sk-...',
                            isDense: true,
                            suffixIcon: IconButton(
                              onPressed: () => setState(
                                () => _obscureApiKey = !_obscureApiKey,
                              ),
                              icon: Icon(
                                _obscureApiKey
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                size: 19,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed: _testingConnection ? null : _testAndSaveApi,
                          icon: _testingConnection
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.check_rounded, size: 18),
                          label: Text(_testingConnection ? '连接测试中…' : '测试并保存'),
                        ),
                        if (_testMessage != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _testMessage!,
                            style: TextStyle(
                              fontSize: 12,
                              color: _testOk
                                  ? const Color(0xFF169963)
                                  : Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                        const Divider(height: 20),
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setState(
                              () => _apiAdvancedOpen = !_apiAdvancedOpen),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '自定义接口与模型（高级）',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                ),
                              ),
                              Icon(
                                _apiAdvancedOpen
                                    ? Icons.expand_less_rounded
                                    : Icons.expand_more_rounded,
                                size: 18,
                              ),
                            ],
                          ),
                        ),
                        if (_apiAdvancedOpen) ...[
                          const SizedBox(height: 10),
                          TextField(
                            controller: _baseUrlController,
                            decoration: const InputDecoration(
                              labelText: 'Base URL',
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _primaryModelController,
                                  decoration: const InputDecoration(
                                    labelText: '主力模型',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: _secondaryModelController,
                                  decoration: const InputDecoration(
                                    labelText: '复判模型',
                                    isDense: true,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 2. 隐私与安全
                  GlassSurfaceCard(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '隐私与安全',
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('本地敏感图拦截'),
                          subtitle: const Text('身份证、银行卡离线拦截不上传'),
                          value: settings.privacyFilterEnabled,
                          onChanged: (v) => notifier.update(
                            settings.copyWith(privacyFilterEnabled: v),
                          ),
                        ),
                        const Divider(),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('排除相册'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '已选 ${settings.excludedAlbums.length} 个',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const Icon(Icons.chevron_right_rounded),
                            ],
                          ),
                          onTap: _pickExcludedAlbums,
                        ),
                        const Divider(),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('自定义敏感词'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${settings.customSensitiveKeywords.length} 个词',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const Icon(Icons.chevron_right_rounded),
                            ],
                          ),
                          onTap: _manageSensitiveKeywords,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 3. 整理与命名（含 M2 物理整理与后台扫描）
                  GlassSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '整理与命名',
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final (label, tpl) in _namingPresets)
                              ChoiceChip(
                                label: Text(label),
                                selected: settings.namingTemplate == tpl,
                                onSelected: (_) => notifier.update(
                                  settings.copyWith(namingTemplate: tpl),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: g.accentSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            previewName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: g.accent,
                            ),
                          ),
                        ),
                        const Divider(height: 20),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('高把握度自动物理整理'),
                          subtitle: const Text('≥ 85% 自动移动改名，可一键撤销'),
                          value: settings.autoPhysicalOrganize,
                          onChanged: _toggleAutoPhysical,
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('相机目录仅虚拟分类'),
                          subtitle: const Text('保护 DCIM/Camera 避免云相册误同步'),
                          value: settings.cameraVirtualOnly,
                          onChanged: (v) => notifier.update(
                            settings.copyWith(cameraVirtualOnly: v),
                          ),
                        ),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('整理记录与一键撤销'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => const MoveLedgerPage(),
                            ),
                          ),
                        ),
                        const Divider(),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('充电 + Wi-Fi 定时扫描'),
                          subtitle: const Text('仅扫描入「待归类」与查重，不自动扣费'),
                          value: settings.backgroundScanEnabled,
                          onChanged: _toggleBackgroundScan,
                        ),
                        const Divider(height: 16),
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setState(() =>
                              _classifyAdvancedOpen = !_classifyAdvancedOpen),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '高级识别偏好（把握度 / 速度 / 预算保护）',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                ),
                              ),
                              Icon(
                                _classifyAdvancedOpen
                                    ? Icons.expand_less_rounded
                                    : Icons.expand_more_rounded,
                                size: 18,
                              ),
                            ],
                          ),
                        ),
                        if (_classifyAdvancedOpen) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              const Expanded(child: Text('判定把握度')),
                              Text(
                                settings.confidenceThreshold.toStringAsFixed(2),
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
                          Row(
                            children: [
                              const Expanded(child: Text('并发速度')),
                              Text('${settings.concurrency}'),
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
                          TextField(
                            controller: _budgetController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: '单次预算保护上限（元，0 不限制）',
                              prefixText: '¥ ',
                              isDense: true,
                            ),
                            onSubmitted: (v) {
                              final parsed = double.tryParse(v.trim()) ?? 0.0;
                              notifier.update(
                                settings.copyWith(
                                  budgetLimitCny: parsed < 0 ? 0.0 : parsed,
                                ),
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 4. 双色液态玻璃外观
                  GlassSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '外观风格',
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<ThemeMode>(
                            segments: const [
                              ButtonSegment(
                                value: ThemeMode.system,
                                label: Text('跟随系统'),
                              ),
                              ButtonSegment(
                                value: ThemeMode.light,
                                label: Text('晴空浅玻璃'),
                              ),
                              ButtonSegment(
                                value: ThemeMode.dark,
                                label: Text('深空暗玻璃'),
                              ),
                            ],
                            selected: {settings.themeMode},
                            onSelectionChanged: (next) => notifier.update(
                              settings.copyWith(themeMode: next.first),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 5. 紧凑索引与花费概览
                  GlassSurfaceCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    onTap: () => _showUsageDetails(context, settings),
                    child: Row(
                      children: [
                        Text(
                          '已索引 ${stats?.totalPhotos ?? 0} 张',
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const Spacer(),
                        Text(
                          '累计估算 ¥${settings.estimatedCostCny.toStringAsFixed(4)}',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                        const Icon(Icons.chevron_right_rounded, size: 18),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
