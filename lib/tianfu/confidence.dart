// 天府全链路置信度量化与跨流派冲突裁决器 (纯 Dart, 零 Flutter 依赖).

import 'models.dart';

class ConfidenceReport {
  final double consensusScore;
  final double overallConfidence;
  final String levelLabel;
  final List<String> breakdown;
  final List<String> conflictsResolved;

  const ConfidenceReport({
    required this.consensusScore,
    required this.overallConfidence,
    required this.levelLabel,
    required this.breakdown,
    required this.conflictsResolved,
  });
}

class ConfidenceQuantifier {
  static String levelOf(double score) {
    if (score >= 0.75) return '高置信度';
    if (score >= 0.55) return '中等置信度';
    return '审慎参考';
  }

  /// 模式 2 (蒸馏极速模式) 的确定性结构置信度量化.
  static ConfidenceReport quantifyDistilled({
    required bool hasBazi,
    required bool hasZiWei,
    required bool hasQiMen,
    required bool timeKnown,
    required bool genderKnown,
    required double boundaryPenalty,
    required int targetYearsCount,
    required int prunedRulesCount,
  }) {
    final breakdown = <String>[];
    double base = 0.68;

    final systemCount =
        (hasBazi ? 1 : 0) + (hasZiWei ? 1 : 0) + (hasQiMen ? 1 : 0);
    if (systemCount >= 3) {
      base += 0.12;
      breakdown.add('三式同参(八字+紫微+奇门)交叉互证 (+12%)');
    } else if (systemCount == 2) {
      base += 0.06;
      breakdown.add('双体系互证 (+6%)');
    } else {
      breakdown.add('单流派规则增强推演 (+0%)');
    }

    if (!timeKnown) {
      base -= 0.18;
      breakdown.add('缺失出生时辰，时柱与紫微命身受限 (-18%)');
    }
    if (!genderKnown) {
      base -= 0.05;
      breakdown.add('未提供性别，大运顺逆与配偶星以默认参看 (-5%)');
    }
    if (boundaryPenalty > 0) {
      base -= boundaryPenalty;
      breakdown.add('时辰临近交界/跨时辰修正风险 (-${(boundaryPenalty * 100).round()}%)');
    }
    if (targetYearsCount > 0) {
      base += 0.05;
      breakdown.add('已对 $targetYearsCount 个目标年份执行零心算确定性岁运扫描 (+5%)');
    }
    if (prunedRulesCount > 0) {
      breakdown.add('规则剪枝已过滤 $prunedRulesCount 条低权/冲突碎规则');
    }

    final clamped = base.clamp(0.30, 0.90);
    return ConfidenceReport(
      consensusScore: systemCount >= 3 ? 0.78 : (systemCount == 2 ? 0.72 : 0.68),
      overallConfidence: clamped,
      levelLabel: levelOf(clamped),
      breakdown: breakdown,
      conflictsResolved: const [],
    );
  }

