// 像素级复刻侧边栏两大一级页面：
//   1. TianfuMemoryView（我的记忆：纵向人生时间轴 + 快速补充前事 + 对话沉淀记忆）
//   2. TianfuFocusView（我的关注 / 每日分析：3 特性介绍卡 / 7 天日历条 + 一键生成当日干支简报）

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lunar/lunar.dart';

import '../../llm/config.dart';
import '../../storage/focus_store.dart';
import '../../storage/memory_store.dart';
import '../../storage/profile.dart';
import '../theme/tianfu_theme.dart';

// ============================ 我的记忆 (Memory) ============================

class TianfuMemoryView extends StatefulWidget {
  final BirthProfile? profile;
  final VoidCallback onGoChat;

  const TianfuMemoryView({
    super.key,
    required this.profile,
    required this.onGoChat,
  });

  @override
  State<TianfuMemoryView> createState() => _TianfuMemoryViewState();
}

class _TianfuMemoryViewState extends State<TianfuMemoryView> {
  final _quickCtl = TextEditingController();
  List<MemoryEvent> _events = [];
  bool _loading = true;

  String get _pid => widget.profile?.id ?? '__default__';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant TianfuMemoryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile?.id != widget.profile?.id) _load();
  }

  @override
  void dispose() {
    _quickCtl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await MemoryStore.loadForProfile(_pid);
    if (!mounted) return;
    setState(() {
      _events = list;
      _loading = false;
    });
  }

  Future<void> _quickSubmit() async {
    final text = _quickCtl.text.trim();
    if (text.isEmpty) return;
    final yrMatch = RegExp(r'(19|20)\d{2}').firstMatch(text);
    final now = DateTime.now();
    final yr = yrMatch != null ? int.parse(yrMatch.group(0)!) : now.year;
    final ev = MemoryEvent(
      profileId: _pid,
      dateLabel: yrMatch != null
          ? '${yrMatch.group(0)}年'
          : DateFormat('yyyy-MM-dd').format(now),
      year: yr,
      title: text,
      source: 'manual',
    );
    await MemoryStore.save(ev);
    _quickCtl.clear();
    await _load();
  }

  Future<void> _showAddDialog() async {
    final titleCtl = TextEditingController();
    final dateCtl = TextEditingController(
      text: DateFormat('yyyy-MM-dd').format(DateTime.now()),
    );
    final detailCtl = TextEditingController();
    final pal = TianfuPalette.of(context);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: pal.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: pal.border),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '添加人生事件',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: pal.foreground,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: dateCtl,
                  style: TextStyle(fontSize: 13.5, color: pal.foreground),
                  decoration: const InputDecoration(
                    labelText: '日期或年份',
                    hintText: '例：2024-06 或 2024年',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: titleCtl,
                  style: TextStyle(fontSize: 13.5, color: pal.foreground),
                  decoration: const InputDecoration(
                    labelText: '事件标题 *',
                    hintText: '例：换工作 / 搬家 / 结婚',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: detailCtl,
                  maxLines: 3,
                  style: TextStyle(fontSize: 13, color: pal.foreground),
                  decoration: const InputDecoration(
                    labelText: '补充细节（可选）',
                    hintText: '帮助后续推演更贴合你的现实经历',
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('取消'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('保存'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok == true && titleCtl.text.trim().isNotEmpty) {
      final dStr = dateCtl.text.trim();
      final ym = RegExp(r'(19|20)\d{2}').firstMatch(dStr);
      await MemoryStore.save(MemoryEvent(
        profileId: _pid,
        dateLabel: dStr.isEmpty ? DateFormat('yyyy-MM-dd').format(DateTime.now()) : dStr,
        year: ym != null ? int.parse(ym.group(0)!) : DateTime.now().year,
        title: titleCtl.text.trim(),
        detail: detailCtl.text.trim(),
        source: 'manual',
      ));
      await _load();
    }
    titleCtl.dispose();
    dateCtl.dispose();
    detailCtl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = TianfuPalette.of(context);
    final todayStr = DateFormat('yyyy年M月d日').format(DateTime.now());
    final birthLabel = widget.profile?.birthDate ?? '未设置生日';

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 4),
          child: Row(
            children: [
              const Spacer(),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: pal.foreground,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                onPressed: _showAddDialog,
                icon: const Icon(Icons.add, size: 17),
                label: const Text('添加事件'),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: pal.mutedForeground,
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: Column(
                          children: [
                            // 顶节点: 今天
                            _timelineRow(
                              pal,
                              leftTop: '今天',
                              leftBottom: todayStr,
                              isActive: true,
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: pal.surface,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: pal.borderSubtle),
                                ),
                                child: _events.isEmpty
                                    ? Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '对话记忆',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: pal.mutedForeground,
                                            ),
                                          ),
                                          const SizedBox(height: 18),
                                          Center(
                                            child: Text(
                                              '你在对话中分享的人生经历与关键节点，\n会自动汇总沉淀在这里，跨会话持续生效。',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                color: pal.mutedForeground,
                                                height: 1.6,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 16),
                                          Center(
                                            child: OutlinedButton.icon(
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor: pal.foreground,
                                                side: BorderSide(
                                                  color: pal.border,
                                                ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(20),
                                                ),
                                              ),
                                              onPressed: widget.onGoChat,
                                              icon: const Text('开始对话'),
                                              label: const Icon(
                                                Icons.arrow_forward_rounded,
                                                size: 15,
                                              ),
                                            ),
                                          ),
                                        ],
                                      )
                                    : Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '已沉淀 ${_events.length} 条记忆节点',
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              color: pal.mutedForeground,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            '每次推演都会自动参考下方已验证的人生事实与前序关键节点。',
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              color: pal.foreground
                                                  .withValues(alpha: 0.85),
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                            for (final ev in _events)
                              _timelineRow(
                                pal,
                                leftTop: ev.dateLabel,
                                leftBottom: switch (ev.source) {
                                  'prediction' => '推演节点',
                                  'conversation' => '对话沉淀',
                                  _ => '手动记录',
                                },
                                isActive: false,
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: pal.surface,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: pal.borderSubtle),
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              ev.title,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w500,
                                                color: pal.foreground,
                                              ),
                                            ),
                                            if (ev.detail.isNotEmpty) ...[
                                              const SizedBox(height: 4),
                                              Text(
                                                ev.detail,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: pal.mutedForeground,
                                                  height: 1.5,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: '删除',
                                        visualDensity: VisualDensity.compact,
                                        icon: Icon(
                                          Icons.delete_outline_rounded,
                                          size: 16,
                                          color: pal.placeholder,
                                        ),
                                        onPressed: () async {
                                          await MemoryStore.delete(ev.id);
                                          await _load();
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            // 底节点: 出生起点
                            _timelineRow(
                              pal,
                              leftTop: birthLabel,
                              leftBottom: '起点',
                              isActive: false,
                              isLast: true,
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: pal.surface,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: pal.borderSubtle),
                                ),
                                child: Text(
                                  '故事起点',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: pal.foreground,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
        ),
        // 底部圆角胶囊输入条
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 22),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Container(
                padding: const EdgeInsets.fromLTRB(18, 4, 6, 4),
                decoration: BoxDecoration(
                  color: pal.surface,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: pal.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _quickCtl,
                        style: TextStyle(fontSize: 13.5, color: pal.foreground),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          hintText: '补充你的人生经历或关键节点，例如：去年换了工作',
                          hintStyle: TextStyle(
                            fontSize: 13,
                            color: pal.placeholder,
                          ),
                          isDense: true,
                        ),
                        onSubmitted: (_) => _quickSubmit(),
                      ),
                    ),
                    InkWell(
                      onTap: _quickSubmit,
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: pal.chipSelectedBg,
                        ),
                        child: Icon(
                          Icons.arrow_upward_rounded,
                          size: 18,
                          color: pal.foreground,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _timelineRow(
    TianfuPalette pal, {
    required String leftTop,
    required String leftBottom,
    required bool isActive,
    bool isLast = false,
    required Widget child,
  }) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 96,
            child: Padding(
              padding: const EdgeInsets.only(top: 10, right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    leftTop,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
                      color: isActive ? pal.foreground : pal.mutedForeground,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    leftBottom,
                    style: TextStyle(fontSize: 11, color: pal.placeholder),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: 18,
            child: Column(
              children: [
                const SizedBox(height: 14),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isActive ? pal.foreground : pal.placeholder,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(width: 1, color: pal.borderSubtle),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================ 我的关注 / 每日分析 (Focus) ============================

class TianfuFocusView extends StatefulWidget {
  final BirthProfile? profile;
  final LLMConfig config;
  final ValueChanged<String> onAskFollowUp;

  const TianfuFocusView({
    super.key,
    required this.profile,
    required this.config,
    required this.onAskFollowUp,
  });

  @override
  State<TianfuFocusView> createState() => _TianfuFocusViewState();
}

class _TianfuFocusViewState extends State<TianfuFocusView> {
  static const List<(String title, String cat, String desc)> _presets = [
    ('事业成长', '事业', '关注晋升、转岗、项目推进与关键沟通窗口'),
    ('投资理财', '投资', '追踪风险节点、财务波动与合作边界'),
    ('感情生活', '感情', '观察相处节奏、情绪周期与沟通时机'),
    ('健康作息', '健康', '留意五行偏枯带来的作息与精力起伏'),
    ('学业考试', '学业', '聚焦专注力窗口、文书表达与复盘节奏'),
  ];

  List<FocusTracker> _trackers = [];
  bool _loading = true;
  String? _generatingId;
  DateTime _selectedDay = DateTime.now();

  String get _pid => widget.profile?.id ?? '__default__';
  String get _selectedKey => DateFormat('yyyy-MM-dd').format(_selectedDay);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant TianfuFocusView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile?.id != widget.profile?.id) _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await FocusStore.loadForProfile(_pid);
    if (!mounted) return;
    setState(() {
      _trackers = list;
      _loading = false;
    });
  }

  Future<void> _createTracker({
    String initialTitle = '',
    String initialCat = '事业',
    String initialDesc = '',
  }) async {
    final titleCtl = TextEditingController(text: initialTitle);
    final descCtl = TextEditingController(text: initialDesc);
    var cat = initialCat;
    var days = 30;
    final pal = TianfuPalette.of(context);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => Dialog(
          backgroundColor: pal.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: pal.border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '添加追踪事件',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: pal.foreground,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: titleCtl,
                    style: TextStyle(fontSize: 13.5, color: pal.foreground),
                    decoration: const InputDecoration(
                      labelText: '关注标题 *',
                      hintText: '例：跳槽与新项目 / 备考冲刺',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtl,
                    maxLines: 2,
                    style: TextStyle(fontSize: 13, color: pal.foreground),
                    decoration: const InputDecoration(
                      labelText: '背景说明（可选）',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final c in const ['事业', '投资', '感情', '健康', '学业', '其他'])
                        ChoiceChip(
                          label: Text(c, style: const TextStyle(fontSize: 12)),
                          selected: cat == c,
                          onSelected: (_) => setD(() => cat = c),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                        '追踪时长：',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: pal.mutedForeground,
                        ),
                      ),
                      for (final d in const [7, 14, 30, 90]) ...[
                        const SizedBox(width: 6),
                        ChoiceChip(
                          label: Text('$d天', style: const TextStyle(fontSize: 11.5)),
                          selected: days == d,
                          onSelected: (_) => setD(() => days = d),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('取消'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('添加'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (ok == true && titleCtl.text.trim().isNotEmpty) {
      await FocusStore.save(FocusTracker(
        profileId: _pid,
        title: titleCtl.text.trim(),
        category: cat,
        description: descCtl.text.trim(),
        durationDays: days,
      ));
      await _load();
    }
    titleCtl.dispose();
    descCtl.dispose();
  }

  Future<void> _generateBrief(FocusTracker tracker) async {
    if (!widget.config.isReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先在设置中配置 AI 模型后再生成每日分析')),
      );
      return;
    }
    setState(() => _generatingId = tracker.id);
    try {
      final ec = Solar.fromDate(_selectedDay).getLunar().getEightChar();
      final dayGz = '${ec.getYear()} ${ec.getMonth()} ${ec.getDay()}';
      final profileDesc = widget.profile != null
          ? '生辰档案 ${widget.profile!.name} · ${widget.profile!.summary()}'
          : '未录入完整生辰';
      final resp = await LLMProtocol.completeChat(
        widget.config,
        [
          {
            'role': 'system',
            'content':
                '你是观象台每日分析助手。结合生辰档案与当日干支，全程自然使用第二人称「你」（严禁使用「命主」二字），给出冷静、克制、务实的 2~3 条今日行动提示（禁用 emoji，绝不宿命铁口）。每行一条，最后一行写“留意：……”。',
          },
          {
            'role': 'user',
            'content':
                '$profileDesc\n关注事项：${tracker.title}（${tracker.category}）${tracker.description}\n目标日期：$_selectedKey（干支：$dayGz）\n请给出简短今日简报（不超过 160 字）。',
          },
        ],
        maxTokensOverride: 600,
        temperatureOverride: 0.35,
      );
      final lines = resp.content
          .split('\n')
          .map((l) => l.trim().replaceFirst(RegExp(r'^[-•*\d+\.、\s]+'), ''))
          .where((l) => l.isNotEmpty)
          .toList();
      final caution = lines.firstWhere(
        (l) => l.startsWith('留意'),
        orElse: () => '',
      );
      final bullets =
          lines.where((l) => !l.startsWith('留意')).take(3).toList();
      final brief = DailyFocusBrief(
        dateKey: _selectedKey,
        ganZhiDay: ec.getDay(),
        summary: resp.content.trim(),
        bullets: bullets,
        caution: caution,
      );
      final updated = Map<String, DailyFocusBrief>.from(tracker.dailyBriefs);
      updated[_selectedKey] = brief;
      await FocusStore.save(tracker.copyWith(dailyBriefs: updated));
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('生成失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _generatingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = TianfuPalette.of(context);
    if (_loading) {
      return Center(
        child: CircularProgressIndicator(
          strokeWidth: 1.8,
          color: pal.mutedForeground,
        ),
      );
    }

    if (_trackers.isEmpty) {
      return _buildOnboarding(pal);
    }
    return _buildTrackerDashboard(pal);
  }

  Widget _buildOnboarding(TianfuPalette pal) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: Column(
              children: [
                Text(
                  '每天为你追踪关注事件的当日趋势',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.w500,
                    color: pal.foreground,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '添加一件想持续观察的事，divine 会结合你的命盘与当日干支，生成简短、可执行的每日行动参考。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: pal.mutedForeground,
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: 30),
                LayoutBuilder(
                  builder: (_, c) {
                    final wide = c.maxWidth >= 680;
                    final cards = [
                      _introCard(
                        pal,
                        title: '添加关注',
                        desc: '设定关注主题与追踪周期（7/14/30/90 天）。',
                        badge: '事业 · 健康 · 学业',
                      ),
                      _introCard(
                        pal,
                        title: '每日简报',
                        desc: '按日历结合当日干支生成简洁提示与风险提醒。',
                        badge: '周一 ~ 周日日历视图',
                      ),
                      _introCard(
                        pal,
                        title: '阅读与追问',
                        desc: '点开任意日期阅读简报，并一键转入对话深入追问。',
                        badge: '一键转入多波次推演',
                      ),
                    ];
                    if (wide) {
                      return Row(
                        children: [
                          for (var i = 0; i < cards.length; i++) ...[
                            if (i > 0) const SizedBox(width: 14),
                            Expanded(child: cards[i]),
                          ],
                        ],
                      );
                    }
                    return Column(
                      children: [
                        for (var i = 0; i < cards.length; i++) ...[
                          if (i > 0) const SizedBox(height: 12),
                          cards[i],
                        ],
                      ],
                    );
                  },
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: 240,
                  height: 44,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: pal.primaryPillBg,
                      foregroundColor: pal.primaryPillFg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => _createTracker(),
                    child: const Text('立即开始'),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  '从推荐模板快速创建',
                  style: TextStyle(fontSize: 12, color: pal.mutedForeground),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final p in _presets)
                      InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => _createTracker(
                          initialTitle: p.$1,
                          initialCat: p.$2,
                          initialDesc: p.$3,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: pal.surface,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: pal.borderSubtle),
                          ),
                          child: Text(
                            '+ ${p.$1}',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: pal.foreground,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _introCard(
    TianfuPalette pal, {
    required String title,
    required String desc,
    required String badge,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: pal.hover,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              badge,
              style: TextStyle(fontSize: 11, color: pal.brandAmber),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: pal.foreground,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            desc,
            style: TextStyle(
              fontSize: 12.5,
              color: pal.mutedForeground,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrackerDashboard(TianfuPalette pal) {
    final now = DateTime.now();
    final monday = now.subtract(Duration(days: now.weekday - 1));
    final weekDays = [for (var i = 0; i < 7; i++) monday.add(Duration(days: i))];
    const wLabels = ['一', '二', '三', '四', '五', '六', '日'];
    final ecDay = Solar.fromDate(_selectedDay).getLunar().getEightChar().getDay();

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 30),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      '我的关注 · 每日分析',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: pal.foreground,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: pal.hover,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${DateFormat('M月d日').format(_selectedDay)} · $ecDay日',
                        style: TextStyle(fontSize: 11.5, color: pal.brandAmber),
                      ),
                    ),
                    const Spacer(),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: pal.foreground,
                        side: BorderSide(color: pal.border),
                      ),
                      onPressed: () => _createTracker(),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('新增关注'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // 7 天日历条
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: pal.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: pal.borderSubtle),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      for (var i = 0; i < 7; i++)
                        Builder(builder: (_) {
                          final d = weekDays[i];
                          final key = DateFormat('yyyy-MM-dd').format(d);
                          final isSel = key == _selectedKey;
                          final hasAny = _trackers.any(
                            (t) => t.dailyBriefs.containsKey(key),
                          );
                          return InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => setState(() => _selectedDay = d),
                            child: Container(
                              width: 44,
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: isSel
                                    ? pal.primaryPillBg
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    '周${wLabels[i]}',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: isSel
                                          ? pal.primaryPillFg
                                          : pal.mutedForeground,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${d.day}',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: isSel
                                          ? pal.primaryPillFg
                                          : pal.foreground,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Container(
                                    width: 4,
                                    height: 4,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: hasAny
                                          ? pal.brandAmber
                                          : Colors.transparent,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                for (final t in _trackers) _buildTrackerCard(pal, t),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTrackerCard(TianfuPalette pal, FocusTracker t) {
    final brief = t.dailyBriefs[_selectedKey];
    final isGen = _generatingId == t.id;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 3,
                height: 14,
                decoration: BoxDecoration(
                  color: pal.brandAmber,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t.title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: pal.foreground,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: pal.hover,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${t.category} · ${t.durationDays}天',
                  style: TextStyle(fontSize: 11, color: pal.mutedForeground),
                ),
              ),
              IconButton(
                tooltip: '删除',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 16,
                  color: pal.placeholder,
                ),
                onPressed: () async {
                  await FocusStore.delete(t.id);
                  await _load();
                },
              ),
            ],
          ),
          if (t.description.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              t.description,
              style: TextStyle(fontSize: 12.5, color: pal.mutedForeground),
            ),
          ],
          const SizedBox(height: 12),
          if (brief != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: pal.hover,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final b in brief.bullets)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '• $b',
                        style: TextStyle(
                          fontSize: 13,
                          color: pal.foreground,
                          height: 1.5,
                        ),
                      ),
                    ),
                  if (brief.caution.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        brief.caution,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: pal.brandAmber,
                          height: 1.45,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                TextButton(
                  onPressed: isGen ? null : () => _generateBrief(t),
                  child: const Text('重新生成'),
                ),
                const Spacer(),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    backgroundColor: pal.chipSelectedBg,
                    foregroundColor: pal.foreground,
                  ),
                  onPressed: () => widget.onAskFollowUp(
                    '结合我的命盘与 $_selectedKey 的日干支，详细分析我关注的「${t.title}」今天该怎么推进、需要注意什么？',
                  ),
                  icon: const Icon(Icons.arrow_upward_rounded, size: 15),
                  label: const Text('继续追问'),
                ),
              ],
            ),
          ] else
            Row(
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: pal.primaryPillBg,
                    foregroundColor: pal.primaryPillFg,
                  ),
                  onPressed: isGen ? null : () => _generateBrief(t),
                  icon: isGen
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: pal.primaryPillFg,
                          ),
                        )
                      : const Icon(Icons.auto_awesome_outlined, size: 15),
                  label: Text(isGen ? '分析中…' : '生成当日分析'),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => widget.onAskFollowUp(
                    '帮我结合命盘和近期时局，分析我关注的「${t.title}」接下来一周的节奏。',
                  ),
                  child: const Text('直接对话推演'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
