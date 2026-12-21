# divine —— 多体系占卜 app

跨平台占卜 app（Android / Windows / Web / macOS），算法层本地纯函数，解读层接 OpenAI 兼容的任意 LLM（DeepSeek / OpenAI / Kimi / 智谱 / Ollama / …），用户自带 key。

## 已实现的占卜法（19 种）

| 体系 | 实现 |
|---|---|
| 天府合参 🏛️ | 八字×紫微北派钦天四化×奇门遁甲三式合参，双模切换（蒸馏极速 / 天府大师多阶段推理即工具），支持三 Tab 实时动态命盘（原局→流年/大运增列→实时奇门起局）与结构化分析报告 |
| 奇门遁甲 🧭 | 时家转盘拆补法（24 节气三元/九宫天地盘/八神九星八门/60+十干克应/定数与逐日马星逢冲·空亡填实应期扫描） |
| 塔罗 🃏 | 真韦特公版图 78 张 + 4 种牌阵 + 翻转动画 + 正逆位 |
| 雷诺曼 🎴 | 36 张 emoji 牌面 + 三牌线 / 九宫格 |
| 周易六爻 ☯ | 三钱法 + 64 卦 + 动爻变卦 + 卦象六爻视觉化 |
| 梅花易数 🌸 | 邵雍数字起卦 + 体用变互 |
| 八字 🐉 | 真排盘 (lunar): 四柱 + 十神 + 大运 |
| 紫微斗数 ✶ | 完整排盘: 14 主星 + 六吉六煞 + 四化禄权科忌 + 12 大限 + 流年 + 当前大限/流年宫高亮 |
| 西洋占星 🪐 | sweph: 十行星 + Placidus 宫 + 相位 + 行运 + 推运 + 太阳弧 + 中点 + wheel 叠加可视化 |
| 印度占星 🕉 | sweph 恒星黄道 (Lahiri ayanamsa) Vedic 视角 |
| 数字命理 🔢 | 毕达哥拉斯生命数 + 大师数 + 光晕脉冲展示 |
| 卢恩符文 ᚱ | Elder Futhark 24 符 + 3 阵 + 石头质感卡 |
| Ogham 🌳 | 凯尔特树文字 20+5 + 木纹质感卡 |
| 玛雅卓尔金 🐆 | 260 日历: 20 日签 + 13 银河音, 出生印记 / 今日讯息 |
| 西方土占 ⛰️ | Geomancy 16 figures + 母女侄见证判官标准盘 |
| 解梦 💤 | 多视角: 荣格 / 弗洛伊德 / 东方 / 灵性 / 反复梦 / 噩梦 |
| 经典占卜 📖 | 圣经 / 道德经 / 论语 / 诗经 / 庄子 随机引段, 羊皮卷展开 |
| 是否占卜 ⚖️ | 塔罗 / 三硬币 / 魔法八号球, YES/NO 大字动画 |
| 通用 AI 占卜 🔮 | 4 种模式 + 水晶球动画 |

## 体验要点

- **离线占卜**: 9 种占卜法没配 LLM 也能用, 先看抽到的牌/卦, 想看 AI 解读再点
- **结果先于解读**: 用户主动点「让 AI 解读这次占卜」才走 LLM, 不浪费 token
- **多人档案**: 出生信息建一次, 八字/占星/数字命理一键复用
- **流式 + 推理可见**: 适配 DeepSeek V4.1 (`deepseek-flash`) / DeepSeek V4 Pro 等推理模型, 支持思考模式开关与推理强度调节 (关闭/低/高/极致), 思考过程可折叠展开
- **断流可续**: 切到别的 app 网络断了, 会保留已生成部分, 点「继续」让 LLM 接着写
- **历史**: 自动保存, 标签 + 关键词搜索 + 引擎筛选 + Markdown 导出
- **懒人配置**: 一键预设 + 一键打开 provider 注册页 + 测试连接

## 后续路线 (Roadmap)

