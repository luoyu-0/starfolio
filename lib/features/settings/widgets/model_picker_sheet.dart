import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/theme/app_theme.dart';

/// 模型选择展示条（用于主模型/复判模型设置项）。
class ModelSelectTile extends StatelessWidget {
  const ModelSelectTile({
    super.key,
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

/// 视觉模型选择底部弹窗（支持推荐预设、远端接口实时拉取与自定义名称）。
class ModelPickerSheet extends ConsumerStatefulWidget {
  const ModelPickerSheet({
    super.key,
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
  ConsumerState<ModelPickerSheet> createState() => _ModelPickerSheetState();
}

class _ModelPickerSheetState extends ConsumerState<ModelPickerSheet> {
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

/// 自定义模型名称输入弹窗。
class CustomModelDialog extends StatefulWidget {
  const CustomModelDialog({
    super.key,
    required this.title,
    required this.initialValue,
  });

  final String title;
  final String initialValue;

  @override
  State<CustomModelDialog> createState() => _CustomModelDialogState();
}

class _CustomModelDialogState extends State<CustomModelDialog> {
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
