import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/system_categories.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/app_toast.dart';

/// 设置页底部「关于我们」折叠栏内的内容区：
/// 包含产品简介、版本号（保留连点 5 次解锁开发者模式）、隐私使用声明与反馈与贡献。
class AboutSectionContent extends StatelessWidget {
  const AboutSectionContent({
    super.key,
    required this.developerModeEnabled,
    required this.onVersionTap,
  });

  final bool developerModeEnabled;
  final VoidCallback onVersionTap;

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        // 产品简介卡片
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: g.subtleFill,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: g.isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.04),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: g.accentSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.auto_awesome_rounded,
                      size: 18,
                      color: g.accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${AppDefaults.appName} · Starfolio',
                          style:
                              Theme.of(context).textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                        Text(
                          '纯客户端智能相册整理与检索工具',
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '零自建后端，直连阿里云百炼 OpenAI 兼容视觉模型；内置离线中文 OCR 与敏感信息硬拦截，支持 100% 自定义分类、角色词典与双色液态玻璃体验。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      height: 1.48,
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        // 当前版本（保留连点 5 次进入开发者模式彩蛋）
        InkWell(
          key: const ValueKey('settings_version_tile'),
          borderRadius: BorderRadius.circular(10),
          onTap: onVersionTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                Text(
                  '当前版本',
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (developerModeEnabled) ...[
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
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('隐私使用声明'),
          subtitle: const Text('零自建后端 · 本地离线 OCR 与敏感图硬拦截'),
          trailing: const Icon(Icons.chevron_right_rounded, size: 20),
          onTap: () => showPrivacyStatementDialog(context),
        ),
        const Divider(height: 1),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('反馈与贡献'),
          subtitle: const Text('GitHub 开源仓库 · 提 Issue / PR'),
          trailing: const Icon(Icons.chevron_right_rounded, size: 20),
          onTap: () => showFeedbackContributionDialog(context),
        ),
      ],
    );
  }
}

/// 展示隐私使用声明弹窗（4 视口安全滚动无溢出）。
Future<void> showPrivacyStatementDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      final glass = StarfolioGlassTheme.of(ctx);
      final surfaceColor =
          glass.isDark ? const Color(0xFF1A2033) : const Color(0xFFFFFFFF);

      return Dialog(
        backgroundColor: surfaceColor,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: glass.isDark
                ? Colors.white.withValues(alpha: 0.12)
                : Colors.black.withValues(alpha: 0.05),
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: glass.accentSoft,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.verified_user_outlined,
                        size: 20,
                        color: glass.accent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '隐私使用声明',
                        style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const _DeclarationBullet(
                  index: '1',
                  title: '零自建后端，数据纯本机存储',
                  body: '索引库、OCR 文本、分类规则、角色词典与回收站记录均仅保存在设备本地 SQLite 与加密存储中，开发者不收集、不上传任何个人相册信息。',
                ),
                const SizedBox(height: 10),
                const _DeclarationBullet(
                  index: '2',
                  title: '本地离线 OCR 与隐私硬拦截',
                  body: '文字识别基于端侧 ML Kit 中文离线模型执行；命中排除目录、身份证/银行卡校验规则或自定义敏感词的照片将被本地硬拦截，严禁上传云端。',
                ),
                const SizedBox(height: 10),
                const _DeclarationBullet(
                  index: '3',
                  title: '最小权限与默认零改动原文件',
                  body: '默认采用纯虚拟相册分类，不会移动或修改系统相册文件；仅在你首次主动触发物理移动/重命名时引导开启文件管理权限，且全程记录账本支持一键撤销。',
                ),
                const SizedBox(height: 10),
                const _DeclarationBullet(
                  index: '4',
                  title: '自配 API 直连说明',
                  body: 'AI 分类仅在你填写自己的 API Key 并触发整理时，将脱敏压缩后的缩略图直连发送至你指定的兼容接口（默认阿里云百炼）。你的密钥仅存于系统安全加密区，配置备份导出时严禁包含密钥。',
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 44,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: Text(
                      '我知道了',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: scheme.onPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _DeclarationBullet extends StatelessWidget {
  const _DeclarationBullet({
    required this.index,
    required this.title,
    required this.body,
  });

  final String index;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 20,
          height: 20,
          margin: const EdgeInsets.only(top: 1),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: g.accentSoft,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            index,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: g.accent,
            ),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
              ),
              const SizedBox(height: 2),
              Text(
                body,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      height: 1.44,
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 展示反馈与贡献弹窗，提供 GitHub 仓库与 Issue 链接一键复制。
Future<void> showFeedbackContributionDialog(BuildContext context) {
  const repoUrl = 'https://github.com/luoyu-0/starfolio';
  const issueUrl = 'https://github.com/luoyu-0/starfolio/issues';

  return showDialog<void>(
    context: context,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      final glass = StarfolioGlassTheme.of(ctx);
      final surfaceColor =
          glass.isDark ? const Color(0xFF1A2033) : const Color(0xFFFFFFFF);

      return Dialog(
        backgroundColor: surfaceColor,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: glass.isDark
                ? Colors.white.withValues(alpha: 0.12)
                : Colors.black.withValues(alpha: 0.05),
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: glass.accentSoft,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.forum_outlined,
                        size: 20,
                        color: glass.accent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '反馈与贡献',
                        style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  '欢迎在 GitHub 反馈 Bug、提出体验建议或提交 Pull Request。反馈问题时建议附上机型、系统版本及复现步骤；如需排查识别误差，可在开发者选项中导出脱敏诊断日志（不含 API Key 与原图）。',
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                        height: 1.48,
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 14),
                _CopyLinkBox(
                  label: '开源仓库',
                  url: repoUrl,
                  onCopy: () async {
                    await Clipboard.setData(const ClipboardData(text: repoUrl));
                    if (!ctx.mounted) return;
                    showAppSnackBar(ctx, '已复制仓库链接');
                  },
                ),
                const SizedBox(height: 8),
                _CopyLinkBox(
                  label: '问题反馈（Issue）',
                  url: issueUrl,
                  onCopy: () async {
                    await Clipboard.setData(
                      const ClipboardData(text: issueUrl),
                    );
                    if (!ctx.mounted) return;
                    showAppSnackBar(ctx, '已复制 Issue 反馈链接');
                  },
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 44,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('关闭'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _CopyLinkBox extends StatelessWidget {
  const _CopyLinkBox({
    required this.label,
    required this.url,
    required this.onCopy,
  });

  final String label;
  final String url;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: g.subtleFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: g.isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.05),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
            onPressed: onCopy,
            icon: const Icon(Icons.copy_rounded, size: 15),
            label: const Text('复制'),
          ),
        ],
      ),
    );
  }
}
