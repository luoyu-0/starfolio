import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';
import '../../shared/widgets/app_toast.dart';
import '../../shared/widgets/liquid_glass.dart';

/// 打开「阿里云百炼 API Key 获取指引与常见报错速查」液态玻璃底部弹窗。
Future<void> showApiKeyGuideSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (_) => const ApiKeyGuideSheet(),
  );
}

class ApiKeyGuideSheet extends StatelessWidget {
  const ApiKeyGuideSheet({super.key});

  static const String bailianConsoleUrl = 'https://bailian.console.aliyun.com';

  static const List<({String code, String title, String solution, Color badgeColor})>
      _troubleshootItems = [
    (
      code: '401',
      title: '密钥无效 / 鉴权失败',
      solution: '核对是否完整复制 sk- 开头密钥、前后无多余空格，并确认该 Key 在控制台未被删除或禁用。',
      badgeColor: Color(0xFFD9384A),
    ),
    (
      code: '403',
      title: '无权访问 / 未开通服务',
      solution: '确认阿里云账号已完成实名认证并开通「百炼模型服务」，且当前 Key 有权限调用所选模型。',
      badgeColor: Color(0xFFEA580C),
    ),
    (
      code: '402',
      title: '余额不足 / 账户欠费',
      solution: '新用户免费额度已用完或账户已欠费，请前往阿里云百炼控制台充值后重试。',
      badgeColor: Color(0xFFD97706),
    ),
    (
      code: '429',
      title: '请求限流（频率过高）',
      solution: '短时间并发请求超过接口限额，请稍等几秒重试，或在「设置 → 进阶识别」调低并发速度。',
      badgeColor: Color(0xFF7C3AED),
    ),
    (
      code: '404',
      title: '模型不存在或已下线',
      solution: '所选模型 ID 拼写错误或已停止服务，请在「自定义接口与模型」切换为 qwen3.5-flash 并核对 Base URL。',
      badgeColor: Color(0xFF0EA5E9),
    ),
  ];

  Future<void> _copyConsoleUrl(BuildContext context) async {
    await Clipboard.setData(const ClipboardData(text: bailianConsoleUrl));
    if (!context.mounted) return;
    showAppSnackBar(context, '已复制百炼控制台网址，可在浏览器粘贴打开');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final g = StarfolioGlassTheme.of(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight, maxWidth: 680),
          child: LiquidGlassSurface(
            borderRadius: BorderRadius.circular(28),
            blurSigma: 20,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    margin: const EdgeInsets.only(top: 10, bottom: 6),
                    decoration: BoxDecoration(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 12, 8),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: g.accentSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.key_rounded,
                          size: 19,
                          color: g.accent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '3 步获取阿里云百炼 API Key',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              '纯客户端直连，密钥仅加密保存在本机',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _StepCard(
                          stepNumber: '1',
                          title: '注册并开通阿里云百炼',
                          body:
                              '在浏览器打开阿里云百炼控制台（bailian.console.aliyun.com），登录阿里云账号并完成实名认证与百炼模型服务开通。',
                          footer: Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              onPressed: () => _copyConsoleUrl(context),
                              icon: const Icon(Icons.copy_rounded, size: 15),
                              label: const Text('复制控制台网址'),
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        const _StepCard(
                          stepNumber: '2',
                          title: '创建并复制 sk- 开头 API Key',
                          body:
                              '进入控制台右上角或左侧「API-KEY 管理」，点击「创建我的 API-KEY」，复制完整的 sk-... 密钥，回到本页粘贴并点击「测试并保存」。',
                        ),
                        const SizedBox(height: 10),
                        const _StepCard(
                          stepNumber: '3',
                          title: '免费额度与按量计费提示',
                          body:
                              '新开通用户通常可在部分通义千问模型上获赠限时免费额度；免费额度耗尽或过期后按实际 Tokens 用量计费。默认主力模型 qwen3.5-flash 整理 100 张图约 ¥0.04，建议在百炼控制台开启消费预警。',
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Icon(
                              Icons.troubleshoot_rounded,
                              size: 18,
                              color: g.accent,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '常见报错排查速查表',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        GlassSurfaceCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Column(
                            children: [
                              for (var i = 0;
                                  i < _troubleshootItems.length;
                                  i++) ...[
                                _TroubleshootRow(
                                  code: _troubleshootItems[i].code,
                                  title: _troubleshootItems[i].title,
                                  solution: _troubleshootItems[i].solution,
                                  badgeColor: _troubleshootItems[i].badgeColor,
                                ),
                                if (i < _troubleshootItems.length - 1)
                                  const Divider(height: 14),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('我知道了'),
                        ),
                      ],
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

class _StepCard extends StatelessWidget {
  const _StepCard({
    required this.stepNumber,
    required this.title,
    required this.body,
    this.footer,
  });

  final String stepNumber;
  final String title;
  final String body;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    return GlassSurfaceCard(
      padding: const EdgeInsets.all(13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: g.accent,
              shape: BoxShape.circle,
            ),
            child: Text(
              stepNumber,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                ),
                if (footer != null) ...[
                  const SizedBox(height: 8),
                  footer!,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TroubleshootRow extends StatelessWidget {
  const _TroubleshootRow({
    required this.code,
    required this.title,
    required this.solution,
    required this.badgeColor,
  });

  final String code;
  final String title;
  final String solution;
  final Color badgeColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            padding: const EdgeInsets.symmetric(vertical: 3),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              code,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: badgeColor,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  solution,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
