import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/config_backup_codec.dart';
import '../../core/utils/naming_formatter.dart';
import '../../core/utils/prompt_builder.dart';
import '../../data/models/domain_models.dart';
import '../../data/repositories/settings_repository.dart';
import '../../data/services/ai_trace_logger.dart';
import '../../data/services/native_file_ops_service.dart';
import '../../data/services/privacy_lock_service.dart';
import '../../shared/widgets/app_toast.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/motion_widgets.dart';
import '../albums/privacy_lock_gate.dart';
import 'api_key_guide_sheet.dart';
import 'character_glossary_sheet.dart';
import 'move_ledger_page.dart';
import 'usage_stats_page.dart';
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage>
    with AutomaticKeepAliveClientMixin {
  static const _namingPresets = <(String, String)>[
    ('日期_分类_标题', '{YYYYMMDD}_{分类}_{AI标题}'),
    ('分类_标题', '{分类}_{AI标题}'),
    ('极简标题', '{AI标题}'),
  ];

  static const _primaryModelPresets = <(String, String)>[
    ('qwen3.5-flash', '推荐 · 极速低价原生多模态（¥0.2/¥2.0 百万Token）'),
    ('qwen3.8-flash', '新一代高速多模态 · 1M 上下文（¥0.8/¥2.7）'),
    ('qwen3-vl-plus', '专精视觉理解与空间感知（¥1.0/¥10.0）'),
    ('qwen3.7-plus', '均衡高精度多模态（¥2.0/¥8.0）'),
    ('qwen4-max', '旗舰多模态 · 复杂推理（¥10.0/¥30.0）'),
  ];

  static const _secondaryModelPresets = <(String, String)>[
    ('qwen3-vl-plus', '推荐 · 样图对比专精复判（¥1.0/¥10.0）'),
    ('qwen3.7-plus', '均衡高精度多模态复判（¥2.0/¥8.0）'),
    ('qwen4-max', '旗舰视觉复判精度（¥10.0/¥30.0）'),
    ('qwen3.8-flash', '新一代高速复判（¥0.8/¥2.7）'),
    ('qwen3.5-flash', '极速低价省流复判（¥0.2/¥2.0）'),
  ];

  final _apiKeyController = TextEditingController();
  final _baseUrlController = TextEditingController();
  final _templateController = TextEditingController();

  bool _obscureApiKey = true;
  bool _testingConnection = false;
  String? _testMessage;
  bool _testOk = false;
  bool _apiAdvancedOpen = false;
  bool _customTemplateOpen = false;
  bool _automationOpen = false;
  bool _classifyAdvancedOpen = false;
  bool _developerSectionOpen = true;
  bool _syncedFromSettings = false;
  int _versionTapCount = 0;
  DateTime? _lastVersionTapAt;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _apiKeyController.dispose();
    _baseUrlController.dispose();
    _templateController.dispose();
    super.dispose();
  }

  void _syncControllers(AppSettings s) {
    if (_syncedFromSettings) return;
    _apiKeyController.text = s.apiKey;
    _baseUrlController.text = s.baseUrl;
    _templateController.text = s.namingTemplate;
    final isPreset = _namingPresets.any((e) => e.$2 == s.namingTemplate);
    if (!_customTemplateOpen) {
      _customTemplateOpen = !isPreset;
    }
    // 仅在异步配置水合完成后锁定，避免默认值抢先锁死覆写用户已保存配置。
    if (ref.read(settingsProvider.notifier).isHydrated) {
      _syncedFromSettings = true;
    }
  }

  Future<void> _testAndSaveApi() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _testingConnection = true;
      _testMessage = null;
    });
    final current = ref.read(settingsProvider);
    final apiKey = _apiKeyController.text.trim();
    final baseUrl = _baseUrlController.text.trim().isEmpty
        ? AppDefaults.defaultBaseUrl
        : _baseUrlController.text.trim();

    await ref.read(settingsProvider.notifier).update(
          current.copyWith(apiKey: apiKey, baseUrl: baseUrl),
        );

    final result = await ref.read(bailianApiClientProvider).testConnection(
          baseUrl: baseUrl,
          apiKey: apiKey,
          model: current.primaryModel,
        );
    if (!mounted) return;
    setState(() {
      _testingConnection = false;
      _testOk = result.ok;
      _testMessage = result.message;
    });
  }

  /// 统一液态玻璃风格的模型选择弹窗（推荐预设 + 动态拉取远端模型 + 自定义输入）。
  Future<void> _pickModel({
    required String title,
    required String currentValue,
    required List<(String, String)> presets,
    required ValueChanged<String> onSelected,
  }) async {
    final baseUrl = _baseUrlController.text.trim().isEmpty
        ? AppDefaults.defaultBaseUrl
        : _baseUrlController.text.trim();
    final apiKey = _apiKeyController.text.trim();
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ModelPickerSheet(
        title: title,
        currentValue: currentValue,
        presets: presets,
        baseUrl: baseUrl,
        apiKey: apiKey,
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == '__CUSTOM__') {
      final custom = await showDialog<String>(
        context: context,
        builder: (_) => _CustomModelDialog(
          title: title,
          initialValue: currentValue,
        ),
      );
      if (custom != null && custom.trim().isNotEmpty) {
        onSelected(custom.trim());
      }
      return;
    }
    onSelected(choice);
  }

  Future<void> _pickExcludedAlbums() async {
    final albums = await ref.read(mediaScanServiceProvider).fetchAlbums();
    if (!mounted) return;
    if (albums.isEmpty) {
      showAppSnackBar(context, '未读取到相册目录，请先授权相册读取权限');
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '点右侧复选框排除，点相册名在文件管理器中查看',
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final album in albums) ...[
                        Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () async {
                                  final pathToOpen =
                                      album.relativePath.isNotEmpty
                                          ? album.relativePath
                                          : album.name;
                                  final ok = await ref
                                      .read(nativeFileOpsServiceProvider)
                                      .openFolder(
                                        pathToOpen,
                                        mediaStoreId: album.sampleMediaStoreId,
                                      );
                                  if (!ok) {
                                    await Clipboard.setData(
                                      ClipboardData(text: pathToOpen),
                                    );
                                    if (mounted) {
                                      showAppSnackBar(context, '未找到可用的文件管理器，已复制文件夹路径');
                                    }
                                  }
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              album.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(ctx)
                                                  .textTheme
                                                  .bodyMedium
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                            const SizedBox(height: 1),
                                            Text(
                                              album.relativePath.isNotEmpty
                                                  ? '${album.assetCount} 张 · ${album.relativePath}'
                                                  : '${album.assetCount} 张',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(ctx)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    color: Theme.of(ctx)
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Icon(
                                        Icons.open_in_new_rounded,
                                        size: 16,
                                        color: Theme.of(ctx)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: 0.8),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Checkbox(
                              value: selected.contains(album.name),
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
                      ],
                    ],
                  ),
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
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _SensitiveKeywordsSheet(),
    );
  }

  Future<void> _openDiagnosticLogs() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _AiDiagnosticLogSheet(),
    );
  }

  Future<void> _pickDefaultFolderOpener() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _DefaultFolderOpenerSheet(),
    );
  }

  Future<void> _openConfigBackupSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const ConfigBackupSheet(),
    );
  }

  Future<void> _handleVersionTap() async {
    final current = ref.read(settingsProvider);
    if (current.developerModeEnabled) {
      showAppSnackBar(context, '当前已处于开发者模式');
      return;
    }
    final now = DateTime.now();
    if (_lastVersionTapAt == null ||
        now.difference(_lastVersionTapAt!) > const Duration(seconds: 2)) {
      _versionTapCount = 1;
    } else {
      _versionTapCount++;
    }
    _lastVersionTapAt = now;

    if (_versionTapCount >= 5) {
      _versionTapCount = 0;
      _lastVersionTapAt = null;
      setState(() => _developerSectionOpen = true);
      await ref
          .read(settingsProvider.notifier)
          .update(current.copyWith(developerModeEnabled: true));
      if (!mounted) return;
      showAppSnackBar(context, '已进入开发者模式');
      return;
    }
    if (_versionTapCount >= 3) {
      final remaining = 5 - _versionTapCount;
      showAppSnackBar(context, '再点 $remaining 次进入开发者模式');
    }
  }

  Future<void> _exitDeveloperMode() async {
    final current = ref.read(settingsProvider);
    ref.read(previewFirstLaunchProvider.notifier).state = false;
    _versionTapCount = 0;
    _lastVersionTapAt = null;
    await ref
        .read(settingsProvider.notifier)
        .update(current.copyWith(developerModeEnabled: false));
    if (!mounted) return;
    showAppSnackBar(context, '已退出开发者模式');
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
              '开启自动物理整理需要文件管理权限。归入自定义分类的照片将自动整理，全程记录账本支持一键撤销。',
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

  Future<void> _syncBackgroundSchedules({
    required String autoClassifyMode,
  }) async {
    final current = ref.read(settingsProvider);
    final next = current.copyWith(
      backgroundScanEnabled: false,
      backgroundAutoClassifyMode: autoClassifyMode,
    );
    await ref.read(settingsProvider.notifier).update(next);
    try {
      await ref.read(backgroundSyncServiceProvider).syncSchedules(
            scanEnabled: false,
            autoClassifyMode: next.backgroundAutoClassifyMode,
          );
    } catch (_) {
      // 忽略测试环境无平台通道
    }
  }

  String _autoClassifyModeHint(String mode) {
    switch (mode) {
      case BackgroundAutoClassifyMode.chargingWifi:
        return '仅在充电且连接 Wi-Fi 时自动整理「待归类」中的照片（每小时检查，每轮最多 20 张）';
      case BackgroundAutoClassifyMode.realtime:
        return '前台感知新图自动整理「待归类」中的照片，后台每 15 分钟兜底（消耗网络流量，每轮最多 20 张）';
      default:
        return '仅整理「待归类」中的照片；当前仅在你手动点击「AI 整理」时调用云端模型';
    }
  }

  Future<void> _confirmResetUsage() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清零累计花费统计？'),
        content: const Text('仅清空设置页的累计 Tokens 与估算费用显示，不影响相册照片和历史记录。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认清零'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await ref.read(settingsProvider.notifier).resetUsageStats();
      if (!mounted) return;
      showAppSnackBar(context, '已清零累计花费统计');
    }
  }

  void _openUsageStats(BuildContext context) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const UsageStatsPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(libraryStatsProvider).valueOrNull;
    final notifier = ref.read(settingsProvider.notifier);
    final g = StarfolioGlassTheme.of(context);
    final useBottomInset = MediaQuery.sizeOf(context).width < 720;
    final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;
    final baseBottomPad =
        useBottomInset ? (116.0 + bottomSafe) : (32.0 + bottomSafe);

    ref.listen<AppSettings>(settingsProvider, (prev, next) {
      if (!_syncedFromSettings) {
        _syncControllers(next);
      } else {
        if (prev?.apiKey != next.apiKey && _apiKeyController.text.isEmpty) {
          _apiKeyController.text = next.apiKey;
        }
        if (prev?.namingTemplate != next.namingTemplate &&
            _templateController.text != next.namingTemplate) {
          _templateController.text = next.namingTemplate;
        }
      }
    });
    _syncControllers(settings);

    final previewName = NamingFormatter.formatFileName(
      template: settings.namingTemplate,
      categoryName: '日常记录',
      suggestedTitle: '阳光下打盹的橘猫',
      originalFileName: 'IMG_20261231.jpg',
      dateModified: DateTime(2026, 12, 31),
    );

    final isPresetSelected =
        _namingPresets.any((e) => e.$2 == settings.namingTemplate);
    final privacyLockEnabled = ref.watch(
      privacyLockStateProvider.select((s) => s.isLockEnabled),
    );

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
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

                  // 1. AI 服务连接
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
                            TextButton.icon(
                              onPressed: () => showApiKeyGuideSheet(context),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: const Icon(
                                Icons.help_outline_rounded,
                                size: 15,
                              ),
                              label: const Text(
                                '获取指引',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                            const SizedBox(width: 6),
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
                              AnimatedExpandArrow(expanded: _apiAdvancedOpen),
                            ],
                          ),
                        ),
                        AnimatedExpandableSection(
                          expanded: _apiAdvancedOpen,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const SizedBox(height: 10),
                              TextField(
                                controller: _baseUrlController,
                                decoration: const InputDecoration(
                                  labelText: 'Base URL',
                                  isDense: true,
                                ),
                              ),
                              const SizedBox(height: 10),
                              _ModelSelectTile(
                                label: '主力模型',
                                value: settings.primaryModel,
                                onTap: () => _pickModel(
                                  title: '选择主力模型',
                                  currentValue: settings.primaryModel,
                                  presets: _primaryModelPresets,
                                  onSelected: (model) => notifier.update(
                                    settings.copyWith(primaryModel: model),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              _ModelSelectTile(
                                label: '复判模型',
                                value: settings.secondaryModel,
                                onTap: () => _pickModel(
                                  title: '选择样图复判模型',
                                  currentValue: settings.secondaryModel,
                                  presets: _secondaryModelPresets,
                                  onSelected: (model) => notifier.update(
                                    settings.copyWith(secondaryModel: model),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 2. 扫描与隐私安全（保护应用/游戏内置资源与敏感图）
                  GlassSurfaceCard(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '扫描与隐私安全',
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('仅扫描常用用户目录'),
                          subtitle: const Text(
                            '默认关闭；开启后仅扫 DCIM / Pictures / Download / Documents，如需排除特定目录建议在下方「排除相册」勾选',
                          ),
                          value: settings.scanUserDirsOnly,
                          onChanged: (v) => notifier.update(
                            settings.copyWith(scanUserDirsOnly: v),
                          ),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('自动排除应用缓存与资源'),
                          subtitle: const Text(
                            '拦截 Android/data、隐藏目录与包名贴图，严禁物理移动',
                          ),
                          value: settings.excludeAppResourceDirs,
                          onChanged: (v) => notifier.update(
                            settings.copyWith(excludeAppResourceDirs: v),
                          ),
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
                        const Divider(),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('隐私相册本地锁'),
                          subtitle: const Text('为「隐私与排除」相册设置本地 PIN 与快捷解锁'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                privacyLockEnabled ? '已开启' : '未开启',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: privacyLockEnabled
                                          ? Theme.of(context)
                                              .colorScheme
                                              .primary
                                          : null,
                                      fontWeight: privacyLockEnabled
                                          ? FontWeight.w600
                                          : null,
                                    ),
                              ),
                              const Icon(Icons.chevron_right_rounded),
                            ],
                          ),
                          onTap: () => showPrivacyLockSetupDialog(context),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 3. 整理、命名与角色词典（高频项外露，物理与后台自动化收拢）
                  GlassSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '整理、命名与角色词典',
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
                                showCheckmark: false,
                                label: Text(label),
                                selected: !_customTemplateOpen &&
                                    settings.namingTemplate == tpl,
                                onSelected: (_) {
                                  setState(() => _customTemplateOpen = false);
                                  _templateController.text = tpl;
                                  notifier.update(
                                    settings.copyWith(namingTemplate: tpl),
                                  );
                                },
                              ),
                            ChoiceChip(
                              showCheckmark: false,
                              label: const Text('自定义'),
                              selected:
                                  _customTemplateOpen || !isPresetSelected,
                              onSelected: (_) =>
                                  setState(() => _customTemplateOpen = true),
                            ),
                          ],
                        ),
                        AnimatedExpandableSection(
                          expanded: _customTemplateOpen || !isPresetSelected,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const SizedBox(height: 10),
                              TextField(
                                controller: _templateController,
                                decoration: const InputDecoration(
                                  labelText: '自定义命名模板',
                                  hintText: '{YYYYMMDD}_{分类}_{AI标题}',
                                  isDense: true,
                                ),
                                onChanged: (v) {
                                  if (v.trim().isNotEmpty) {
                                    notifier.update(
                                      settings.copyWith(
                                        namingTemplate: v.trim(),
                                      ),
                                    );
                                  }
                                },
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '点击插入占位符：',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final token in const [
                                    '{YYYYMMDD}',
                                    '{YYYY}',
                                    '{MM}',
                                    '{DD}',
                                    '{分类}',
                                    '{AI标题}',
                                  ])
                                    ActionChip(
                                      visualDensity: VisualDensity.compact,
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      label: Text(
                                        token,
                                        style: const TextStyle(fontSize: 11.5),
                                      ),
                                      onPressed: () {
                                        final value = _templateController.value;
                                        final text = value.text;
                                        final sel = value.selection;
                                        final start = sel.isValid
                                            ? sel.start
                                            : text.length;
                                        final end =
                                            sel.isValid ? sel.end : text.length;
                                        final nextText =
                                            text.replaceRange(start, end, token);
                                        _templateController.value =
                                            TextEditingValue(
                                          text: nextText,
                                          selection: TextSelection.collapsed(
                                            offset: start + token.length,
                                          ),
                                        );
                                        notifier.update(
                                          settings.copyWith(
                                            namingTemplate: nextText.trim(),
                                          ),
                                        );
                                      },
                                    ),
                                ],
                              ),
                            ],
                          ),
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
                        const Divider(height: 16),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('常驻角色词典'),
                          subtitle: const Text('边缘角色与 OC 特征参考，支持看图提取'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${settings.characterGlossary.length} 个',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const Icon(Icons.chevron_right_rounded),
                            ],
                          ),
                          onTap: () => showCharacterGlossarySheet(context),
                        ),
                        const Divider(),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('配置备份与恢复'),
                          subtitle: const Text('导出或导入规则、角色词典与阈值（不含 API Key）'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _openConfigBackupSheet,
                        ),
                        const Divider(),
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
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('文件定位方式'),
                          trailing: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 168),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    settings.hasDefaultFolderOpener
                                        ? (settings.defaultFolderOpenerLabel
                                                .isNotEmpty
                                            ? settings.defaultFolderOpenerLabel
                                            : '已设默认应用')
                                        : '每次手动选择',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                ),
                                const Icon(Icons.chevron_right_rounded),
                              ],
                            ),
                          ),
                          onTap: _pickDefaultFolderOpener,
                        ),
                        const Divider(height: 12),
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setState(
                            () => _automationOpen = !_automationOpen,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '物理整理与后台自动化',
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
                                AnimatedExpandArrow(expanded: _automationOpen),
                              ],
                            ),
                          ),
                        ),
                        AnimatedExpandableSection(
                          expanded: _automationOpen,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('自动物理整理'),
                                subtitle: const Text(
                                  '开启后，归入自定义分类的照片将自动整理，全程记录可撤销',
                                ),
                                value: settings.autoPhysicalOrganize,
                                onChanged: _toggleAutoPhysical,
                              ),
                              AnimatedExpandableSection(
                                expanded: settings.autoPhysicalOrganize,
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: SizedBox(
                                    width: double.infinity,
                                    child: SegmentedButton<String>(
                                      key: const ValueKey(
                                        'physical_action_mode_segmented',
                                      ),
                                      showSelectedIcon: false,
                                      style: const ButtonStyle(
                                        visualDensity: VisualDensity.compact,
                                        padding: WidgetStatePropertyAll(
                                          EdgeInsets.symmetric(horizontal: 6),
                                        ),
                                      ),
                                      segments: const [
                                        ButtonSegment(
                                          value:
                                              PhysicalActionType.moveAndRename,
                                          label: Text(
                                            '移动并重命名',
                                            maxLines: 1,
                                            softWrap: false,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        ButtonSegment(
                                          value: PhysicalActionType.move,
                                          label: Text(
                                            '仅移动',
                                            maxLines: 1,
                                            softWrap: false,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        ButtonSegment(
                                          value: PhysicalActionType.rename,
                                          label: Text(
                                            '仅重命名',
                                            maxLines: 1,
                                            softWrap: false,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                      selected: {settings.physicalActionMode},
                                      onSelectionChanged: (next) =>
                                          notifier.update(
                                        settings.copyWith(
                                          physicalActionMode: next.first,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('相机目录仅虚拟分类'),
                                subtitle:
                                    const Text('保护 DCIM/Camera 避免云相册误同步'),
                                value: settings.cameraVirtualOnly,
                                onChanged: (v) => notifier.update(
                                  settings.copyWith(cameraVirtualOnly: v),
                                ),
                              ),
                              const Divider(height: 12),
                              Padding(
                                padding:
                                    const EdgeInsets.only(top: 6, bottom: 8),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      '后台自动整理（AI 分类）',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyLarge
                                          ?.copyWith(
                                              fontWeight: FontWeight.w500),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _autoClassifyModeHint(
                                        settings.backgroundAutoClassifyMode,
                                      ),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                    const SizedBox(height: 10),
                                    SizedBox(
                                      width: double.infinity,
                                      child: SegmentedButton<String>(
                                        showSelectedIcon: false,
                                        segments: const [
                                          ButtonSegment(
                                            value:
                                                BackgroundAutoClassifyMode.off,
                                            label: Text(
                                              '关闭',
                                              maxLines: 1,
                                              softWrap: false,
                                            ),
                                          ),
                                          ButtonSegment(
                                            value: BackgroundAutoClassifyMode
                                                .chargingWifi,
                                            label: Text(
                                              '充电+Wi-Fi',
                                              maxLines: 1,
                                              softWrap: false,
                                            ),
                                          ),
                                          ButtonSegment(
                                            value: BackgroundAutoClassifyMode
                                                .realtime,
                                            label: Text(
                                              '实时',
                                              maxLines: 1,
                                              softWrap: false,
                                            ),
                                          ),
                                        ],
                                        selected: {
                                          settings.backgroundAutoClassifyMode,
                                        },
                                        onSelectionChanged: (next) =>
                                            _syncBackgroundSchedules(
                                          autoClassifyMode: next.first,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 4. 外观与进阶参数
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
                            showSelectedIcon: false,
                            style: const ButtonStyle(
                              visualDensity: VisualDensity.compact,
                              padding: WidgetStatePropertyAll(
                                EdgeInsets.symmetric(horizontal: 8),
                              ),
                            ),
                            segments: const [
                              ButtonSegment(
                                value: ThemeMode.system,
                                label: Text(
                                  '自动',
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                              ButtonSegment(
                                value: ThemeMode.light,
                                label: Text(
                                  '晴空浅',
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                              ButtonSegment(
                                value: ThemeMode.dark,
                                label: Text(
                                  '深空暗',
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                            ],
                            selected: {settings.themeMode},
                            onSelectionChanged: (next) => notifier.update(
                              settings.copyWith(themeMode: next.first),
                            ),
                          ),
                        ),
                        const Divider(height: 20),
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setState(() =>
                              _classifyAdvancedOpen = !_classifyAdvancedOpen),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '高级识别偏好（阈值 / 并发）',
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
                              AnimatedExpandArrow(
                                expanded: _classifyAdvancedOpen,
                              ),
                            ],
                          ),
                        ),
                        AnimatedExpandableSection(
                          expanded: _classifyAdvancedOpen,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  const Expanded(child: Text('判定把握度')),
                                  Text(
                                    settings.confidenceThreshold
                                        .toStringAsFixed(2),
                                  ),
                                ],
                              ),
                              Text(
                                '低于此值将退回「待归类」',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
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
                                  const Expanded(child: Text('样图复判上限')),
                                  Text(
                                    settings.referenceVerifyMaxConfidence
                                        .toStringAsFixed(2),
                                  ),
                                ],
                              ),
                              Text(
                                '命中样图类时低于此值才走 768px 复核（1.00 为全核验）；跨类防漏网始终核验',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                              Slider(
                                value: settings.referenceVerifyMaxConfidence
                                    .clamp(
                                  AppDefaults.minReferenceVerifySkipThreshold,
                                  AppDefaults.maxReferenceVerifySkipThreshold,
                                ),
                                min:
                                    AppDefaults.minReferenceVerifySkipThreshold,
                                max:
                                    AppDefaults.maxReferenceVerifySkipThreshold,
                                divisions: 8,
                                onChanged: (v) => notifier.update(
                                  settings.copyWith(
                                    referenceVerifyMaxConfidence: v,
                                  ),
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
                              const Divider(),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  '清零累计花费统计',
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                                subtitle: const Text('不影响已分类照片与数据库历史'),
                                trailing: const Icon(Icons.restart_alt_rounded),
                                onTap: _confirmResetUsage,
                              ),
                            ],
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
                    onTap: () => _openUsageStats(context),
                    child: Row(
                      children: [
                        Text(
                          '已索引 ${stats?.totalPhotos ?? 0} 张',
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '用量与模型对比 · ¥${settings.estimatedCostCny.toStringAsFixed(4)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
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
                        const SizedBox(width: 2),
                        const Icon(Icons.chevron_right_rounded, size: 18),
                      ],
                    ),
                  ),
                  if (settings.developerModeEnabled) ...[
                    const SizedBox(height: 12),
                    GlassSurfaceCard(
                      key: const ValueKey('settings_developer_options_card'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => setState(
                              () =>
                                  _developerSectionOpen = !_developerSectionOpen,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.developer_mode_rounded,
                                    size: 18,
                                    color: g.accent,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '开发者选项',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                                  AnimatedExpandArrow(
                                    expanded: _developerSectionOpen,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          AnimatedExpandableSection(
                            expanded: _developerSectionOpen,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const SizedBox(height: 6),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('切换为首次使用状态（预览新手引导）'),
                                  subtitle: const Text(
                                    '仅在首页预览冷启动新手引导，绝不删除 API Key、规则或相册数据',
                                  ),
                                  value: ref.watch(previewFirstLaunchProvider),
                                  onChanged: (v) {
                                    ref
                                        .read(
                                          previewFirstLaunchProvider.notifier,
                                        )
                                        .state = v;
                                    showAppSnackBar(
                                      context,
                                      v
                                          ? '已开启首次使用预览，返回相册首页即可查看'
                                          : '已关闭首次使用预览',
                                    );
                                  },
                                ),
                                const Divider(height: 12),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('开发者 AI 诊断日志'),
                                  subtitle: const Text(
                                    '仅本地脱敏记录输入输出，不存密钥、原图或敏感拦截正文',
                                  ),
                                  value: settings.aiDiagnosticLogEnabled,
                                  onChanged: (v) => notifier.update(
                                    settings.copyWith(
                                      aiDiagnosticLogEnabled: v,
                                    ),
                                  ),
                                ),
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('查看与导出诊断日志'),
                                  trailing: const Icon(
                                    Icons.chevron_right_rounded,
                                  ),
                                  onTap: _openDiagnosticLogs,
                                ),
                                const Divider(height: 12),
                                OutlinedButton.icon(
                                  onPressed: _exitDeveloperMode,
                                  icon: const Icon(
                                    Icons.logout_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('退出开发者模式'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  // 6. 当前版本（连点 5 次进入开发者模式）
                  GlassSurfaceCard(
                    key: const ValueKey('settings_version_tile'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    onTap: _handleVersionTap,
                    child: Row(
                      children: [
                        Text(
                          '当前版本',
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        if (settings.developerModeEnabled) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: g.accentSoft,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              '开发者',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: g.accent,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            AppDefaults.appVersionDisplay,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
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
                      ],
                    ),
                  ),
                  KeyboardInsetSpacer(extra: baseBottomPad),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModelSelectTile extends StatelessWidget {
  const _ModelSelectTile({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final g = StarfolioGlassTheme.of(context);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: g.isDark
                ? const Color(0x14FFFFFF)
                : const Color(0xB8FFFFFF),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: scheme.outline),
          ),
          child: Row(
            children: [
              Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModelPickerSheet extends ConsumerStatefulWidget {
  const _ModelPickerSheet({
    required this.title,
    required this.currentValue,
    required this.presets,
    required this.baseUrl,
    required this.apiKey,
  });

  final String title;
  final String currentValue;
  final List<(String, String)> presets;
  final String baseUrl;
  final String apiKey;

  @override
  ConsumerState<_ModelPickerSheet> createState() => _ModelPickerSheetState();
}

class _ModelPickerSheetState extends ConsumerState<_ModelPickerSheet> {
  bool _loadingRemote = false;
  bool _onlyMultimodal = true;
  String? _remoteError;
  List<String>? _remoteModels;

  static bool _isLikelyMultimodal(String modelId) {
    final lower = modelId.toLowerCase();
    return lower.contains('vl') ||
        lower.contains('omni') ||
        lower.contains('qwen3.5') ||
        lower.contains('qwen3.6') ||
        lower.contains('qwen3.7') ||
        lower.contains('qwen3.8') ||
        lower.contains('qwen4') ||
        lower.contains('kimi') ||
        lower.contains('vision');
  }

  Future<void> _fetchRemoteModels() async {
    if (widget.apiKey.trim().isEmpty) {
      setState(() => _remoteError = '请先填写 API Key 再拉取可用模型');
      return;
    }
    setState(() {
      _loadingRemote = true;
      _remoteError = null;
    });
    try {
      final models =
          await ref.read(bailianApiClientProvider).fetchAvailableModels(
                baseUrl: widget.baseUrl,
                apiKey: widget.apiKey,
              );
      if (!mounted) return;
      final prioritized = List<String>.from(models)
        ..sort((a, b) {
          final aMm = _isLikelyMultimodal(a) ? 0 : 1;
          final bMm = _isLikelyMultimodal(b) ? 0 : 1;
          if (aMm != bMm) return aMm.compareTo(bMm);
          final aQwen = a.toLowerCase().contains('qwen') ? 0 : 1;
          final bQwen = b.toLowerCase().contains('qwen') ? 0 : 1;
          if (aQwen != bQwen) return aQwen.compareTo(bQwen);
          return a.compareTo(b);
        });
      setState(() {
        _remoteModels = prioritized;
        _loadingRemote = false;
        if (prioritized.isEmpty) {
          _remoteError = '接口返回了空的模型列表';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _remoteError = '$e';
        _loadingRemote = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.78;
    final presetIds = widget.presets.map((e) => e.$1).toSet();
    final remoteItems = (_remoteModels ?? const <String>[])
        .where((id) => !presetIds.contains(id))
        .where((id) => !_onlyMultimodal || _isLikelyMultimodal(id))
        .toList(growable: false);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(
              widget.title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            for (final (modelId, subtitle) in widget.presets)
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                title: Text(
                  modelId,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(subtitle),
                trailing: modelId == widget.currentValue
                    ? Icon(
                        Icons.check_rounded,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : null,
                onTap: () => Navigator.of(context).pop(modelId),
              ),
            const Divider(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _loadingRemote ? null : _fetchRemoteModels,
                    icon: _loadingRemote
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded, size: 18),
                    label: Text(
                      _loadingRemote ? '拉取中…' : '从当前接口拉取可用模型',
                    ),
                  ),
                ),
              ],
            ),
            if (_remoteError != null) ...[
              const SizedBox(height: 8),
              Text(
                _remoteError!,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            if (_remoteModels != null && _remoteModels!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ChoiceChip(
                    label: const Text('仅看多模态'),
                    selected: _onlyMultimodal,
                    onSelected: (_) => setState(() => _onlyMultimodal = true),
                  ),
                  ChoiceChip(
                    label: Text('全部（${_remoteModels!.length}）'),
                    selected: !_onlyMultimodal,
                    onSelected: (_) => setState(() => _onlyMultimodal = false),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (remoteItems.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    '当前筛选下无额外远端模型，可切换「全部」查看。',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                )
              else
                for (final modelId in remoteItems)
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    title: Text(
                      modelId,
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                    trailing: modelId == widget.currentValue
                        ? Icon(
                            Icons.check_rounded,
                            color: Theme.of(context).colorScheme.primary,
                          )
                        : null,
                    onTap: () => Navigator.of(context).pop(modelId),
                  ),
            ],
            const Divider(height: 16),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              leading: const Icon(Icons.edit_outlined),
              title: const Text('自定义模型名称…'),
              onTap: () => Navigator.of(context).pop('__CUSTOM__'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomModelDialog extends StatefulWidget {
  const _CustomModelDialog({
    required this.title,
    required this.initialValue,
  });

  final String title;
  final String initialValue;

  @override
  State<_CustomModelDialog> createState() => _CustomModelDialogState();
}

class _CustomModelDialogState extends State<_CustomModelDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: '模型名称',
          hintText: '如 qwen3.5-flash',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
          child: const Text('确定'),
        ),
      ],
    );
  }
}

/// 独立 StatefulWidget 弹窗，确保 TextEditingController 在关闭动画完成后安全 dispose，避免 `_dependents.isEmpty` 报错。
class _SensitiveKeywordsSheet extends ConsumerStatefulWidget {
  const _SensitiveKeywordsSheet();

  @override
  ConsumerState<_SensitiveKeywordsSheet> createState() =>
      _SensitiveKeywordsSheetState();
}

class _SensitiveKeywordsSheetState
    extends ConsumerState<_SensitiveKeywordsSheet> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '自定义敏感词',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              '照片 OCR 命中以下词汇时将拦截在本地，绝不上传云端。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    decoration: const InputDecoration(
                      hintText: '如：病历、合同、密码',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () {
                    final kw = _ctrl.text.trim();
                    if (kw.isEmpty || s.customSensitiveKeywords.contains(kw)) {
                      return;
                    }
                    ref.read(settingsProvider.notifier).update(
                          s.copyWith(
                            customSensitiveKeywords: [
                              ...s.customSensitiveKeywords,
                              kw,
                            ],
                          ),
                        );
                    _ctrl.clear();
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
                        ref.read(settingsProvider.notifier).update(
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
  }
}

/// 开发者 AI 脱敏诊断日志查看、复制与清空弹窗。
class _AiDiagnosticLogSheet extends ConsumerStatefulWidget {
  const _AiDiagnosticLogSheet();

  @override
  ConsumerState<_AiDiagnosticLogSheet> createState() =>
      _AiDiagnosticLogSheetState();
}

class _AiDiagnosticLogSheetState extends ConsumerState<_AiDiagnosticLogSheet> {
  bool _loading = true;
  AiTraceLogStats? _stats;
  List<Map<String, dynamic>> _entries = const [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final logger = ref.read(aiTraceLoggerProvider);
    final stats = await logger.getStats();
    final entries = await logger.readRecentEntries(limit: 100);
    if (!mounted) return;
    setState(() {
      _stats = stats;
      _entries = entries;
      _loading = false;
    });
  }

  Future<void> _copyAllJsonl() async {
    final raw = await ref.read(aiTraceLoggerProvider).readRawJsonl();
    if (!mounted) return;
    if (raw.trim().isEmpty) {
      showAppSnackBar(context, '当前没有可复制的诊断日志');
      return;
    }
    await Clipboard.setData(ClipboardData(text: raw));
    if (!mounted) return;
    showAppSnackBar(context, '已复制全部 JSONL 诊断日志到剪贴板');
  }

  Future<void> _clearAll() async {
    await ref.read(aiTraceLoggerProvider).clear();
    if (!mounted) return;
    setState(() => _loading = true);
    await _reload();
    if (!mounted) return;
    showAppSnackBar(context, '已清空诊断日志');
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.8;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'AI 诊断日志（本地脱敏）',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                _stats == null
                    ? '正在统计…'
                    : '共 ${_stats!.entryCount} 条 · ${_formatBytes(_stats!.fileSizeBytes)}（最多滚动保留 ${AiTraceLogger.defaultMaxEntries} 条）',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              if (_stats != null && _stats!.filePath.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  _stats!.filePath,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilledButton.icon(
                    onPressed: _copyAllJsonl,
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('复制全部 JSONL'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _reload,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('刷新'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _clearAll,
                    icon: const Icon(Icons.delete_outline_rounded, size: 16),
                    label: const Text('清空'),
                  ),
                ],
              ),
              const Divider(height: 18),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _entries.isEmpty
                        ? Center(
                            child: Text(
                              '暂无诊断日志。\n开启「开发者 AI 诊断日志」后执行试测或分类即可记录。',
                              textAlign: TextAlign.center,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          )
                        : ListView.separated(
                            itemCount: _entries.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 6),
                            itemBuilder: (ctx, index) {
                              final item = _entries[index];
                              final stage = item['stage']?.toString() ?? '-';
                              final photoName =
                                  item['photo_name']?.toString() ?? '';
                              final model = item['model']?.toString() ?? '';
                              final latency = item['latency_ms'];
                              final error = item['error']?.toString();
                              final parsed = item['parsed'];
                              final conf = parsed is Map
                                  ? parsed['confidence']
                                  : null;
                              final title = [
                                stage,
                                if (photoName.isNotEmpty) photoName,
                              ].join(' · ');
                              final subtitle = [
                                if (model.isNotEmpty) model,
                                if (conf != null) '置信度 $conf',
                                if (latency != null) '${latency}ms',
                                if (error != null && error.isNotEmpty) '异常',
                              ].join(' · ');

                              return Material(
                                color: scheme.surfaceContainerHighest
                                    .withValues(alpha: 0.45),
                                borderRadius: BorderRadius.circular(12),
                                child: ExpansionTile(
                                  tilePadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 2,
                                  ),
                                  childrenPadding: const EdgeInsets.fromLTRB(
                                    12,
                                    0,
                                    12,
                                    10,
                                  ),
                                  shape: const Border(),
                                  title: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(ctx)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  subtitle: subtitle.isNotEmpty
                                      ? Text(
                                          subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(ctx)
                                              .textTheme
                                              .labelSmall,
                                        )
                                      : null,
                                  children: [
                                    if (item['verify_trigger_reason'] != null)
                                      _buildTraceField(
                                        ctx,
                                        '复判触发',
                                        '${item['verify_trigger_reason']} ${item['verify_candidates'] ?? ''}',
                                      ),
                                    if (item['hit_reason'] != null)
                                      _buildTraceField(
                                        ctx,
                                        '拦截类型',
                                        item['hit_reason'].toString(),
                                      ),
                                    if (item['user_prompt'] != null)
                                      _buildTraceField(
                                        ctx,
                                        'User Prompt',
                                        item['user_prompt'].toString(),
                                      ),
                                    if (item['raw_response'] != null)
                                      _buildTraceField(
                                        ctx,
                                        'Raw Response',
                                        item['raw_response'].toString(),
                                      ),
                                    if (parsed is Map)
                                      _buildTraceField(
                                        ctx,
                                        'Parsed',
                                        const JsonEncoder.withIndent('  ')
                                            .convert(parsed),
                                      ),
                                    if (error != null && error.isNotEmpty)
                                      _buildTraceField(ctx, 'Error', error),
                                  ],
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

  Widget _buildTraceField(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 2),
          SelectableText(
            value,
            style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
          ),
        ],
      ),
    );
  }
}

/// 文件定位方式配置弹窗：支持切回「每次手动选择」或将任意已安装文件管理器设为默认。
class _DefaultFolderOpenerSheet extends ConsumerStatefulWidget {
  const _DefaultFolderOpenerSheet();

  @override
  ConsumerState<_DefaultFolderOpenerSheet> createState() =>
      _DefaultFolderOpenerSheetState();
}

class _DefaultFolderOpenerSheetState
    extends ConsumerState<_DefaultFolderOpenerSheet> {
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
    final rules = await ref
        .read(appDatabaseProvider)
        .getAllCategories(includeSystem: false);
    final settings = ref.read(settingsProvider);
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
    final effective =
        _pastedPayload.trim().isNotEmpty ? _pastedPayload : _importController.text;
    _validatePayload(effective);
  }

  void _validatePayload(String rawPayload) {
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      final parsed = ConfigBackupCodec.decode(rawPayload);
      setState(() {
        _parsedBackup = parsed;
        _parseError = null;
      });
    } on ConfigBackupException catch (e) {
      setState(() {
        _parsedBackup = null;
        _parseError = e.message;
      });
    } catch (e) {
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
      final existingRules = await db.getAllCategories(includeSystem: false);
      final existingSettings = ref.read(settingsProvider);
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
      final newHash = PromptBuilder.computeRuleSetHash(
        latestRules,
        characterGlossary: plan.nextSettings.characterGlossary,
      );
      await ref.read(settingsProvider.notifier).update(
            plan.nextSettings.copyWith(lastRuleSetHash: newHash),
          );
      ref.read(dataRevisionProvider.notifier).state++;

      if (!mounted) return;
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

  String _formatExportTime(DateTime dt) {
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final h = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $h:$min';
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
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
                                            '${_formatFileSize(_localBackups[i].sizeBytes)} · ${_formatExportTime(_localBackups[i].modifiedAt)}',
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
                                '校验通过（v${_parsedBackup!.schemaVersion} · ${_formatExportTime(_parsedBackup!.exportedAt)}）',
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
                          '命名模板：${_parsedBackup!.namingTemplate} · 把握度 ${_parsedBackup!.confidenceThreshold.toStringAsFixed(2)} / 复判上限 ${_parsedBackup!.referenceVerifyMaxConfidence.toStringAsFixed(2)}',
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
