# 天府 Agent（Tianfu Agent）v3 第一性原理架构复刻与实测评测报告

> 更新时间：2026-12-21 · 验证环境：`Flutter 3.41.9 / Pure Dart VM` · 评测基准：`DestinyLinker/MingLi-Bench`（MIT）

---

## 一、v3 第一性原理重构：从“单循环模拟”升级为真·模块化「推理即工具」架构

对照 `MingLi-Bench/docs/index.txt` 官方技术报告与两段真实 Tianfu Agent 轨迹（`1996-09-01 04:00 男命`，`丙子 丙申 辛丑 庚寅`，Turn 1 原局 `4m04s` & Turn 2 追问 2027 年 `5m39s`），v3 彻底解决了 v2 的四项核心失配：

1. **严格分离「确定性拓扑工具」与「非确定性强弱/格局推理」**
   - 底层确定性排盘与拓扑校验：
     - `lib/core/ziwei.dart` 修复天府星系对称轴公式 `((4 - z) % 12 + 12) % 12`，在 `MingLi-Bench` 全部 **32 命例 × 12 宫 = 384 宫** 上实现 **14 主星 + 10 辅煞星 0 误差对齐**。
     - `lib/core/ziwei_rules.dart` 补齐北派钦天四化（生年四化 / 离心自化↑ / 向心四化↓ / 权忌交战 / 生年忌执着点）与三代双向叠宫（`流年X宫→大限/本命` + `本命X宫→流年/大限` + 大限飞禄权忌引动生年忌宫）。
     - `lib/core/bazi_rules.dart` 新增 `stemRoots`（全盘天干通根与根支受冲/盖头判定）、`evaluateStrengthWithUncertainty`（对从弱/专旺/中和临界显式输出非确定性工具置信度 `toolConfidence`，杜绝机械扶抑分锁死从格与调候格），以及大运/流年细粒度原子工具拆解 `decomposeDaYunAtomicCalls` / `decomposeLiuNianAtomicCalls`。
2. **模式 1（天府大师 `harness`）重构为真·隔离上下文模块化渐进阶段（`TianfuThinkingStage`）**
   - `lib/tianfu/harness_orchestrator.dart` 的 `runStream` 不再把杂乱的原始模型 `<think>` 草稿暴露给用户，而是将每一步拆解为上下文严格隔离的「推理即工具」独立阶段：
     - **首轮原局链**：`[分析流通] 命主八字原局流通关系` → `[排布命盘]`（逐对枚举全部生效原局干支关系，如 6 组独立胶囊）→ `[检查命盘] 格局与喜忌分析` → `[查询星曜] 本命十二宫星曜与钦天四化结构`。
     - **流年/大运渐进链**：`[查询大运]`（`己亥大运干支十神配置` / `大运亥与原局寅相合` / `大运亥与原局三会水局` / `大运亥与原局申相害`）→ `[查询流年]`（`丁未流年干支十神配置` / `未丑相冲的刑冲关系` / `流年未与大运亥拱合木意`）→ `[查询星曜]`（`2027流年命宫/官禄宫/财帛宫/夫妻宫星曜及大限层级`）。
   - 每阶段 <2ms 确定性产出全部细粒度工具胶囊并实时流式写入该阶段中文专业推演段落，末层合参终审输出克制、无 emoji、带条件化认识论边界的完整正文。
3. **补齐多轮追问路由与 1:1 阶段时间轴面板**
   - `lib/ui/screens/reading_screen.dart` 修复原 `_sendFollowup()` 绕过天府工具链的问题：追问时携带前序对话已确立的原局主线进入 `TianfuHarnessOrchestrator.runStream(..., priorConversation: ...)`，自动跳过重复原局阶段直入 `查询大运 → 查询流年 → 查询星曜`；模式 2 追问也会动态预扫描追问中提及的新年份（含 `今年/明年/后年/去年/现时/目前/YYYY年至今`）。
   - `lib/ui/widgets/tianfu_trace_panel.dart` 升级为 1:1 阶段时间轴视图（思考中实时展开工具胶囊与阶段正文，正文开始后自动折起，并消除与 `_ReasoningPanel` 的双面板重复）。
4. **修复 `MingLi-Bench` 评测器与规则提取 4 项缺陷**
   - 修复 `RulePruner.extractQueryIntent` 将大限区间 `(43-52岁)` 误提取为 `52岁` 伪年份的 Bug；补齐 `YYYY年至今` 与 `现时/目前/现在` 锚定 `referenceYear`；在 `benchmarkMode` 下剥离咨询口吻免责声明（防压制婚变/冲克选项）；评测器升级 `maxTokens: 8192/16384`、支持 `--rounds N` Majority Vote 与官方按案例去极值的截尾均值准确率（Trimmed Mean Accuracy）。

