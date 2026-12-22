// 像素级复刻三枚控制台浮层：
//   1. 模型档位 & 推理深度 & 隐私模式 (Pro NEW · 标准 ∨)
//   2. 高级设置（含可钻取的「奇门设置」子面板：起局时间 / 占问地点）
//   3. 双人合盘弹窗（已有档案 / 仅填出生年 + 关系类型胶囊）

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../storage/app_settings.dart';
import '../../storage/homeos_sync.dart';
import '../../storage/profile.dart';
import '../../tianfu/models.dart';
import '../theme/tianfu_theme.dart';

/// 1. 模型档位 & 推理深度 & 隐私模式选择浮层.
Future<void> showModelReasoningPopover(BuildContext context) {
  final settings = AppSettings.instance;
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (ctx) => AnimatedBuilder(
      animation: settings,
      builder: (ctx, _) {
        final pal = TianfuPalette.of(ctx);
        final isPro = settings.tianfuMode == TianfuInferenceMode.harness;
        final depth = settings.reasoningDepth;

        return Dialog(
          backgroundColor: pal.surface,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: pal.border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '推演模式',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: pal.mutedForeground,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _segmentedTrack(
                    pal,
                    children: [
                      _segItem(
                        pal,
                        label: 'Pro',
                        badge: 'NEW',
                        selected: isPro,
                        onTap: () {
                          settings.setTianfuMode(TianfuInferenceMode.harness);
                          HomeOsSyncService.instance
                              .pushSettings({'tianfuMode': 'harness'});
                        },
                      ),
                      _segItem(
                        pal,
                        label: 'Basic',
                        selected: !isPro,
                        onTap: () {
                          settings.setTianfuMode(TianfuInferenceMode.distilled);
                          HomeOsSyncService.instance
                              .pushSettings({'tianfuMode': 'distilled'});
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isPro
                        ? '多波次隔离 Sub-Agent 交叉验证与实时步进命盘。'
                        : '单次规则剪枝极速合参，低延迟省 Token。',
                    style: TextStyle(
                      fontSize: 12,
                      color: pal.mutedForeground,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '推理深度',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: pal.mutedForeground,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _segmentedTrack(
                    pal,
                    children: [
                      _segItem(
                        pal,
                        label: '轻度',
                        selected: depth == 'low',
                        onTap: () {
                          settings.setReasoningDepth('low');
                          HomeOsSyncService.instance
                              .pushSettings({'reasoningDepth': 'low'});
                        },
                      ),
                      _segItem(
                        pal,
                        label: '标准',
                        selected: depth == 'medium',
                        onTap: () {
                          settings.setReasoningDepth('medium');
                          HomeOsSyncService.instance
                              .pushSettings({'reasoningDepth': 'medium'});
                        },
                      ),
                      _segItem(
                        pal,
                        label: '深度',
                        selected: depth == 'high',
                        onTap: () {
                          settings.setReasoningDepth('high');
                          HomeOsSyncService.instance
                              .pushSettings({'reasoningDepth': 'high'});
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Divider(height: 1, color: pal.borderSubtle),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '隐私模式',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: pal.foreground,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '开启后本次对话不会写入历史与记忆，切换即清。',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: pal.mutedForeground,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Switch(
                        value: settings.privacyMode,
                        onChanged: (v) => settings.setPrivacyMode(v),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// 2. 高级设置浮层（含奇门自定义时间/地点二级子页）.
Future<void> showAdvancedSettingsPopover({
  required BuildContext context,
  required DateTime? customQimenTime,
  required ValueChanged<DateTime?> onCustomQimenTimeChanged,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (ctx) => _AdvancedSettingsDialog(
      initialQimenTime: customQimenTime,
      onQimenTimeChanged: onCustomQimenTimeChanged,
    ),
  );
}

class _AdvancedSettingsDialog extends StatefulWidget {
  final DateTime? initialQimenTime;
  final ValueChanged<DateTime?> onQimenTimeChanged;

  const _AdvancedSettingsDialog({
    required this.initialQimenTime,
    required this.onQimenTimeChanged,
  });

  @override
  State<_AdvancedSettingsDialog> createState() =>
      _AdvancedSettingsDialogState();
}

class _AdvancedSettingsDialogState extends State<_AdvancedSettingsDialog> {
  bool _inQimenSub = false;
  late DateTime? _qimenTime = widget.initialQimenTime;
  late final TextEditingController _cityCtl =
      TextEditingController(text: AppSettings.instance.qimenCity ?? '');

  @override
  void dispose() {
    _cityCtl.dispose();
    super.dispose();
  }

  Future<void> _pickDateTime() async {
    final base = _qimenTime ?? DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(1950),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    final tod = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (!mounted) return;
    final dt = DateTime(
      date.year,
      date.month,
      date.day,
      tod?.hour ?? base.hour,
      tod?.minute ?? base.minute,
    );
    setState(() => _qimenTime = dt);
    widget.onQimenTimeChanged(dt);
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings.instance;
    return AnimatedBuilder(
      animation: settings,
      builder: (ctx, _) {
        final pal = TianfuPalette.of(ctx);
        return Dialog(
          backgroundColor: pal.surface,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: pal.border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 330),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: _inQimenSub
                  ? _buildQimenSub(pal, settings)
                  : _buildMainList(pal, settings),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMainList(TianfuPalette pal, AppSettings settings) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _inQimenSub = true),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              color: pal.hover,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: pal.borderSubtle),
            ),
            child: Row(
              children: [
                Icon(Icons.explore_outlined, size: 18, color: pal.foreground),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '奇门设置',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: pal.foreground,
                        ),
                      ),
                      if (_qimenTime != null ||
                          (settings.qimenCity ?? '').isNotEmpty)
                        Text(
                          [
                            if (_qimenTime != null)
                              DateFormat('MM-dd HH:mm').format(_qimenTime!),
                            if ((settings.qimenCity ?? '').isNotEmpty)
                              settings.qimenCity!,
                          ].join(' · '),
                          style: TextStyle(
                            fontSize: 11,
                            color: pal.brandAmber,
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: pal.mutedForeground,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Divider(height: 1, color: pal.borderSubtle),
        const SizedBox(height: 4),
        _switchTile(
          pal,
          icon: Icons.visibility_outlined,
          title: '自动跟随命盘',
          subtitle: '推演过程中自动切换页签并高亮当前步骤',
          value: settings.autoFollowChart,
          onChanged: settings.setAutoFollowChart,
        ),
        _switchTile(
          pal,
          icon: Icons.schedule_outlined,
          title: '写入人生时间轴',
          subtitle: '自动把本轮关键推演节点沉淀到「我的记忆」',
          value: settings.timelineAutoSave,
          onChanged: settings.setTimelineAutoSave,
        ),
        _switchTile(
          pal,
          icon: Icons.help_outline_rounded,
          title: '主动追问',
          subtitle: '关键现实条件未明时在文末精准反问澄清',
          value: settings.proactiveQuestions,
          onChanged: settings.setProactiveQuestions,
        ),
      ],
    );
  }

  Widget _buildQimenSub(TianfuPalette pal, AppSettings settings) {
    final isChina = settings.qimenRegion != 'overseas';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => _inQimenSub = false),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Icon(
                  Icons.chevron_left_rounded,
                  size: 20,
                  color: pal.foreground,
                ),
                const SizedBox(width: 4),
                Text(
                  '奇门设置',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: pal.foreground,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '起局时间',
          style: TextStyle(fontSize: 12, color: pal.mutedForeground),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: _pickDateTime,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: pal.hover,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: pal.border),
                  ),
                  child: Text(
                    _qimenTime != null
                        ? DateFormat('yyyy-MM-dd HH:mm').format(_qimenTime!)
                        : '选择起局时间（默认实时）',
                    style: TextStyle(
                      fontSize: 13,
                      color: _qimenTime != null
                          ? pal.foreground
                          : pal.mutedForeground,
                    ),
                  ),
                ),
              ),
            ),
            if (_qimenTime != null)
              IconButton(
                tooltip: '恢复实时',
                onPressed: () {
                  setState(() => _qimenTime = null);
                  widget.onQimenTimeChanged(null);
                },
                icon: Icon(Icons.close, size: 16, color: pal.mutedForeground),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '可选，留空则按发起提问的实时时刻起局。',
          style: TextStyle(fontSize: 11, color: pal.placeholder),
        ),
        const SizedBox(height: 14),
        Divider(height: 1, color: pal.borderSubtle),
        const SizedBox(height: 12),
        Text(
          '占问地点',
          style: TextStyle(fontSize: 12, color: pal.mutedForeground),
        ),
        const SizedBox(height: 8),
        _segmentedTrack(
          pal,
          children: [
            _segItem(
              pal,
              label: '国内',
              selected: isChina,
              onTap: () => settings.setQimenLocation(
                region: 'china',
                city: _cityCtl.text,
              ),
            ),
            _segItem(
              pal,
              label: '海外',
              selected: !isChina,
              onTap: () => settings.setQimenLocation(
                region: 'overseas',
                city: _cityCtl.text,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _cityCtl,
          style: TextStyle(fontSize: 13, color: pal.foreground),
          decoration: InputDecoration(
            hintText: isChina ? '输入城市（如 北京 / 成都）' : '输入海外城市（如 Tokyo / London）',
            hintStyle: TextStyle(fontSize: 12.5, color: pal.placeholder),
            isDense: true,
          ),
          onChanged: (v) => settings.setQimenLocation(
            region: settings.qimenRegion,
            city: v,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '可选，用于真太阳时经度修正参考。',
          style: TextStyle(fontSize: 11, color: pal.placeholder),
        ),
      ],
    );
  }

  Widget _switchTile(
    TianfuPalette pal, {
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Row(
        children: [
          Icon(icon, size: 17, color: pal.mutedForeground),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: pal.foreground,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11,
                    color: pal.mutedForeground,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Transform.scale(
            scale: 0.85,
            child: Switch(value: value, onChanged: onChanged),
          ),
        ],
      ),
    );
  }
}

/// 3. 双人合盘弹窗（像素级对齐 `tf_07_compatibility_open.png`）.
Future<PartnerSpec?> showCompatibilityDialog({
  required BuildContext context,
  required List<BirthProfile> allProfiles,
  required BirthProfile? activeProfile,
  required PartnerSpec? currentPartner,
  required Future<BirthProfile?> Function() onCreateNewProfile,
}) {
  return showDialog<PartnerSpec?>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.48),
    builder: (ctx) => _CompatibilityDialog(
      allProfiles: allProfiles,
      activeProfile: activeProfile,
      currentPartner: currentPartner,
      onCreateNewProfile: onCreateNewProfile,
    ),
  );
}

class _CompatibilityDialog extends StatefulWidget {
  final List<BirthProfile> allProfiles;
  final BirthProfile? activeProfile;
  final PartnerSpec? currentPartner;
  final Future<BirthProfile?> Function() onCreateNewProfile;

  const _CompatibilityDialog({
    required this.allProfiles,
    required this.activeProfile,
    required this.currentPartner,
    required this.onCreateNewProfile,
  });

  @override
  State<_CompatibilityDialog> createState() => _CompatibilityDialogState();
}

class _CompatibilityDialogState extends State<_CompatibilityDialog> {
  static const List<String> _relations = [
    '恋人', '配偶', '亲子', '朋友', '商业', '其他',
  ];

  bool _yearOnlyMode = false;
  late String _relation = widget.currentPartner?.relation ?? '恋人';
  BirthProfile? _selectedProfile;
  late final TextEditingController _yearCtl = TextEditingController(
    text: widget.currentPartner?.birthYearOnly?.toString() ?? '1997',
  );
  late final TextEditingController _nickCtl = TextEditingController(
    text: widget.currentPartner?.name ?? '',
  );
  String _yearGender = '女';

  @override
  void initState() {
    super.initState();
    final p = widget.currentPartner;
    if (p != null && p.birthDate == null && p.birthYearOnly != null) {
      _yearOnlyMode = true;
      _yearGender = p.gender ?? '女';
    } else if (p != null && p.birthDate != null) {
      for (final prof in widget.allProfiles) {
        if (prof.name == p.name && prof.birthDate == p.birthDate) {
          _selectedProfile = prof;
          break;
        }
      }
    }
  }

  @override
  void dispose() {
    _yearCtl.dispose();
    _nickCtl.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_yearOnlyMode) {
      final y = int.tryParse(_yearCtl.text.trim());
      if (y == null || y < 1900 || y > 2035) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请填写 1900–2035 之间的出生年份')),
        );
        return;
      }
      Navigator.of(context).pop(PartnerSpec(
        name: _nickCtl.text.trim().isNotEmpty
            ? _nickCtl.text.trim()
            : '$y年生',
        birthYearOnly: y,
        gender: _yearGender,
        relation: _relation,
      ));
      return;
    }

    final prof = _selectedProfile;
    if (prof == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先选择一个档案，或切换为「仅填出生年」')),
      );
      return;
    }
    Navigator.of(context).pop(PartnerSpec(
      name: prof.name,
      birthDate: prof.birthDate,
      birthTime: prof.birthTime,
      gender: prof.gender,
      birthPlace: prof.birthPlace,
      relation: _relation,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final pal = TianfuPalette.of(context);
    final candidates = widget.allProfiles
        .where((p) => p.id != widget.activeProfile?.id)
        .toList();

    return Dialog(
      backgroundColor: pal.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: pal.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    '双人合盘',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: pal.foreground,
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => Navigator.of(context).pop(widget.currentPartner),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: pal.hover,
                        border: Border.all(color: pal.borderSubtle),
                      ),
                      child: Icon(
                        Icons.close,
                        size: 16,
                        color: pal.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                '合盘对象',
                style: TextStyle(fontSize: 12.5, color: pal.mutedForeground),
              ),
              const SizedBox(height: 8),
              _segmentedTrack(
                pal,
                children: [
                  _segItem(
                    pal,
                    label: '已有档案',
                    selected: !_yearOnlyMode,
                    onTap: () => setState(() => _yearOnlyMode = false),
                  ),
                  _segItem(
                    pal,
                    label: '仅填出生年',
                    selected: _yearOnlyMode,
                    onTap: () => setState(() => _yearOnlyMode = true),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (!_yearOnlyMode) ...[
                if (candidates.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Center(
                      child: Text(
                        '暂无其他命主档案',
                        style: TextStyle(
                          fontSize: 13,
                          color: pal.mutedForeground,
                        ),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 160),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: candidates.length,
                      itemBuilder: (_, i) {
                        final p = candidates[i];
                        final selected = _selectedProfile?.id == p.id;
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setState(() => _selectedProfile = p),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: selected ? pal.chipSelectedBg : pal.hover,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: selected
                                    ? pal.foreground.withValues(alpha: 0.4)
                                    : pal.borderSubtle,
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        p.name,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w500,
                                          color: pal.foreground,
                                        ),
                                      ),
                                      Text(
                                        p.summary(),
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: pal.mutedForeground,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (selected)
                                  Icon(
                                    Icons.check_rounded,
                                    size: 18,
                                    color: pal.foreground,
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                Divider(height: 16, color: pal.borderSubtle),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () async {
                    final created = await widget.onCreateNewProfile();
                    if (created != null && mounted) {
                      setState(() => _selectedProfile = created);
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add, size: 16, color: pal.foreground),
                        const SizedBox(width: 5),
                        Text(
                          '新建档案',
                          style: TextStyle(
                            fontSize: 13,
                            color: pal.foreground,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ] else ...[
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _nickCtl,
                        style: TextStyle(fontSize: 13, color: pal.foreground),
                        decoration: InputDecoration(
                          labelText: '称呼（可选）',
                          labelStyle: TextStyle(
                            fontSize: 12,
                            color: pal.mutedForeground,
                          ),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: _yearCtl,
                        keyboardType: TextInputType.number,
                        style: TextStyle(fontSize: 13, color: pal.foreground),
                        decoration: InputDecoration(
                          labelText: '出生年份 *',
                          labelStyle: TextStyle(
                            fontSize: 12,
                            color: pal.mutedForeground,
                          ),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      '性别：',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: pal.mutedForeground,
                      ),
                    ),
                    for (final g in const ['女', '男']) ...[
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: () => setState(() => _yearGender = g),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _yearGender == g
                                ? pal.primaryPillBg
                                : pal.hover,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            g,
                            style: TextStyle(
                              fontSize: 12,
                              color: _yearGender == g
                                  ? pal.primaryPillFg
                                  : pal.foreground,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
              const SizedBox(height: 14),
              Text(
                '关系类型',
                style: TextStyle(fontSize: 12.5, color: pal.mutedForeground),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final rel in _relations)
                    InkWell(
                      onTap: () => setState(() => _relation = rel),
                      borderRadius: BorderRadius.circular(18),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _relation == rel
                              ? pal.primaryPillBg
                              : pal.hover,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: _relation == rel
                                ? pal.primaryPillBg
                                : pal.border,
                          ),
                        ),
                        child: Text(
                          rel,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: _relation == rel
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: _relation == rel
                                ? pal.primaryPillFg
                                : pal.foreground,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (widget.currentPartner != null) ...[
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(
                        const PartnerSpec(name: '__CLEAR__', relation: ''),
                      ),
                      child: Text(
                        '清除合盘',
                        style: TextStyle(color: pal.mutedForeground),
                      ),
                    ),
                    const Spacer(),
                  ],
                  TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: pal.hover,
                      foregroundColor: pal.foreground,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => Navigator.of(context).pop(widget.currentPartner),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: pal.primaryPillBg,
                      foregroundColor: pal.primaryPillFg,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _confirm,
                    child: const Text('确认'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _segmentedTrack(TianfuPalette pal, {required List<Widget> children}) {
  return Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: pal.screen,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: pal.borderSubtle),
    ),
    child: Row(children: children),
  );
}

Widget _segItem(
  TianfuPalette pal, {
  required String label,
  String? badge,
  required bool selected,
  required VoidCallback onTap,
}) {
  return Expanded(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
        decoration: BoxDecoration(
          color: selected ? pal.chipSelectedBg : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? pal.foreground : pal.mutedForeground,
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: pal.brandAmber.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: pal.brandAmber.withValues(alpha: 0.6),
                    width: 0.7,
                  ),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                    color: pal.brandAmber,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