已完成:
- [x] **八字深入** — 十神 (天干 + 地支藏干) + 大运 + 起运推算
- [x] **塔罗牌面 (Wikimedia 公版) + 翻牌动画**
- [x] **Android 前台服务保活网络**
- [x] **紫微斗数完整排盘** — 命/身宫, 五行局, 14 主星, 六吉六煞 (左辅右弼天魁天钺文昌文曲 + 擎羊陀罗火星铃星地空地劫), 四化 (禄权科忌), 12 大限, 流年命宫
- [x] **占星完整推运** — 十大行星黄经 + Placidus 宫位 + 主要相位 + 行运 (transits) + 二次推运 + 太阳弧 + 中点
- [x] **i18n (中/英)** — UI chrome + 引擎名双语
- [x] **自定义提示词** — 每种占卜法可建多个 system prompt 切换
- [x] **完整应用设置** — 主题/字号/通知/流式/历史/默认引擎/导出导入/清除数据/关于
- [x] **占星可视化** — 行运 (外圈蓝)、推运 (内圈紫) 叠加到本命盘 wheel, 行运 → 本命的紧密相位虚线
- [x] **紫微大限/流年高亮** — 在 12 宫盘上根据当前年龄/年份, 当前大限宫橙边 + "限", 流年命宫绿边 + "年"
- [x] **手抽模式** — 9 种占卜 (塔罗/雷诺曼/六爻/梅花/卢恩/Ogham/土占/经典占卜/是否) 都可以"我自己抽好填进来", app 只负责 AI 解读
- [x] **天府合参 & 实时动态命盘（v0.9.8）** — 八字气势流通与藏干暗战、紫微 384 宫零误差 + 北派钦天四化 A/B/C/D 徽标与离心/向心箭头、时家奇门拆补法实时问事起局与定数/逐日应期扫描、三 Tab 动态联动工作台（紫微斗数 / 八字奇门 / 结构化分析报告）与模块化阶段思考面板

## 怎么跑

```bash
cd divine_app
flutter pub get

flutter run -d chrome     # 浏览器, 最快
flutter run -d macos       # Mac 桌面
flutter run                # 真机/模拟器 (需要 Xcode / Android Studio)
```

第一次进入 → 右上角齿轮 → 「不会申请 key？看教程」→ 选 DeepSeek → 跳浏览器申请 → 粘贴 → 测试连接 → 保存。

## 文件结构

```
lib/
├── main.dart                          # 入口 + 引擎注册
├── core/                              # 占卜引擎 (每种占卜法一个文件)
│   ├── divination.dart                # 抽象层 + 注册表 + InputField/Variant 定义
│   ├── tarot.dart  lenormand.dart
│   ├── iching.dart  plum.dart
│   ├── bazi.dart  astrology.dart
│   ├── numerology.dart  runes.dart  ogham.dart
│   ├── biblio.dart  yesno.dart  generic.dart
├── llm/
│   ├── config.dart                    # LLM 配置 + 预设
│   └── client.dart                    # OpenAI 兼容 SSE 流式 (支持 reasoning_content)
├── storage/
│   ├── history.dart                   # 历史 (含 tags)
│   └── profile.dart                   # 出生档案
└── ui/screens/
    ├── home_screen.dart
    ├── reading_screen.dart             # 占卜 + 聊天 + 标签编辑
    ├── settings_screen.dart            # LLM 设置
    ├── provider_guide_screen.dart      # 申请 key 教程 + 跳转
    ├── profiles_screen.dart            # 档案管理
    └── history_screen.dart             # 历史搜索 + 标签筛选 + 导出
```

## 怎么加新占卜法

```dart
// lib/core/your_method.dart
class YourEngine extends DivinationEngine {
  @override String get id => 'your_id';
  @override String get nameZh => '你的占卜法';
  @override String get emoji => '✨';
  // ... 实现 systemPrompt / variants / perform / buildUserPrompt
}

// lib/main.dart 加一行
DivinationRegistry.register(YourEngine());
```

UI 自动识别, 不用改任何其他文件。

## CI / 发布

`.github/workflows/build.yml`:
- push 任何分支 → 跑 test + analyze + 四平台 build (Android / Web / Windows / macOS), 产物上传为 artifacts (30 天)
- push tag `v*` → 自动建一个 GitHub Release, 挂 APK + Web zip + Windows zip + macOS zip

```bash
git tag v0.x.y
git push origin v0.x.y
```

## 数据存储

- LLM API key: 系统钥匙串 (iOS Keychain / Android Keystore via flutter_secure_storage)
- 占卜历史 / 档案 / 其它配置: `SharedPreferences` (本地, 不上云)
- 历史可导出为 Markdown (在历史页右上角分享图标)

## License

MIT.