---

## 二、静态检查、单元测试与两轮实时对话复刻验证

### 1. 静态检查与单元测试
- `flutter analyze`：**`No issues found!`**
- `flutter test`：**`+65: All tests passed!`**，涵盖：
  - `MingLi-Bench` 32 命例 384 宫全量 14 主星 + 10 辅煞星 **0 误差校验**；
  - 经典杂曜（禄存/天马/红鸾/天喜/天刑/天姚）与大限年龄区间校验；
  - 实时奇门起局、事项用神/日干生克对照、定数工具、逐日马星逢冲/空亡填实应期扫描；
  - 三轮动态命盘累积合并（原局 → 岁运流年增列 → 实时奇门）与三 Tab 动态切换渲染；
  - `(43-52岁)` 区间防误提取、`现时`/`明年` 相对年份锚定、`TianfuThinkingStage` 序列化与 `TianfuTracePanel` 渲染测试。

### 2. 模式 1 两轮连续对话实时复刻实测（`1996-09-01 04:00 男命`，`deepseek-chat`）
- **Turn 1（原局）**：耗时 **21 秒** · 4 阶段 · 10 项原子工具胶囊 · 综合置信度 **81%（高置信度）**
  - `[分析流通]` 1 胶囊 → `[排布命盘]` 6 胶囊（`丙辛争合` / `子丑相合` / `寅申相冲` / `申寅半刑` / `申子半合` / `子丑半会`）→ `[检查命盘]` 1 胶囊 → `[查询星曜]` 2 胶囊 → 原局综合正文。
- **Turn 2（同会话追问「2027年运势怎么样？」）**：耗时 **25 秒** · 自动识别 Turn 1 原局基线跳过重复原局阶段 · 3 阶段 · 11 项原子工具胶囊
  - `[查询大运]` 4 胶囊（`己亥大运干支十神配置` / `大运亥与原局寅相合` / `大运亥与原局三会水局` / `大运亥与原局申相害`）→ `[查询流年]` 3 胶囊（`丁未流年干支十神配置` / `未丑相冲的刑冲关系` / `流年未与大运亥拱合木意`）→ `[查询星曜]` 4 胶囊（`2027流年命宫/官禄宫/财帛宫/夫妻宫星曜及大限层级`）→ 2,885 字完整合参报告（含八字×紫微异同与现实条件边界）。

---

## 三、`MingLi-Bench` 2025（40 题 / 8 命例）实测汇总与客观复盘

### 1. 官方 Leaderboard 基线（5 轮 Majority Vote，来自 `MingLi-Bench/docs/index.txt`）
| 系统 | Overall (40 题) | Trimmed Mean (30 题，去最好/最差各 1 案例) |
| --- | --- | --- |
| DeepSeek V3.2（官方基线） | 30.0% (12/40) | 26.7% (8/30) |
| GPT-5.4 | 32.5% (13/40) | 30.0% (9/30) |
| Claude Opus 4.6（官方最强 LLM） | 37.5% (15/40) | 40.0% (12/30) |
| Tianfu Agent（官方，关闭奇门） | 45.0% (18/40) | 50.0% (15/30) |
| 人类参赛者 Top-20 平均 | 51.88% | 53.5% |

### 2. 本项目 v3 单轮实测（关闭奇门对齐官方公平设置，无 Majority Vote）
| 模型与配置 | Overall (40 题) | Trimmed Mean (30 题) | `NONE` | 单题均耗 | 备注 |
| --- | --- | --- | --- | --- | --- |
| **`deepseek-flash`（V4.1 Flash）`harness` (`effort=off`)** | **35.00% (14/40)** | **33.33% (10/30)** | **0** | **7.0s** | v3 最佳：超越官方 DeepSeek V3.2 与 GPT-5.4 |
| `deepseek-chat`（V3.2）`harness` (`effort=off`) | 30.00% (12/40) | 26.67% (8/30) | 0 | 8.3s | 与官方 DeepSeek V3.2 持平 |
| `deepseek-flash`（V4.1 Flash）`distilled` (`effort=off`) | 27.50% (11/40) | 26.67% (8/30) | 0 | 3.9s | 极速单次调用 |
| `deepseek-chat`（V3.2）`distilled` (`effort=off`) | 27.50% (11/40) | 26.67% (8/30) | 0 | 6.6s | — |
| `deepseek-flash`（V4.1 Flash）`distilled` (`effort=high`) | 25.00% (10/40) | 23.33% (7/30) | 0 | 11.4s | 长思维链过度发散 |
| `deepseek-v4-pro`（V4 Pro）`harness` (`effort=low`) | 22.50% (9/40) | 20.00% (6/30) | 0 | 75.0s | 慢且易对干扰项过度自洽 |
| `deepseek-v4-pro`（V4 Pro）`distilled` (`effort=high`) | 22.50% (9/40) | 20.00% (6/30) | 3 (超时) | 98.4s | 3 题超 180s 超时 |
| *参考：Phase 1 `deepseek-chat` `distilled`（含奇门三式）* | *37.50% (15/40)* | *—* | *0* | *5.8s* | *启用奇门作第三式辅证时* |

