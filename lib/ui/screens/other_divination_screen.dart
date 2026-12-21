// 「其他占卜」统一收纳页：合并除主工作台三式（八字 / 紫微斗数 / 奇门遁甲）外
// 所有不重叠的 15 种经典占卜工具（塔罗、六爻、梅花、占星、是否占卜、解梦等）。

import 'package:flutter/material.dart';

import '../../core/divination.dart';
import '../../llm/config.dart';
import 'reading_screen.dart';
import 'settings_screen.dart';

/// 已并入首页「三式合参 + 实时命盘」主工作台的引擎 ID（不再在「其他占卜」重复出现）。
const Set<String> kCoreUnifiedEngineIds = {
  'tianfu',
  'bazi',
  'ziwei',
  'qimen',
};

class _MethodGroup {
  final String title;
  final String subtitle;
  final List<String> engineIds;

  const _MethodGroup(this.title, this.subtitle, this.engineIds);
}

const List<_MethodGroup> _kGroups = [
  _MethodGroup(
    '速问与灵感',
    '日常决策 · 梦境 · 经典随机引段',
    ['yesno', 'dream', 'biblio', 'generic'],
  ),
  _MethodGroup(
    '传统易数',
    '起卦断事 · 象数推演',
    ['iching', 'plum', 'geomancy'],
  ),
  _MethodGroup(
    '牌阵与符号',
    '塔罗 · 雷诺曼 · 卢恩 · 树文',
    ['tarot', 'lenormand', 'runes', 'ogham'],
  ),
  _MethodGroup(
    '星象与周期',
    '西洋占星 · 星座 · 数理 · 玛雅',
    ['astrology', 'horoscope', 'numerology', 'maya'],
  ),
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
  final _searchCtl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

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
          content: Text('${engine.nameZh} 没有可独立呈现的结果，需先配置 LLM 才能解读。现在去设置吗？'),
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

  List<DivinationEngine> _otherEngines() {
    return DivinationRegistry.all()
        .where((e) => !kCoreUnifiedEngineIds.contains(e.id))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final allOthers = _otherEngines();
    final byId = {for (final e in allOthers) e.id: e};
    final q = _query.trim().toLowerCase();

    final assigned = <String>{};
    final visibleSections = <(String, String, List<DivinationEngine>)>[];

    for (final g in _kGroups) {
      final items = <DivinationEngine>[];
      for (final id in g.engineIds) {
        final e = byId[id];
        if (e == null) continue;
        assigned.add(id);
        if (q.isEmpty ||
            e.nameZh.toLowerCase().contains(q) ||
            e.nameEn.toLowerCase().contains(q) ||
            e.tagline.toLowerCase().contains(q)) {
          items.add(e);
        }
      }
      if (items.isNotEmpty) {
        visibleSections.add((g.title, g.subtitle, items));
      }
    }

    // 兜底：若未来注册了未分组的新占卜法，自动收入「更多」
    final extras = allOthers
        .where((e) => !assigned.contains(e.id))
        .where((e) =>
            q.isEmpty ||
            e.nameZh.toLowerCase().contains(q) ||
            e.tagline.toLowerCase().contains(q))
        .toList();
    if (extras.isNotEmpty) {
      visibleSections.add(('更多占卜', '扩展方式', extras));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('其他占卜'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: Text(
                '${allOthers.length} 种',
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
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                      '八字、紫微钦天与奇门遁甲已整合为首页对话与实时命盘工作台；这里收纳其余 ${allOthers.length} 种独立占卜工具。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchCtl,
              decoration: InputDecoration(
                hintText: '搜索是否占卜、塔罗、六爻、梅花、占星、解梦…',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          _searchCtl.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 14),
            if (visibleSections.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Center(
                  child: Text(
                    '没有匹配的占卜方式',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            for (final sec in visibleSections) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
                child: Row(
                  children: [
                    Text(
                      sec.$1,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        sec.$2,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 210,
                  mainAxisExtent: 128,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemCount: sec.$3.length,
                itemBuilder: (ctx, i) => _OtherMethodCard(
                  engine: sec.$3[i],
                  onTap: () => _openEngine(sec.$3[i]),
                ),
              ),
              const SizedBox(height: 14),
            ],
          ],
        ),
      ),
    );
  }
}

class _OtherMethodCard extends StatelessWidget {
  const _OtherMethodCard({required this.engine, required this.onTap});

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
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                accent.withValues(alpha: isDark ? 0.24 : 0.12),
                accent.withValues(alpha: isDark ? 0.08 : 0.03),
              ],
            ),
            border: Border.all(
              color: accent.withValues(alpha: 0.26),
              width: 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: isDark ? 0.35 : 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(engine.emoji, style: const TextStyle(fontSize: 19)),
                  ),
                  const Spacer(),
                  Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 13,
                    color: theme.colorScheme.onSurfaceVariant
                        .withValues(alpha: 0.55),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                engine.nameZh,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                engine.tagline,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11.5,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