  /// 模式 1 (多 Sub-Agent Harness 模式) 的跨流派共识度与综合置信度量化.
  static ConfidenceReport quantifyHarness({
    required List<SubAgentReport> reports,
    required bool timeKnown,
    required bool genderKnown,
    required double boundaryPenalty,
  }) {
    if (reports.isEmpty) {
      return const ConfidenceReport(
        consensusScore: 0.50,
        overallConfidence: 0.45,
        levelLabel: '审慎参考',
        breakdown: ['无可用子智能体报告'],
        conflictsResolved: [],
      );
    }

    final breakdown = <String>[];
    final conflicts = <String>[];

    // 1. 子智能体加权平均自信度 (八字 0.40, 紫微 0.40, 奇门 0.20)
    double weightedSum = 0;
    double weightTotal = 0;
    for (final r in reports) {
      final w = switch (r.agentId) {
        'bazi' => 0.40,
        'ziwei' => 0.40,
        'qimen' => 0.20,
        _ => 0.30,
      };
      weightedSum += r.confidence.clamp(0.25, 0.95) * w;
      weightTotal += w;
    }
    final avgAgentConf = weightTotal > 0 ? weightedSum / weightTotal : 0.65;
    breakdown.add('子智能体加权证据强度: ${(avgAgentConf * 100).round()}%');

    // 2. 跨流派共识计算
    double consensus = 0.72;
    final votes = reports
        .where((r) =>
            r.preferredOption != null && r.preferredOption!.trim().isNotEmpty)
        .toList();

    if (votes.length >= 2) {
      final counts = <String, int>{};
      for (final v in votes) {
        final opt = v.preferredOption!.trim().toUpperCase();
        counts[opt] = (counts[opt] ?? 0) + 1;
      }
      final maxAgree = counts.values.reduce((a, b) => a > b ? a : b);
      consensus = maxAgree / votes.length;
      if (consensus >= 0.99) {
        breakdown.add('跨流派投票完全一致 (${votes.length}/${votes.length})');
      } else if (consensus >= 0.60) {
        final dissent = votes
            .where((v) =>
                counts[v.preferredOption!.trim().toUpperCase()] != maxAgree)
            .map((v) => '${v.agentLabel}倾向${v.preferredOption}')
            .join('、');
        conflicts.add('多数派达成共振，少数分歧($dissent)交由主干权重裁决');
        breakdown.add('跨流派多数一致 (${(consensus * 100).round()}%)');
      } else {
        conflicts.add(
          '各流派首选存在明显分歧(${votes.map((v) => "${v.agentLabel}:${v.preferredOption}").join(" vs ")})，按 Tier-1 主干与岁运直冲强弱裁决',
        );
        breakdown.add('跨流派分歧较大 (${(consensus * 100).round()}%)，已主动压低置信度');
      }
    } else if (reports.length >= 2) {
      // 非选择题场景: 根据置信度方差与 caveats 评估一致性
      final confs = reports.map((r) => r.confidence).toList();
      final maxC = confs.reduce((a, b) => a > b ? a : b);
      final minC = confs.reduce((a, b) => a < b ? a : b);
      final spread = maxC - minC;
      consensus = (0.86 - spread * 0.6).clamp(0.45, 0.90);
      if (spread >= 0.25) {
        conflicts.add(
          '不同流派证据强弱跨度较大 (${(minC * 100).round()}%~${(maxC * 100).round()}%)，已按主干强证优先综合',
        );
      }
      breakdown.add('多核定性协同共识度: ${(consensus * 100).round()}%');
    }

    // 3. 工具调用覆盖加分 (每调到有效确定性工具适度提升可追溯度)
    final totalTools = reports.fold<int>(0, (s, r) => s + r.toolCalls.length);
    final toolBonus = (totalTools >= 4 ? 0.06 : (totalTools >= 2 ? 0.03 : 0.0));
    if (toolBonus > 0) {
      breakdown.add('确定性原子工具实证校验 ($totalTools 次调用, +${(toolBonus * 100).round()}%)');
    }

    // 4. 输入完整性与交界惩罚
    double penalty = 0.0;
    if (!timeKnown) {
      penalty += 0.16;
      breakdown.add('出生时辰未知 (-16%)');
    }
    if (!genderKnown) {
      penalty += 0.04;
      breakdown.add('性别未知 (-4%)');
    }
    if (boundaryPenalty > 0) {
      penalty += boundaryPenalty;
      breakdown.add('时辰交界风险 (-${(boundaryPenalty * 100).round()}%)');
    }

    final rawOverall =
        avgAgentConf * 0.58 + consensus * 0.42 + toolBonus - penalty;
    final overall = rawOverall.clamp(0.30, 0.94);

    return ConfidenceReport(
      consensusScore: consensus,
      overallConfidence: overall,
      levelLabel: levelOf(overall),
      breakdown: breakdown,
      conflictsResolved: conflicts,
    );
  }
}