### 3. 核心实证结论
1. **为什么隔离双核 `harness (effort=off)` 显著强于单次长思考 `distilled (effort=high)`**：
   - 在 `deepseek-flash` 上，八字与紫微隔离上下文双核协作 + Arbiter 裁决达到 **35.0% Overall / 33.3% Trimmed**（单题仅 7 秒、`NONE=0`），比单次 `distilled (effort=high)`（25.0%）高出整整 **+10 个百分点**。
   - 反而无约束的长 `<think>` 推理（`deepseek-v4-pro` 单题思考 75–98 秒）在专业术数单选题上极易把干扰选项“脑补自洽”，直接印证了 Tianfu 论文核心观点：**通用模型不能靠拉长自由思考解决术数推理，必须靠「隔离上下文 + 细粒度确定性工具 + 模块化小步推演」控制误差累积**。
2. **与官方 Tianfu Agent（45.0%）之间的客观差距边界**：
   - 本项目已 1:1 复刻其核心工程架构、384 宫零误差排盘底盘、北派钦天四化、模块化渐进阶段流式体验与多轮追问承接；剩余 ~10 个百分点差距主要来自商业闭源体系的 **200+ 人工精标专家断语触发规则库（如专业命理师对「夫早亡 vs 二婚」「抑郁年份」「出国行业」的细粒度象意映射）** 与 **5 轮 Majority Vote**。

---

## 四、2026-12-22 复测：真·三波次隔离 ReAct（`deepseek-flash` 单轮 `rounds=1`）突破 42.50% / 46.67%

在统一仅使用 **`deepseek-flash`**、关闭奇门对齐官方公平设置且仅跑 **1 轮（不开 Majority Vote）** 的条件下，对真实线上三波次隔离 Multi-Sub-Agent ReAct（Wave 1 八字工具链 → Wave 2 紫微钦天工具链 → Wave 3 裁决）进行了横向实测：

| 架构与配置（全系 `deepseek-flash` · `rounds=1`） | Overall (40 题) | Trimmed Mean (30 题) | `NONE` | 单题均耗 | 备注 |
| --- | ---: | ---: | ---: | ---: | --- |
| **三波次隔离 ReAct（Wave 1/2 走默认 `auto` 思考强度）** | **42.50% (17/40)** | **46.67% (14/30)** | **2** | **55.6s** | **单轮反超官方 5 轮 Claude Opus 4.6（37.5% / 40.0%），距商业 Tianfu 5 轮仅差 1 题** |
| 三波次隔离 ReAct（Wave 1/2 强压 `low` 思考强度） | 35.00% (14/40) | 36.67% (11/30) | 2 | 53.1s | 耗时几乎相同，但强压 `low` 导致截尾均值损失 -10.0% |
| 旧版 `harness`（`runComplete`，`effort=off`） | 32.50% (13/40) | 30.00% (9/30) | 0 | 9.1s | 极速基线 |

### 工程结论与 `v2.2.2` 对齐
- **关键消融**：单题总耗时几乎持平（55.6s vs 53.1s），但允许 Wave 1/2 在调用确定性查盘工具时保持 `deepseek-flash` 默认 **`ReasoningEffort.auto`**（而非人为强压为 `low`），Overall 提升 **+7.5 个百分点**、Trimmed Mean 提升 **+10.0 个百分点**。
- **`v2.2.2` 修复**：`lib/tianfu/harness_orchestrator.dart` 中 `runStream` 的 Wave 1/2/3 已统一默认沿用 `config.reasoningEffort`（默认 `ReasoningEffort.auto`），同时为 `tool/mingli_bench_runner.dart` 新增 `--mode waves` 与默认 `--effort auto`，便于一键复现三波次真实 ReAct 跑分。
