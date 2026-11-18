import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/divination.dart';
import '../../i18n/strings.dart';
import '../../llm/config.dart';
import '../../storage/history.dart';
import '_export_file_io.dart'
    if (dart.library.html) '_export_file_web.dart';
import 'reading_screen.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<ReadingRecord>> _future = HistoryStore.instance.loadAll();
  final _dateFmt = DateFormat('yyyy-MM-dd HH:mm');
  DateTime? _dateFilter;
  final _searchCtl = TextEditingController();
  String _searchQuery = '';
  String? _engineFilter; // null = 全部
  final Set<String> _tagFilter = {}; // 空 = 不按标签过滤; 非空 = 命中任一即匹配
  /// 多选模式. true 时列表项左侧出 checkbox, AppBar 换成选择菜单.
  bool _selectionMode = false;
  /// 已选中的 record.id 集合.
  final Set<String> _selectedIds = {};

  Future<void> _refresh() async {
    if (!mounted) return;
    setState(() => _future = HistoryStore.instance.loadAll());
    try {
      await _future;
    } catch (_) {
      // FutureBuilder shows the retry action.
    }
  }

  Future<void> _openDetail(ReadingRecord rec) async {
    final engine = DivinationRegistry.get(rec.engineId);
    if (engine == null) return;
    final cfg = await LLMConfigStore.load();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReadingScreen(engine: engine, config: cfg, replay: rec),
      ),
    );
    _refresh();
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空全部历史?'),
        content: const Text('此操作不可恢复.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await HistoryStore.instance.clear();
      _refresh();
    }
  }

  /// 匹配关键词: 问题, 引擎名, 占卜方式, 助手回复全文, 标签.
  bool _matches(ReadingRecord r, String q) {
    if (q.isEmpty) return true;
    final lower = q.toLowerCase();
    if (r.question.toLowerCase().contains(lower) ||
        r.journalNote.toLowerCase().contains(lower)) {
      return true;
    }
    if (r.engineName.toLowerCase().contains(lower)) return true;
    if (r.result.variantName.toLowerCase().contains(lower)) return true;
    for (final t in r.tags) {
      if (t.toLowerCase().contains(lower)) return true;
    }
    for (final m in r.messages) {
      if (m.role == 'assistant' && m.content.toLowerCase().contains(lower)) return true;
    }
    return false;
  }

  List<ReadingRecord> _filter(List<ReadingRecord> all) {
    return all.where((r) {
      if (_dateFilter != null && !DateUtils.isSameDay(r.ts.toLocal(), _dateFilter)) {
        return false;
      }
      if (_engineFilter != null && r.engineId != _engineFilter) return false;
      if (_tagFilter.isNotEmpty && !r.tags.any(_tagFilter.contains)) return false;
      return _matches(r, _searchQuery);
    }).toList();
  }

  Future<void> _pickDate(List<ReadingRecord> records) async {
    final latest = records.first.ts.toLocal();
    final earliest = records.last.ts.toLocal();
    final selected = _dateFilter;
    final initial = selected != null &&
        !selected.isBefore(DateUtils.dateOnly(earliest)) &&
        !selected.isAfter(latest) ? selected : latest;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: earliest,
      lastDate: latest,
    );
    if (date != null && mounted) setState(() => _dateFilter = date);
  }

  /// 单条 record → 纯文本 (无 Markdown 语法). 用缩进 + 分隔线分块, 通用文本编辑器/邮件都好读.
  String _recordToTxt(ReadingRecord r) {
    final fmt = DateFormat('yyyy-MM-dd HH:mm');
    final buf = StringBuffer();
    buf.writeln('占卜记录 — divine');
    buf.writeln('=' * 50);
    buf.writeln();
    buf.writeln('时间: ${fmt.format(r.ts)}');
    buf.writeln('引擎: ${r.engineName} / ${r.result.variantName}');
    if (r.question.isNotEmpty) {
      buf.writeln('问题: ${r.question}');
    }
    if (r.journalNote.isNotEmpty) {
      buf.writeln(S.t('daily.journal'));
      buf.writeln(r.journalNote);
    }
    if (r.tags.isNotEmpty) {
      buf.writeln('标签: ${r.tags.join(", ")}');
    }
    buf.writeln();

    if (r.result.items.isNotEmpty) {
      buf.writeln('-' * 50);
      buf.writeln('抽到的结果');
      buf.writeln('-' * 50);
      for (var i = 0; i < r.result.items.length; i++) {
        final it = r.result.items[i];
        final ori = it.orientation.isNotEmpty ? ' (${it.orientation})' : '';
        buf.writeln('  ${i + 1}. ${it.position}: ${it.name}$ori');
        if (it.positionHint.isNotEmpty) {
          buf.writeln('     位置含义: ${it.positionHint}');
        }
        if (it.keywords.isNotEmpty) {
          buf.writeln('     关键词: ${it.keywords.join(" / ")}');
        }
      }
      buf.writeln();
    }

    final assistantMsgs = r.messages.where((m) => m.role == 'assistant').toList();
    if (assistantMsgs.isNotEmpty) {
      buf.writeln('-' * 50);
      buf.writeln('AI 解读');
      buf.writeln('-' * 50);
      for (var i = 0; i < assistantMsgs.length; i++) {
        final m = assistantMsgs[i];
        if (assistantMsgs.length > 1) {
          buf.writeln('[第 ${i + 1} 段]');
        }
        if (m.reasoning.isNotEmpty) {
          buf.writeln('[思考过程]');
          for (final line in m.reasoning.split('\n')) {
            buf.writeln('  $line');
          }
          buf.writeln();
        }
        buf.writeln(m.content);
        buf.writeln();
      }
    }

    final followUps = r.messages.where((m) => m.role == 'user').skip(1).toList();
    if (followUps.isNotEmpty) {
      buf.writeln('-' * 50);
      buf.writeln('追问');
      buf.writeln('-' * 50);
      for (var i = 0; i < followUps.length; i++) {
        buf.writeln('  ${i + 1}. ${followUps[i].content}');
      }
      buf.writeln();
    }
    return buf.toString();
  }

  /// record → 安全的文件名 (不含路径分隔符 / 控制字符 / 引号等).
  String _recordToFilename(ReadingRecord r) {
    final ts = DateFormat('yyyyMMdd_HHmm').format(r.ts);
    final topic = r.question.isEmpty
        ? r.result.variantName
        : r.question;
    final sanitized = topic
        .replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), '_')
        .replaceAll(RegExp(r'\s+'), '_');
    final clipped = sanitized.length > 30 ? sanitized.substring(0, 30) : sanitized;
    return '${ts}_${r.engineName}_$clipped.txt';
  }

  /// 导出所选 records.
  /// - 0 条: 提示用户选
  /// - 1 条: 单个 .txt 文件分享
  /// - ≥2 条: 打包成 zip 分享
  ///
  /// 用 XFile.fromData 走内存, 不写硬盘 — 这样 web 编译也不需要 dart:io.
  /// share_plus 在 native 平台会自己处理临时文件落地.
  Future<void> _exportSelected(List<ReadingRecord> records) async {
    if (records.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先选中要导出的记录')),
      );
      return;
    }
    try {
      late XFile fileToShare;
      late String subject;

      if (records.length == 1) {
        final r = records.first;
        final bytes = Uint8List.fromList(utf8.encode(_recordToTxt(r)));
        fileToShare = await bytesToShareableFile(
          bytes,
          name: _recordToFilename(r),
          mimeType: 'text/plain',
        );
        subject = 'divine 占卜记录: ${r.engineName}';
      } else {
        final archive = Archive();
        final usedNames = <String>{};
        for (final r in records) {
          var name = _recordToFilename(r);
          if (usedNames.contains(name)) {
            var n = 2;
            final base = name.replaceAll(RegExp(r'\.txt$'), '');
            while (usedNames.contains('${base}_$n.txt')) {
              n++;
            }
            name = '${base}_$n.txt';
          }
          usedNames.add(name);
          final fileBytes = utf8.encode(_recordToTxt(r));
          archive.addFile(ArchiveFile(name, fileBytes.length, fileBytes));
        }
        final encoded = ZipEncoder().encode(archive);
        final zipBytes = Uint8List.fromList(encoded);
        final zipName =
            'divine_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}'
            '_${records.length}条.zip';
        fileToShare = await bytesToShareableFile(
          zipBytes,
          name: zipName,
          mimeType: 'application/zip',
        );
        subject = 'divine 占卜记录 (${records.length} 条)';
      }

      await Share.shareXFiles([fileToShare], subject: subject, text: subject);
      if (mounted) {
        setState(() {
          _selectionMode = false;
          _selectedIds.clear();
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导出失败: $e')),
        );
      }
    }
  }

  void _enterSelectionMode([String? initialId]) {
    setState(() {
      _selectionMode = true;
      if (initialId != null) _selectedIds.add(initialId);
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
  }

  void _toggleSelected(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: _selectionMode
          ? AppBar(
              leading: IconButton(
                tooltip: '取消',
                onPressed: _exitSelectionMode,
                icon: const Icon(Icons.close),
              ),
              title: Text('已选 ${_selectedIds.length} 条'),
              actions: [
                FutureBuilder<List<ReadingRecord>>(
                  future: _future,
                  builder: (_, snap) {
                    final filtered = snap.hasData
                        ? _filter(snap.data!.reversed.toList())
                        : <ReadingRecord>[];
                    final allSelected = filtered.isNotEmpty &&
                        filtered.every((r) => _selectedIds.contains(r.id));
                    return IconButton(
                      tooltip: allSelected ? '全不选' : '全选',
                      onPressed: filtered.isEmpty
                          ? null
                          : () {
                              setState(() {
                                if (allSelected) {
                                  for (final r in filtered) {
                                    _selectedIds.remove(r.id);
                                  }
                                } else {
                                  for (final r in filtered) {
                                    _selectedIds.add(r.id);
                                  }
                                }
                              });
                            },
                      icon: Icon(allSelected
                          ? Icons.deselect
                          : Icons.select_all),
                    );
                  },
                ),
                FutureBuilder<List<ReadingRecord>>(
                  future: _future,
                  builder: (_, snap) {
                    final allRecords = snap.data ?? const <ReadingRecord>[];
                    final picked = allRecords
                        .where((r) => _selectedIds.contains(r.id))
                        .toList();
                    return TextButton.icon(
                      onPressed: picked.isEmpty
                          ? null
                          : () => _exportSelected(picked),
                      icon: const Icon(Icons.ios_share, size: 18),
                      label: Text('导出 (${_selectedIds.length})'),
                    );
                  },
                ),
                const SizedBox(width: 4),
              ],
            )
          : AppBar(
              title: Text(S.t('history.title')),
              actions: [
                FutureBuilder<List<ReadingRecord>>(
                  future: _future,
                  builder: (_, snap) {
                    return IconButton(
                      tooltip: S.t('btn.export'),
                      onPressed: (snap.hasData &&
                              snap.data!.isNotEmpty)
                          ? () => _enterSelectionMode()
                          : null,
                      icon: const Icon(Icons.ios_share),
                    );
                  },
                ),
                IconButton(
                  tooltip: S.t('btn.clear'),
                  onPressed: _confirmClear,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
      body: FutureBuilder<List<ReadingRecord>>(
        future: _future,
        builder: (ctx, snap) {
          if (snap.hasError) {
            return Center(child: TextButton(
              onPressed: _refresh,
              child: Text(S.t('history.load_failed')),
            ));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final all = snap.data!.reversed.toList();
          if (all.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('🌙', style: TextStyle(
                    fontSize: 56,
                    color: theme.colorScheme.onSurfaceVariant,
                  )),
                  const SizedBox(height: 12),
                  Text(S.t('history.empty_title'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      )),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(
                      S.t('history.empty_sub'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }

          // 出现过的引擎 ids (按使用次数排序)
          final engineCount = <String, int>{};
          for (final r in all) {
            engineCount[r.engineId] = (engineCount[r.engineId] ?? 0) + 1;
          }
          final usedEngines = engineCount.keys
              .map((id) => DivinationRegistry.get(id))
              .whereType<DivinationEngine>()
              .toList()
            ..sort((a, b) => (engineCount[b.id] ?? 0)
                .compareTo(engineCount[a.id] ?? 0));

          // 全部用过的标签 (按次数排)
          final tagCount = <String, int>{};
          for (final r in all) {
            for (final t in r.tags) {
              tagCount[t] = (tagCount[t] ?? 0) + 1;
            }
          }
          final usedTags = tagCount.keys.toList()
            ..sort((a, b) => (tagCount[b] ?? 0).compareTo(tagCount[a] ?? 0));

          final filtered = _filter(all);

          return Column(
            children: [
              // 搜索框
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: TextField(
                  controller: _searchCtl,
                  decoration: InputDecoration(
                    hintText: S.t('history.search_hint'),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _searchQuery.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchCtl.clear();
                              setState(() => _searchQuery = '');
                            },
                          ),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v.trim()),
                ),
              ),
              // 引擎过滤芯片
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    _filterChip(S.t('history.all'), _engineFilter == null,
                        () => setState(() => _engineFilter = null),
                        count: all.length),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: InputChip(
                        avatar: const Icon(Icons.calendar_today_outlined, size: 16),
                        label: Text(_dateFilter == null
                            ? S.t('history.pick_date')
                            : DateFormat('yyyy-MM-dd').format(_dateFilter!)),
                        onPressed: () => _pickDate(all),
                        onDeleted: _dateFilter == null ? null :
                            () => setState(() => _dateFilter = null),
                      ),
                    ),
                    ...usedEngines.map((e) => _filterChip(
                          '${e.emoji} ${e.nameZh}',
                          _engineFilter == e.id,
                          () => setState(() =>
                              _engineFilter = _engineFilter == e.id ? null : e.id),
                          count: engineCount[e.id] ?? 0,
                        )),
                  ],
                ),
              ),
              // 标签过滤
              if (usedTags.isNotEmpty)
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 6, top: 8),
                        child: Icon(Icons.local_offer_outlined,
                            size: 16, color: theme.colorScheme.onSurfaceVariant),
                      ),
                      ...usedTags.map((t) => _filterChip(
                            t,
                            _tagFilter.contains(t),
                            () => setState(() {
                              if (_tagFilter.contains(t)) {
                                _tagFilter.remove(t);
                              } else {
                                _tagFilter.add(t);
                              }
                            }),
                            count: tagCount[t] ?? 0,
                          )),
                    ],
                  ),
                ),
              const Divider(height: 1),
              // 结果计数
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text(
                  S.t('history.results').replaceAll('{n}', '${filtered.length}'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(S.t('history.no_match'),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            )),
                      )
                    : RefreshIndicator(
                        onRefresh: _refresh,
                        child: ListView.separated(
                          padding: const EdgeInsets.only(bottom: 16),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, i) => _buildItem(filtered[i], theme),
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _filterChip(String label, bool selected, VoidCallback onTap,
      {required int count}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 8, top: 6, bottom: 6),
      child: Material(
        color: selected
            ? theme.colorScheme.primary
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: selected
                        ? theme.colorScheme.onPrimary
                        : theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: (selected
                            ? theme.colorScheme.onPrimary
                            : theme.colorScheme.onSurface)
                        .withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text('$count',
                      style: TextStyle(
                        fontSize: 11,
                        color: selected
                            ? theme.colorScheme.onPrimary
                            : theme.colorScheme.onSurfaceVariant,
                      )),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildItem(ReadingRecord rec, ThemeData theme) {
    final engine = DivinationRegistry.get(rec.engineId);
    final emoji = engine?.emoji ?? '🔮';
    final summary = engine?.summarize(rec.result) ?? '';
    final accent = engine?.accentColorHex != null
        ? Color(engine!.accentColorHex!)
        : theme.colorScheme.primary;
    final selected = _selectedIds.contains(rec.id);

    final tile = ListTile(
      leading: _selectionMode
          ? Checkbox(
              value: selected,
              onChanged: (_) => _toggleSelected(rec.id),
              activeColor: accent,
            )
          : Container(
              width: 40, height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(emoji, style: const TextStyle(fontSize: 22)),
            ),
      title: Text(
        rec.isDailyTarot ? S.t('daily.title') :
            rec.question.isEmpty ? '(无具体问题)' : rec.question,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w500,
          color: rec.question.isEmpty
              ? theme.colorScheme.onSurfaceVariant
              : theme.colorScheme.onSurface,
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              '${rec.engineName}  ·  ${_dateFmt.format(rec.ts.toLocal())}\n$summary',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
            ),
          ),
          if (rec.journalNote.isNotEmpty)
            Text(rec.journalNote, maxLines: 1, overflow: TextOverflow.ellipsis),
          if (rec.tags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: rec.tags
                    .map((t) => Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(t,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 11,
                                color: theme.colorScheme.onSurface,
                              )),
                        ))
                    .toList(),
              ),
            ),
        ],
      ),
      isThreeLine: true,
      selected: _selectionMode && selected,
      selectedTileColor: accent.withValues(alpha: 0.08),
      onTap: _selectionMode
          ? () => _toggleSelected(rec.id)
          : () => _openDetail(rec),
      onLongPress: _selectionMode ? null : () => _enterSelectionMode(rec.id),
    );

    // 多选模式下禁用左滑删除, 避免误操作
    if (_selectionMode) return tile;

    return Dismissible(
      key: ValueKey(rec.id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: theme.colorScheme.errorContainer,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: Icon(Icons.delete_outline,
            color: theme.colorScheme.onErrorContainer),
      ),
      confirmDismiss: (_) async {
        return await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('删除这条记录?'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
                  FilledButton.tonal(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('删除'),
                  ),
                ],
              ),
            ) ??
            false;
      },
      onDismissed: (_) async {
        await HistoryStore.instance.deleteById(rec.id);
        _refresh();
      },
      child: tile,
    );
  }
}
