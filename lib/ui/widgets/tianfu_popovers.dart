// 观象台精简控制台浮层：
//   1. 高级设置（单层扁平弹窗：自动跟随命盘 / 写入我的记忆 / 主动反问澄清 / 自定义起局时间与城市）
//   2. 双人合盘弹窗（已有档案 / 仅填出生年 + 关系类型胶囊）

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../storage/app_settings.dart';
import '../../storage/profile.dart';
import '../../tianfu/models.dart';
import '../theme/tianfu_theme.dart';

/// 1. 高级设置浮层（扁平单层：无需二级钻取，城市留空自动沿用当前档案出生地）.
Future<void> showAdvancedSettingsPopover({
  required BuildContext context,
  required DateTime? customQimenTime,
  required ValueChanged<DateTime?> onCustomQimenTimeChanged,
  String? profileBirthPlace,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (ctx) => _AdvancedSettingsDialog(
      initialQimenTime: customQimenTime,
      onQimenTimeChanged: onCustomQimenTimeChanged,
      profileBirthPlace: profileBirthPlace,
    ),
  );
}

class _AdvancedSettingsDialog extends StatefulWidget {
  final DateTime? initialQimenTime;
  final ValueChanged<DateTime?> onQimenTimeChanged;
  final String? profileBirthPlace;

  const _AdvancedSettingsDialog({
    required this.initialQimenTime,
    required this.onQimenTimeChanged,
    this.profileBirthPlace,
  });

  @override
  State<_AdvancedSettingsDialog> createState() =>
      _AdvancedSettingsDialogState();
}

class _AdvancedSettingsDialogState extends State<_AdvancedSettingsDialog> {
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
    final defaultPlace = (widget.profileBirthPlace ?? '').trim();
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
            constraints: const BoxConstraints(maxWidth: 340),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(
                        '推演设置',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: pal.foreground,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          Icons.close,
                          size: 17,
                          color: pal.mutedForeground,
                        ),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  _switchTile(
                    pal,
                    icon: Icons.visibility_outlined,
                    title: '自动跟随命盘',
                    subtitle: '推演过程中自动同步命盘步进与高亮',
                    value: settings.autoFollowChart,
                    onChanged: settings.setAutoFollowChart,
                  ),
                  _switchTile(
                    pal,
                    icon: Icons.bookmark_border_rounded,
                    title: '写入我的记忆',
                    subtitle: '自动沉淀本轮关键推演节点到时间轴',
                    value: settings.timelineAutoSave,
                    onChanged: settings.setTimelineAutoSave,
                  ),
                  _switchTile(
                    pal,
                    icon: Icons.help_outline_rounded,
                    title: '主动反问澄清',
                    subtitle: '关键现实条件未明时在文末精准反问',
                    value: settings.proactiveQuestions,
                    onChanged: settings.setProactiveQuestions,
                  ),
                  const SizedBox(height: 8),
                  Divider(height: 1, color: pal.borderSubtle),
                  const SizedBox(height: 10),
                  Text(
                    '自定义起局时间',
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
                              horizontal: 11,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: pal.hover,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: pal.border),
                            ),
                            child: Text(
                              _qimenTime != null
                                  ? DateFormat('yyyy-MM-dd HH:mm')
                                      .format(_qimenTime!)
                                  : '默认按提问实时时刻起局',
                              style: TextStyle(
                                fontSize: 12.5,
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
                          icon: Icon(
                            Icons.close,
                            size: 16,
                            color: pal.mutedForeground,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '占问城市',
                    style: TextStyle(fontSize: 12, color: pal.mutedForeground),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _cityCtl,
                    style: TextStyle(fontSize: 13, color: pal.foreground),
                    decoration: InputDecoration(
                      hintText: defaultPlace.isNotEmpty
                          ? '留空默认使用档案出生地：$defaultPlace'
                          : '可选，留空默认使用当前档案出生地',
                      hintStyle: TextStyle(
                        fontSize: 12,
                        color: pal.placeholder,
                      ),
                      isDense: true,
                    ),
                    onChanged: (v) => settings.setQimenLocation(
                      region: 'china',
                      city: v,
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

  Widget _switchTile(
    TianfuPalette pal, {
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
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
                        '暂无其他生辰档案',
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
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? pal.foreground : pal.mutedForeground,
          ),
        ),
      ),
    ),
  );
}
