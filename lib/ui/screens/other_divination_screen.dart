// 「随手一占」精选高频占卜页：保留除主工作台三式（八字 / 紫微斗数 / 奇门遁甲）外
// 最常用的 5 种经典轻占卜工具（是否占卜、塔罗、周易六爻、梅花易数、解梦），与 HomeOS / 鸿蒙端统一。

import 'package:flutter/material.dart';

import '../../core/divination.dart';
import '../../llm/config.dart';
import 'reading_screen.dart';
import 'settings_screen.dart';

/// 已并入首页「三式合参 + 实时命盘」主工作台的引擎 ID（不再在「随手一占」重复出现）。
const Set<String> kCoreUnifiedEngineIds = {
  'tianfu',
  'bazi',
  'ziwei',
  'qimen',
};

/// 精选 5 种高频轻占卜（顺序即展示顺序）。
const List<String> kQuickClassicEngineIds = [
  'yesno',
  'tarot',
  'iching',
  'plum',
  'dream',
];

class OtherDivinationScreen extends StatefulWidget {
  const OtherDivinationScreen({
    super.key,
    required this.config,
    this.onConfigUpdated,
  });

  final LLMConfig config;
  final ValueChanged<LLMConfig>? onConfigUpdated;

  @override
  State<OtherDivinationScreen> createState() => _OtherDivinationScreenState();
}

class _OtherDivinationScreenState extends State<OtherDivinationScreen> {
  late LLMConfig _config = widget.config;

  Future<void> _openSettings() async {
    final updated = await Navigator.of(context).push<LLMConfig>(
      MaterialPageRoute(builder: (_) => SettingsScreen(initial: _config)),
    );
    if (updated != null) {
      setState(() => _config = updated);
      widget.onConfigUpdated?.call(updated);
    }
  }

  Future<void> _openEngine(DivinationEngine engine) async {
    if (!_config.isReady && !engine.hasStandaloneResult) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('这种占卜需要配置 AI 模型'),
          content: Text('${engine.nameZh} 没有可独立呈现的结果，需先配置模型或绑定 HomeOS 才能解读。现在去设置吗？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('去设置'),
            ),
          ],
        ),
      );
      if (go == true) await _openSettings();
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReadingScreen(engine: engine, config: _config),
      ),
    );
  }

  List<DivinationEngine> _quickEngines() {
    final byId = {for (final e in DivinationRegistry.all()) e.id: e};
    return [
      for (final id in kQuickClassicEngineIds)
        if (byId[id] != null && !kCoreUnifiedEngineIds.contains(id)) byId[id]!,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final engines = _quickEngines();

    return Scaffold(
      appBar: AppBar(
        title: const Text('随手一占'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(
              child: Text(
                '${engines.length} 种',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.auto_awesome_outlined,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '八字、紫微钦天与奇门遁甲已整合为首页观象台主工作台；这里精选 ${engines.length} 种日常高频轻占卜，随时起卦抽牌。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            for (final engine in engines)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _QuickMethodTile(
                  engine: engine,
                  onTap: () => _openEngine(engine),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _QuickMethodTile extends StatelessWidget {
  const _QuickMethodTile({required this.engine, required this.onTap});

  final DivinationEngine engine;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = engine.accentColorHex != null
        ? Color(engine.accentColorHex!)
        : theme.colorScheme.primary;
    final isDark = theme.brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                accent.withValues(alpha: isDark ? 0.22 : 0.11),
                accent.withValues(alpha: isDark ? 0.06 : 0.02),
              ],
            ),
            border: Border.all(
              color: accent.withValues(alpha: 0.24),
              width: 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.34 : 0.16),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Text(engine.emoji, style: const TextStyle(fontSize: 21)),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      engine.nameZh,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      engine.tagline,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.arrow_forward_ios_rounded,
                size: 14,
                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
