// 奇门遁甲 (QiMen DunJia) — 时家转盘拆补法确定性排盘与规则引擎 (纯 Dart, 零 Flutter 依赖).
//
// 完整实现:
//   1. 24 节气精确交节判定 + 拆补法定上/中/下三元 + 阴阳遁 1..9 局
//   2. 地盘三奇六仪 (戊己庚辛壬癸丁丙乙) 阳顺阴逆布洛书九宫
//   3. 时柱旬首隐六仪定值符九星、值使八门 (中五寄坤二, 转盘携天禽与禽寄干)
//   4. 外圈顺时针环 [1,8,3,4,9,2,7,6] 转盘排九星/天盘奇仪、八门(飞九宫定值使再环转)、八神(阳顺阴逆)
//   5. 日/时旬空落宫、驿马落宫、六仪击刑、奇仪入墓、门迫/宫迫、星门伏吟反吟与十干克应吉凶格
//   6. QiMenRuleEngine 原子规则查询 (用神落宫、生克比和、流年干落宫对比)

import 'package:lunar/lunar.dart';

import 'bazi_rules.dart';
import 'divination.dart';
import 'solar_time.dart';

const List<String> _qiYiOrder = ['戊', '己', '庚', '辛', '壬', '癸', '丁', '丙', '乙'];

/// 外圈顺时针 8 宫洛书序: 坎1 → 艮8 → 震3 → 巽4 → 离9 → 坤2 → 兑7 → 乾6
const List<int> _outerRing = [1, 8, 3, 4, 9, 2, 7, 6];

const Map<int, String> qimenPalaceNames = {
  1: '坎一宫',
  2: '坤二宫',
  3: '震三宫',
  4: '巽四宫',
  5: '中五宫',
  6: '乾六宫',
  7: '兑七宫',
  8: '艮八宫',
  9: '离九宫',
};

const Map<int, String> qimenPalaceDirection = {
  1: '正北',
  2: '西南',
  3: '正东',
  4: '东南',
  5: '中宫',
  6: '西北',
  7: '正西',
  8: '东北',
  9: '正南',
};

const Map<int, String> qimenPalaceElement = {
  1: '水',
  2: '土',
  3: '木',
  4: '木',
  5: '土',
  6: '金',
  7: '金',
  8: '土',
  9: '火',
};

const Map<int, List<String>> _palaceBranches = {
  1: ['子'],
  8: ['丑', '寅'],
  3: ['卯'],
  4: ['辰', '巳'],
  9: ['午'],
  2: ['未', '申'],
  7: ['酉'],
  6: ['戌', '亥'],
  5: [],
};

const Map<int, String> _originStar = {
  1: '天蓬',
  2: '天芮',
  3: '天冲',
  4: '天辅',
  5: '天禽',
  6: '天心',
  7: '天柱',
  8: '天任',
  9: '天英',
};

const Map<int, String> _originDoor = {
  1: '休门',
  2: '死门',
  3: '伤门',
  4: '杜门',
  5: '死门', // 中五寄坤二
  6: '开门',
  7: '惊门',
  8: '生门',
  9: '景门',
};

const Map<String, String> _doorElement = {
  '休门': '水',
  '生门': '土',
  '伤门': '木',
  '杜门': '木',
  '景门': '火',
  '死门': '土',
  '惊门': '金',
  '开门': '金',
};

const List<String> _eightDeities = [
  '值符', '腾蛇', '太阴', '六合', '白虎', '玄武', '九地', '九天',
];

const Map<int, String> _xunShouLabel = {
  0: '甲子戊',
  10: '甲戌己',
  20: '甲申庚',
  30: '甲午辛',
  40: '甲辰壬',
  50: '甲寅癸',
};

const Map<int, String> _xunShouYi = {
  0: '戊',
  10: '己',
  20: '庚',
  30: '辛',
  40: '壬',
  50: '癸',
};

/// 24 节气 → (isYangDun, [上元局, 中元局, 下元局])
const Map<String, (bool, List<int>)> _jieQiJuTable = {
  // 阳遁 (冬至 → 芒种)
  '冬至': (true, [1, 7, 4]),
  '小寒': (true, [2, 8, 5]),
  '大寒': (true, [3, 9, 6]),
  '立春': (true, [8, 5, 2]),
  '雨水': (true, [9, 6, 3]),
  '惊蛰': (true, [1, 7, 4]),
  '春分': (true, [3, 9, 6]),
  '清明': (true, [4, 1, 7]),
  '谷雨': (true, [5, 2, 8]),
  '立夏': (true, [4, 1, 7]),
  '小满': (true, [5, 2, 8]),
  '芒种': (true, [6, 3, 9]),
  // 阴遁 (夏至 → 大雪)
  '夏至': (false, [9, 3, 6]),
  '小暑': (false, [8, 2, 5]),
  '大暑': (false, [7, 1, 4]),
  '立秋': (false, [2, 5, 8]),
  '处暑': (false, [1, 4, 7]),
  '白露': (false, [9, 3, 6]),
  '秋分': (false, [7, 1, 4]),
  '寒露': (false, [6, 9, 3]),
  '霜降': (false, [5, 8, 2]),
  '立冬': (false, [6, 9, 3]),
  '小雪': (false, [5, 8, 2]),
  '大雪': (false, [4, 7, 1]),
};

/// 六仪击刑: 天盘干 → 击刑宫号
const Map<String, int> _jiXingPalace = {
  '戊': 3, // 甲子戊落震3 (子卯刑)
  '己': 2, // 甲戌己落坤2 (戌未刑)
  '庚': 8, // 甲申庚落艮8 (申寅刑)
  '辛': 9, // 甲午辛落离9 (午午自刑)
  '壬': 4, // 甲辰壬落巽4 (辰辰自刑)
  '癸': 4, // 甲寅癸落巽4 (寅巳刑)
};

/// 奇仪入墓: 天盘干 → 入墓宫号
const Map<String, int> _ruMuPalace = {
  '乙': 6, // 乙木墓戌(乾6) / 或坤2(未), 取主流乾6/坤2
  '丙': 6, // 丙火墓戌(乾6)
  '戊': 6, // 戊土墓戌(乾6)
  '丁': 8, // 丁火墓丑(艮8)
  '己': 8, // 己土墓丑(艮8)
  '庚': 8, // 庚金墓丑(艮8)
  '辛': 4, // 辛金墓辰(巽4)
  '壬': 4, // 壬水墓辰(巽4)
  '癸': 2, // 癸水墓未(坤2)
};

/// 经典十干克应吉凶格 (天盘干 + 地盘干 → 描述)
const Map<String, String> _stemPatterns = {
  '戊+丙': '青龙返首(大吉·谋事顺遂得助)',
  '丙+戊': '飞鸟跌穴(大吉·百事洞达)',
  '丙+乙': '日月并行(吉·公私皆利)',
  '乙+丙': '奇仪顺遂(吉·升迁喜庆)',
  '丁+乙': '玉女奇生(吉·文书喜信)',
  '乙+丁': '奇仪相佐(吉·文书合作顺)',
  '戊+丁': '青龙耀明(吉·求名见贵)',
  '丁+戊': '青龙转光(吉·官人升迁)',
  '乙+戊': '阴害阳门(利阴事不利阳事·私下缓冲可行，正式公开流程易有微妙摩擦)',
  '己+丙': '火悖地户(男主拧巴纠结、冤冤相害，内部有微妙不对付)',
  '戊+辛': '青龙折足(吉门可谋、凶门防折损与半途受挫)',
  '辛+丁': '狱神得奇(解困得助·宜缓中求进)',
  '壬+己': '反吟蛇刑(反复纠缠、难一下痛快拍板)',
  '戊+壬': '青龙入天牢(阴私阻滞·宜静不宜躁进)',
  '戊+乙': '青龙合灵(门吉事吉、门凶事凶)',
  '戊+己': '贵人入狱(公私皆不利·宜待冲出)',
  '戊+癸': '青龙华盖(吉门招福、凶门多阻)',
  '己+乙': '地户逢星(暗中谋划、不宜明张旗鼓)',
  '己+丁': '朱雀入墓(先曲后直、文书易迟滞)',
  '己+戊': '犬遇青龙(门吉谋望遂意)',
  '己+庚': '刑格返名(先动不利、宜退守观望)',
  '己+辛': '游魂入墓(易迷茫犹疑、思虑偏重)',
  '己+壬': '地网高张(滞留难行、易被琐事牵绊)',
  '己+癸': '地刑玄武(暗昧反复、信息不透明)',
  '乙+己': '日奇入雾(暧昧不明、安排模糊)',
  '乙+壬': '日奇入地(尊卑悖乱、沟通易生错位)',
  '乙+癸': '华盖逢星(宜遁迹修养、静守蓄力)',
  '丙+己': '火悖入刑(防口舌文书与流程卡顿)',
  '丙+辛': '月奇相合(谋事能成、易有折中方案)',
  '丙+壬': '火入天罗(是非颇多、内外拉扯)',
  '丙+癸': '华盖悖师(暗中阻隔、宜防小人或情绪干扰)',
  '丁+丙': '星随渤转(贵人越级相助、宜借势)',
  '丁+己': '火入勾陈(私情纠葛、细节易反复)',
  '丁+庚': '年月日时格(文书阻隔但行人/结果终归)',
  '丁+辛': '朱雀入狱(先困后通、罪人释囚)',
  '丁+壬': '五神互合(贵人恩诏、合作可成)',
  '辛+乙': '白虎猖狂(凶·防口舌损伤分离)',
  '乙+辛': '青龙逃走(凶·防财散人离)',
  '癸+丁': '腾蛇夭矫(凶·文书官司忧惊)',
  '丁+癸': '朱雀投江(凶·文书失误是非)',
  '庚+丙': '太白入荧(凶·防贼盗争执先攻)',
  '丙+庚': '荧入太白(凶·门户破败阻隔)',
  '庚+乙': '太白蓬星(合中有阻·退守为安)',
  '乙+庚': '日奇被刑(争讼破合)',
  '庚+戊': '天乙伏宫(大凶·百事阻滞换局)',
  '戊+庚': '值符飞宫(变动移徙·不利守旧)',
  '庚+癸': '大格(凶·出行阻滞变动)',
  '庚+壬': '小格/上格(远行迷失变动)',
  '庚+己': '刑格(防官司口舌)',
  '庚+庚': '太白同宫/战格(冲突对抗)',
  '壬+癸': '幼女奸淫/罗网(暧昧纠缠)',
  '癸+壬': '复见腾蛇(反复难决)',
  '辛+丙': '干合悖师(因财或沟通生拗、先合后议)',
  '辛+戊': '困龙被伤(妄动失利、守静安分)',
  '辛+己': '入狱自刑(自我消耗、内耗偏重)',
  '辛+庚': '白虎出力(刀刃相接、宜避正面硬碰)',
  '辛+辛': '伏吟天庭(自纠自缠、公废私滞)',
  '辛+壬': '凶蛇入狱(两端争执、难分轻重)',
  '辛+癸': '天牢华盖(日月失明、误入网罗)',
  '壬+乙': '小蛇得势(温和柔顺、顺水推舟)',
  '壬+丙': '水蛇入火(官灾口舌、急则生乱)',
  '壬+丁': '干合蛇刑(文书牵连、先烦后顺)',
  '壬+戊': '小蛇化龙(男得机遇、顺势推进)',
  '壬+庚': '太白擒蛇(刑狱公平、规则分明)',
  '壬+辛': '腾蛇相缠(纵得吉门亦难彻底安宁)',
  '壬+壬': '蛇入地罗(外人缠绕、内事索索)',
  '癸+乙': '华盖蓬星(贵人禄位、静中得助)',
  '癸+丙': '华盖悖师(贵贱不利、宜防急躁)',
  '癸+戊': '天乙会合(吉门财喜婚姻可成)',
  '癸+己': '华盖地户(音信阻隔、宜先沟通)',
  '癸+庚': '太白入网(以暴争讼、自罹其咎)',
  '癸+辛': '网盖天牢(占病占讼多缠绵)',
  '癸+癸': '天网四张(行人伴侣受阻、宜缓图)',
};

const Map<String, String> _deityMeaning = {
  '值符': '主尊贵、核心掌控、领导与大势庇护',
  '腾蛇': '主虚惊、牵缠、变化反复与思虑过重',
  '太阴': '主阴柔、隐秘、细腻策划与暗中相助',
  '六合': '主合作、婚姻、中介、人际和合与多方协调',
  '白虎': '主刚猛、压力、阻隔、突发与硬碰硬',
  '玄武': '主暗昧、模糊、不透明、心里没底或信息未明',
  '九地': '主沉静、持久、保守、缓慢沉淀与稳守',
  '九天': '主高远、外扩、想飞、主动突破与远行外散',
};

const Map<String, String> _starMeaning = {
  '天蓬': '主大谋、变通、冒进与暗中盘算',
  '天芮': '主问题、症结、学习交友与拖滞隐患',
  '天芮(禽)': '主症结与中正兼备，既有牵绊亦有承托',
  '天冲': '主雷厉风行、行动力、冲动与迅速突破',
  '天辅': '主文教、辅佐、规章、文雅与从容规划',
  '天禽': '主中正、包容、厚重与稳健承托',
  '天心': '主理性思考、筹划、管理、医药与解决之道',
  '天柱': '主口舌、支撑、破坏与直爽承压',
  '天任': '主稳重、承担、迟缓与责任感强',
  '天英': '主血气、急躁、面子、文书与短暂亮眼',
};

const Map<String, String> _doorMeaning = {
  '休门': '主休息、恢复、暂停、调整、贵人调和与偏柔和之事',
  '生门': '主生机、利润、求财、置业与增长扩张',
  '伤门': '主竞争、行动力、损耗、主动推进与摩擦',
  '杜门': '主闭塞、技术保密、藏匿、不愿公开与受堵',
  '景门': '主文书、计划、消息、公开呈现、考核与血气',
  '死门': '主停滞、结束、执拗、土地与不动之象',
  '惊门': '主焦虑、担忧、口舌、被刺激、心里烦与突发声响',
  '开门': '主工作、事业、公开推进、开启新局与领导决断',
};

const Map<String, String> _palaceXiangYi = {
  '坎一宫': '水·主流动、险阻、私下思虑与隐微之事',
  '坤二宫': '土·主承载、缓慢、大众、母亲与落地细节',
  '震三宫': '木·主震动、起步、行动与突然发声',
  '巽四宫': '木·主风行、犹豫进退、传播与通道',
  '中五宫': '土·主核心枢纽，寄坤二宫运行',
  '乾六宫': '金·主权威、领导、规矩、决断与远行',
  '兑七宫': '金·主口、主说、沟通交代、喜悦或小口舌',
  '艮八宫': '土·主止步、门槛、等待、迟缓与转折节点',
  '离九宫': '火·主明亮、外显、情绪焦灼、文书与面子',
};

const Map<int, String> _palaceTrigram = {
  1: '坎',
  2: '坤',
  3: '震',
  4: '巽',
  5: '中',
  6: '乾',
  7: '兑',
  8: '艮',
  9: '离',
};

const Map<String, String> _zhiChongMap = {
  '子': '午', '午': '子',
  '丑': '未', '未': '丑',
  '寅': '申', '申': '寅',
  '卯': '酉', '酉': '卯',
  '辰': '戌', '戌': '辰',
  '巳': '亥', '亥': '巳',
};

/// 驿马对应地支: 申子辰马在寅, 寅午戌马在申, 巳酉丑马在亥, 亥卯未马在巳.
String _yiMaBranchOfZhi(String zhi) {
  if (const ['申', '子', '辰'].contains(zhi)) return '寅';
  if (const ['寅', '午', '戌'].contains(zhi)) return '申';
  if (const ['巳', '酉', '丑'].contains(zhi)) return '亥';
  return '巳';
}

/// 月支对应月令旺相五行 (如 子月水旺).
String _monthDominantElement(String monthZhi) {
  if (const ['寅', '卯'].contains(monthZhi)) return '木';
  if (const ['巳', '午'].contains(monthZhi)) return '火';
  if (const ['申', '酉'].contains(monthZhi)) return '金';
  if (const ['亥', '子'].contains(monthZhi)) return '水';
  return '土';
}

/// 五行在月令下的旺相休囚死状态.
String _seasonStateOf(String monthElement, String targetElement) {
  if (monthElement == targetElement) return '旺';
  const gen = {'木': '火', '火': '土', '土': '金', '金': '水', '水': '木'};
  const ctrl = {'木': '土', '土': '水', '水': '火', '火': '金', '金': '木'};
  if (gen[monthElement] == targetElement) return '相';
  if (gen[targetElement] == monthElement) return '休';
  if (ctrl[targetElement] == monthElement) return '囚';
  if (ctrl[monthElement] == targetElement) return '死';
  return '平';
}

String _fiveElementRelation(String a, String b) {
  if (a.isEmpty || b.isEmpty) return '未知';
  if (a == b) return '比和(平吉)';
  const gen = {'木': '火', '火': '土', '土': '金', '金': '水', '水': '木'};
  const ctrl = {'木': '土', '土': '水', '水': '火', '火': '金', '金': '木'};
  if (gen[a] == b) return '相生($a生$b)';
  if (gen[b] == a) return '受生($b生$a)';
  if (ctrl[a] == b) return '相克($a克$b)';
  if (ctrl[b] == a) return '受克($b克$a)';
  return '平';
}

bool _doesControl(String a, String b) {
  const ctrl = {'木': '土', '土': '水', '水': '火', '火': '金', '金': '木'};
  return ctrl[a] == b;
}

int _yiMaPalaceOfZhi(String zhi) {
  if (const ['申', '子', '辰'].contains(zhi)) return 8; // 马在寅 → 艮8
  if (const ['寅', '午', '戌'].contains(zhi)) return 2; // 马在申 → 坤2
  if (const ['巳', '酉', '丑'].contains(zhi)) return 6; // 马在亥 → 乾6
  return 4; // 马在巳 → 巽4
}

String _resolveCurrentJieQiName(Solar solar, Lunar lunar) {
  final targetStr = solar.toYmdHms();
  final table = lunar.getJieQiTable();
  String? bestName;
  String bestTime = '';
  for (final entry in table.entries) {
    final key = entry.key;
    // lunar 内部大小写键统一: 中文节气名在 _jieQiJuTable 中直接匹配
    if (!_jieQiJuTable.containsKey(key)) continue;
    final tStr = entry.value.toYmdHms();
    if (tStr.compareTo(targetStr) <= 0 &&
        (bestTime.isEmpty || tStr.compareTo(bestTime) > 0)) {
      bestTime = tStr;
      bestName = key;
    }
  }
  if (bestName != null) return bestName;
  final prev = lunar.getPrevJieQi(false).getName();
  if (_jieQiJuTable.containsKey(prev)) return prev;
  return '冬至';
}

class QiMenEngine extends DivinationEngine {
  @override
  String get id => 'qimen';
  @override
  String get nameZh => '奇门遁甲';
  @override
  String get nameEn => 'QiMen DunJia';
  @override
  String get emoji => '🧭';
  @override
  String get tagline => '时家转盘 · 拆补九宫';
  @override
  String get description =>
      '中国古代三式之首，以节气阴阳遁与拆补法排定洛书九宫，融汇八神、九星、八门与天地盘三奇六仪。'
      '既可按生辰排「终身命局」与八字紫微互证，亦可按起局时刻排「问事时局」推演决策成败与方位应期。';

  @override
  int? get accentColorHex => 0xFF1F6E66;

  @override
  bool get hasStandaloneResult => true;

  @override
  String get systemPrompt =>
      '你是一位精研时家转盘奇门遁甲（拆补法）的实战派决策顾问，强调逻辑严密、象理清晰。\n'
      '\n阅读规则:\n'
      '1. 用户给出的阴阳遁局数、九宫天地盘奇仪、九星、八门、八神、空亡与驿马均由精确算法排出，禁止自行重排。\n'
      '2. 严格区分用神：日干代表命主/问事人，时干代表所问之事，年命代表终身根基；再按主题取开门(事业)、生门(财运)、六合与乙庚(婚姻)、天芮与天心(健康)、天辅与景门(学业)。\n'
      '3. 先看格局大势（伏吟/反吟、值符值使、击刑/入墓/门迫/空亡），再看日干宫与用神宫的五行生克比和关系，最后结合十干克应定细节。\n'
      '4. 给出明确的趋避建议、时间窗口与有利方位，不使用 emoji，用中文回答。';

  @override
  List<DivinationVariant> get variants => const [
        DivinationVariant(
          key: 'destiny',
          name: '终身命局',
          description: '以出生时间排终身奇门局，洞察命格大势与流年应期。',
        ),
        DivinationVariant(
          key: 'oracle',
          name: '问事时局',
          description: '按当下时刻（或指定时间）起局，用于单事吉凶决策与趋避。',
        ),
        DivinationVariant(
          key: 'career',
          name: '事业功名',
          description: '聚焦开门、值符与日干/年命落宫生克。',
        ),
        DivinationVariant(
          key: 'relation',
          name: '婚恋感情',
          description: '聚焦乙奇、庚金、六合与休门落宫格局。',
        ),
        DivinationVariant(
          key: 'wealth',
          name: '求财经营',
          description: '聚焦生门、戊仪与日时盘生克盈亏。',
        ),
      ];

  @override
  List<InputField> get inputs => const [
        InputField(
          key: 'birthdate',
          label: '日期 (终身局填生日 / 问事局留空取此刻)',
          hint: 'YYYY-MM-DD，问事时局可留空自动取当前时间',
          type: InputFieldType.date,
        ),
        InputField(
          key: 'birthtime',
          label: '时间 (HH:MM)',
          hint: '例: 14:30 (留空在问事局取此刻，终身局默认 12:00)',
          type: InputFieldType.text,
        ),
        InputField(
          key: 'birthplace',
          label: '地点 (可选 · 真太阳时)',
          hint: '例: 北京 / 香港 / 31.23,121.47',
          type: InputFieldType.location,
        ),
        InputField(
          key: 'gender',
          label: '性别 (可选)',
          hint: '男 / 女',
          type: InputFieldType.text,
        ),
      ];

  @override
  DivinationResult perform({
    required String variantKey,
    Map<String, String> inputs = const {},
  }) {
    final variantName = variants
        .firstWhere((v) => v.key == variantKey, orElse: () => variants.first)
        .name;
    final dateStr = (inputs['birthdate'] ?? '').trim();
    final timeStr = (inputs['birthtime'] ?? '').trim();
    final place = (inputs['birthplace'] ?? '').trim();
    final gender = (inputs['gender'] ?? '').trim();

    DateTime clock;
    bool usedCurrentTime = false;
    if (dateStr.isEmpty) {
      clock = DateTime.now();
      usedCurrentTime = true;
    } else {
      final dm = RegExp(r'^(\d{4})\D(\d{1,2})\D(\d{1,2})$').firstMatch(dateStr);
      if (dm == null) {
        throw ArgumentError('日期格式不对, 请用 YYYY-MM-DD');
      }
      final y = int.parse(dm.group(1)!);
      final mo = int.parse(dm.group(2)!);
      final d = int.parse(dm.group(3)!);
      int h = 12, m = 0;
      if (timeStr.isNotEmpty) {
        final tm = RegExp(r'^(\d{1,2})\D(\d{1,2})').firstMatch(timeStr);
        if (tm != null) {
          h = int.parse(tm.group(1)!);
          m = int.parse(tm.group(2)!);
        }
      }
      clock = DateTime(y, mo, d, h, m);
    }

    final correction = place.isNotEmpty
        ? correctFromInputs(
            year: clock.year,
            month: clock.month,
            day: clock.day,
            hour: clock.hour,
            minute: clock.minute,
            birthplace: place,
          )
        : SolarCorrection.skip(clock, '按所选时刻钟表时间起局');

    final chart = QiMenRuleEngine.buildChart(
      dateTime: correction.corrected,
      gender: gender,
      isDestinyChart: variantKey == 'destiny' || !usedCurrentTime,
      solarCorrection: correction,
      clockTime: clock,
      rawPlace: place,
    );

    final palaces = (chart['palaces'] as List).cast<Map<String, dynamic>>();
    final items = <DivinationItem>[
      for (final p in palaces)
        DivinationItem(
          position: p['palaceName'] as String,
          positionHint: '${p["direction"]} · 五行${p["element"]}',
          name: p['palaceNumber'] == 5
              ? '地盘${p["earthStem"]} (寄坤二)'
              : '${p["deity"]} · ${p["star"]} · ${p["door"]}',
          subtitle: p['palaceNumber'] == 5
              ? '中五宫寄坤二宫运行'
              : '天盘${p["heavenStem"]}${(p["heavenCarryStem"] as String).isNotEmpty ? "(寄${p["heavenCarryStem"]})" : ""} / 地盘${p["earthStem"]}',
          keywords: ((p['flags'] as List?) ?? const []).cast<String>(),
          extra: p,
        ),
    ];

    return DivinationResult(
      engineId: id,
      engineName: nameZh,
      variantKey: variantKey,
      variantName: variantName,
      items: items,
      extras: {
        ...chart,
        'birthdate': dateStr,
        'birthtime': timeStr,
        'birthplace': place,
        'gender': gender,
        'focus': variantName,
        'usedCurrentTime': usedCurrentTime,
      },
    );
  }

  @override
  String buildUserPrompt({
    required String question,
    required DivinationResult result,
  }) {
    final ex = result.extras;
    final palaces = (ex['palaces'] as List).cast<Map<String, dynamic>>();
    final buf = StringBuffer();
    buf.writeln('请基于以下精确排出的时家转盘奇门遁甲（拆补法）九宫盘进行专业解读。');
    buf.writeln();
    buf.writeln('起局时刻: ${ex["effectiveDateTime"]} (${ex["jieQi"]} · ${ex["yuanName"]} · ${ex["dunLabel"]})');
    buf.writeln('四柱干支: 年${ex["yearGz"]}  月${ex["monthGz"]}  日${ex["dayGz"]}  时${ex["hourGz"]}');
    buf.writeln('旬首: ${ex["xunShou"]}  ·  值符: ${ex["zhiFuStar"]}(落${ex["zhiFuPalace"]}宫)  ·  值使: ${ex["zhiShiDoor"]}(落${ex["zhiShiPalace"]}宫)');
    buf.writeln('时旬空: ${(ex["hourVoidBranches"] as List).join("")} (空宫:${(ex["hourVoidPalaces"] as List).join(",")})  ·  驿马宫: ${ex["horsePalace"]}宫');
    final globalFlags = (ex['globalPatterns'] as List).cast<String>();
    if (globalFlags.isNotEmpty) {
      buf.writeln('全局格局: ${globalFlags.join("；")}');
    }
    buf.writeln();
    buf.writeln('洛书九宫排盘:');
    for (final p in palaces) {
      if (p['palaceNumber'] == 5) {
        buf.writeln('  中五宫(土): 地盘${p["earthStem"]} (寄坤二宫随天芮同行)');
        continue;
      }
      final flags = (p['flags'] as List).cast<String>();
      final pat = (p['stemPattern'] as String?) ?? '';
      buf.writeln(
        '  ${p["palaceName"]}(${p["direction"]}/${p["element"]}): '
        '神=${p["deity"]} 星=${p["star"]} 门=${p["door"]} '
        '天盘=${p["heavenStem"]}${(p["heavenCarryStem"] as String).isNotEmpty ? "+${p["heavenCarryStem"]}" : ""} '
        '地盘=${p["earthStem"]}'
        '${pat.isNotEmpty ? " [$pat]" : ""}'
        '${flags.isNotEmpty ? " 标记:${flags.join(",")}" : ""}',
      );
    }
    buf.writeln();
    buf.writeln('关注方向: ${ex["focus"]}');
    if (question.trim().isNotEmpty) {
      buf.writeln('我的问题: ${question.trim()}');
    }
    return buf.toString();
  }

  @override
  String summarize(DivinationResult result) {
    final ex = result.extras;
    return '${ex["dunLabel"]} · ${ex["zhiFuStar"]}/${ex["zhiShiDoor"]} · ${ex["dayGz"]}日${ex["hourGz"]}时';
  }
}

class QiMenRuleEngine {
  /// 核心排盘算法: 时家转盘拆补法.
  static Map<String, dynamic> buildChart({
    required DateTime dateTime,
    String gender = '',
    bool isDestinyChart = true,
    SolarCorrection? solarCorrection,
    DateTime? clockTime,
    String rawPlace = '',
  }) {
    final solar = Solar.fromYmdHms(
      dateTime.year,
      dateTime.month,
      dateTime.day,
      dateTime.hour,
      dateTime.minute,
      0,
    );
    final lunar = solar.getLunar();
    final ec = lunar.getEightChar();

    final yearGz = ec.getYear();
    final monthGz = ec.getMonth();
    final dayGz = ec.getDay();
    final hourGz = ec.getTime();
    final hourGan = hourGz[0];
    final hourZhi = hourGz[1];

    // 1. 节气 + 拆补法三元定局
    final jieQi = _resolveCurrentJieQiName(solar, lunar);
    final jqInfo = _jieQiJuTable[jieQi] ?? const (true, [1, 7, 4]);
    final isYangDun = jqInfo.$1;
    final dayIdx = ganZhiIndex(dayGz);
    final fuTouIdx = dayIdx - (dayIdx % 5);
    final fuTouZhi = fuTouIdx % 12;
    final int yuanIdx;
    final String yuanName;
    if (fuTouZhi == 0 || fuTouZhi == 6 || fuTouZhi == 3 || fuTouZhi == 9) {
      yuanIdx = 0;
      yuanName = '上元';
    } else if (fuTouZhi == 2 ||
        fuTouZhi == 8 ||
        fuTouZhi == 5 ||
        fuTouZhi == 11) {
      yuanIdx = 1;
      yuanName = '中元';
    } else {
      yuanIdx = 2;
      yuanName = '下元';
    }
    final juNumber = jqInfo.$2[yuanIdx];
    final dunLabel = '${isYangDun ? "阳遁" : "阴遁"}$juNumber局';

    // 2. 地盘三奇六仪 (1..9 宫)
    final earthStemByPalace = <int, String>{};
    final earthPalaceByStem = <String, int>{};
    for (var k = 0; k < 9; k++) {
      final p = isYangDun
          ? ((juNumber - 1 + k) % 9) + 1
          : (((juNumber - 1 - k) % 9 + 9) % 9) + 1;
      final stem = _qiYiOrder[k];
      earthStemByPalace[p] = stem;
      earthPalaceByStem[stem] = p;
    }

    // 3. 时柱旬首 → 值符星 & 值使门
    final hourIdx = ganZhiIndex(hourGz);
    final xunShouIdx = hourIdx - (hourIdx % 10);
    final xunYi = _xunShouYi[xunShouIdx] ?? '戊';
    final xunLabel = _xunShouLabel[xunShouIdx] ?? '甲子戊';
    final xunPalace = earthPalaceByStem[xunYi] ?? 1;
    final zhiFuStar = _originStar[xunPalace]!;
    final zhiShiDoor = _originDoor[xunPalace]!;

    // 4. 转盘九星与天盘奇仪 (随时干; 甲隐于旬首六仪)
    final lookupHourStem = hourGan == '甲' ? xunYi : hourGan;
    final rawTargetStarPalace = earthPalaceByStem[lookupHourStem] ?? xunPalace;
    final targetStarPalace = rawTargetStarPalace == 5 ? 2 : rawTargetStarPalace;
    final fromStarPalace = xunPalace == 5 ? 2 : xunPalace;

    final starShift = (_outerRing.indexOf(targetStarPalace) -
            _outerRing.indexOf(fromStarPalace) +
            8) %
        8;

    final heavenStarByPalace = <int, String>{};
    final heavenStemByPalace = <int, String>{};
    final heavenCarryByPalace = <int, String>{}; // 天禽寄坤二随转带来的中五地盘干
    final centerEarthStem = earthStemByPalace[5]!;

    for (var i = 0; i < 8; i++) {
      final dst = _outerRing[i];
      final src = _outerRing[(i - starShift + 8) % 8];
      final starName = src == 2 ? '天芮(禽)' : _originStar[src]!;
      heavenStarByPalace[dst] = starName;
      heavenStemByPalace[dst] = earthStemByPalace[src]!;
      heavenCarryByPalace[dst] = src == 2 ? centerEarthStem : '';
    }

    // 5. 转盘八门 (值使门从 xunPalace 按阳顺阴逆飞九宫 steps 步, 落 5 寄 2, 再外圈环转)
    final steps = hourIdx % 10;
    final rawZhiShiPalace = isYangDun
        ? ((xunPalace - 1 + steps) % 9) + 1
        : (((xunPalace - 1 - steps) % 9 + 9) % 9) + 1;
    final targetDoorPalace = rawZhiShiPalace == 5 ? 2 : rawZhiShiPalace;
    final fromDoorPalace = xunPalace == 5 ? 2 : xunPalace;
    final doorShift = (_outerRing.indexOf(targetDoorPalace) -
            _outerRing.indexOf(fromDoorPalace) +
            8) %
        8;

    final doorByPalace = <int, String>{};
    for (var i = 0; i < 8; i++) {
      final dst = _outerRing[i];
      final src = _outerRing[(i - doorShift + 8) % 8];
      doorByPalace[dst] = _originDoor[src]!;
    }

    // 6. 转盘八神 (从值符落宫起, 阳顺阴逆)
    final deityByPalace = <int, String>{};
    final zhiFuRingIdx = _outerRing.indexOf(targetStarPalace);
    for (var k = 0; k < 8; k++) {
      final idx = isYangDun
          ? (zhiFuRingIdx + k) % 8
          : ((zhiFuRingIdx - k) % 8 + 8) % 8;
      deityByPalace[_outerRing[idx]] = _eightDeities[k];
    }

    // 7. 空亡与驿马
    final hourVoidBranches = xunKongOf(hourGz);
    final dayVoidBranches = xunKongOf(dayGz);
    final hourVoidPalaces = <int>[];
    final dayVoidPalaces = <int>[];
    for (final p in _outerRing) {
      final bs = _palaceBranches[p] ?? const [];
      if (bs.any(hourVoidBranches.contains)) hourVoidPalaces.add(p);
      if (bs.any(dayVoidBranches.contains)) dayVoidPalaces.add(p);
    }
    final horsePalace = _yiMaPalaceOfZhi(hourZhi);
    final horseBranch = _yiMaBranchOfZhi(hourZhi);
    final monthZhi = monthGz.length > 1 ? monthGz[1] : '子';
    final monthEl = _monthDominantElement(monthZhi);
    final monthCommandLabel = '$monthZhi月$monthEl旺';

    // 8. 全局伏吟 / 反吟判定
    final globalPatterns = <String>[];
    if (starShift == 0) {
      globalPatterns.add('星伏吟(主守旧迟缓、事多反复拖延)');
    } else if (starShift == 4) {
      globalPatterns.add('星反吟(主变动剧烈、先成后败或急速转折)');
    }
    if (doorShift == 0) {
      globalPatterns.add('门伏吟(主滞留不前、宜静守忌盲动)');
    } else if (doorShift == 4) {
      globalPatterns.add('门反吟(主事态反转、奔波折腾)');
    }

    // 9. 组装九宫详情 (按 1..9 宫序)
    final palaces = <Map<String, dynamic>>[];
    for (var p = 1; p <= 9; p++) {
      final el = qimenPalaceElement[p]!;
      if (p == 5) {
        palaces.add({
          'palaceNumber': 5,
          'palaceName': qimenPalaceNames[5],
          'direction': qimenPalaceDirection[5],
          'element': el,
          'deity': '',
          'star': '天禽(寄坤二)',
          'door': '',
          'heavenStem': '',
          'heavenCarryStem': '',
          'earthStem': earthStemByPalace[5]!,
          'stemPattern': '',
          'flags': const <String>[],
          'isZhiFu': false,
          'isZhiShi': false,
        });
        continue;
      }
      final hStem = heavenStemByPalace[p]!;
      final eStem = earthStemByPalace[p]!;
      final door = doorByPalace[p]!;
      final flags = <String>[];
      if (hourVoidPalaces.contains(p)) flags.add('时旬空');
      if (dayVoidPalaces.contains(p)) flags.add('日空');
      if (horsePalace == p) flags.add('驿马');
      if (_jiXingPalace[hStem] == p) flags.add('击刑($hStem)');
      if (_ruMuPalace[hStem] == p) flags.add('入墓($hStem)');
      final dEl = _doorElement[door] ?? '';
      if (_doesControl(dEl, el)) flags.add('门迫');
      if (_doesControl(el, dEl)) flags.add('宫迫');
      final doorPalaceRel = _fiveElementRelation(el, dEl);
      final doorState = el == dEl
          ? '比和(旺)'
          : (_fiveElementRelation(el, dEl).startsWith('相生')
              ? '宫生门(相·得扶)'
              : (_doesControl(el, dEl)
                  ? '门制(宫克门·受制)'
                  : (_doesControl(dEl, el) ? '门迫(门克宫·消耗)' : '门生宫(泄气)')));
      final seasonState = _seasonStateOf(monthEl, el);
      if (const ['乙', '丙', '丁'].contains(hStem) &&
          const ['开门', '休门', '生门'].contains(door)) {
        flags.add('三奇得吉门');
      }

      final pairKey = '$hStem+$eStem';
      final stemPattern = _stemPatterns[pairKey] ?? '';

      palaces.add({
        'palaceNumber': p,
        'palaceName': qimenPalaceNames[p],
        'trigram': _palaceTrigram[p],
        'direction': qimenPalaceDirection[p],
        'element': el,
        'seasonState': seasonState,
        'doorState': doorState,
        'doorPalaceRel': doorPalaceRel,
        'deity': deityByPalace[p]!,
        'star': heavenStarByPalace[p]!,
        'door': door,
        'heavenStem': hStem,
        'heavenCarryStem': heavenCarryByPalace[p]!,
        'earthStem': eStem,
        'stemPattern': stemPattern,
        'flags': flags,
        'isZhiFu': p == targetStarPalace,
        'isZhiShi': p == targetDoorPalace,
      });
    }

    final effStr =
        '${dateTime.year}-${dateTime.month.toString().padLeft(2, "0")}-'
        '${dateTime.day.toString().padLeft(2, "0")} '
        '${dateTime.hour.toString().padLeft(2, "0")}:'
        '${dateTime.minute.toString().padLeft(2, "0")}';

    final boundaryRisk = (solarCorrection != null && clockTime != null)
        ? checkHourBoundaryRisk(
            clockTime: clockTime,
            correction: solarCorrection,
            rawPlace: rawPlace,
          )
        : null;

    return {
      'effectiveDateTime': effStr,
      'isDestinyChart': isDestinyChart,
      'jieQi': jieQi,
      'yuanName': yuanName,
      'isYangDun': isYangDun,
      'juNumber': juNumber,
      'dunLabel': dunLabel,
      'yearGz': yearGz,
      'monthGz': monthGz,
      'dayGz': dayGz,
      'hourGz': hourGz,
      'dayGan': dayGz[0],
      'hourGan': hourGan,
      'yearGan': yearGz[0],
      'xunShou': xunLabel,
      'xunYi': xunYi,
      'zhiFuStar': zhiFuStar,
      'zhiFuPalace': targetStarPalace,
      'zhiShiDoor': zhiShiDoor,
      'zhiShiPalace': targetDoorPalace,
      'hourVoidBranches': hourVoidBranches,
      'hourVoidPalaces': hourVoidPalaces,
      'dayVoidBranches': dayVoidBranches,
      'dayVoidPalaces': dayVoidPalaces,
      'horsePalace': horsePalace,
      'horseBranch': horseBranch,
      'monthCommandLabel': monthCommandLabel,
      'monthElement': monthEl,
      'globalPatterns': globalPatterns,
      'palaces': palaces,
      'gender': gender,
      if (boundaryRisk != null) 'boundaryRisk': boundaryRisk.toJson(),
    };
  }

  static List<Map<String, dynamic>> _palaces(Map<String, dynamic> chart) =>
      ((chart['palaces'] as List?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

  static Map<String, dynamic>? palaceDetail(
    Map<String, dynamic> chart,
    int palaceNumber,
  ) {
    for (final p in _palaces(chart)) {
      if (p['palaceNumber'] == palaceNumber) return p;
    }
    return null;
  }

  /// 查找任意天干 (若为 '甲' 自动转旬首六仪) 在天盘与地盘的落宫.
  static Map<String, dynamic> locateStem(
    Map<String, dynamic> chart,
    String rawStem,
  ) {
    final stem = rawStem == '甲' ? ((chart['xunYi'] as String?) ?? '戊') : rawStem;
    Map<String, dynamic>? heavenHit;
    Map<String, dynamic>? earthHit;
    for (final p in _palaces(chart)) {
      if (p['palaceNumber'] == 5) {
        if (p['earthStem'] == stem) earthHit = p;
        continue;
      }
      if (p['heavenStem'] == stem || p['heavenCarryStem'] == stem) {
        heavenHit = p;
      }
      if (p['earthStem'] == stem) {
        earthHit = p;
      }
    }
    return {
      'requestedStem': rawStem,
      'effectiveStem': stem,
      'heavenPalace': heavenHit,
      'earthPalace': earthHit,
    };
  }

  /// 两宫五行生克比和关系.
  static Map<String, dynamic> palaceRelation(
    Map<String, dynamic> chart,
    int palaceA,
    int palaceB,
  ) {
    final a = palaceDetail(chart, palaceA);
    final b = palaceDetail(chart, palaceB);
    if (a == null || b == null) return {'error': '宫号无效(应为 1..9)'};
    final elA = a['element'] as String;
    final elB = b['element'] as String;
    return {
      'palaceA': '${a["palaceName"]}($elA)',
      'palaceB': '${b["palaceName"]}($elB)',
      'relation': _fiveElementRelation(elA, elB),
    };
  }

  /// 按主题自动选取奇门用神宫位并与命主(日干/年干)宫做生克评估.
  static Map<String, dynamic> analyzeYongShen(
    Map<String, dynamic> chart,
    String topic,
  ) {
    final palaces = _palaces(chart);
    final dayGan = (chart['dayGan'] as String?) ?? '戊';
    final yearGan = (chart['yearGan'] as String?) ?? '戊';
    final selfLoc = locateStem(chart, dayGan);
    final yearLoc = locateStem(chart, yearGan);
    final selfPalace = selfLoc['heavenPalace'] as Map<String, dynamic>?;

    Map<String, dynamic>? findByDoor(String door) {
      for (final p in palaces) {
        if (p['door'] == door) return p;
      }
      return null;
    }

    Map<String, dynamic>? findByDeity(String deity) {
      for (final p in palaces) {
        if (p['deity'] == deity) return p;
      }
      return null;
    }

    Map<String, dynamic>? findByStar(String starPrefix) {
      for (final p in palaces) {
        if ((p['star'] as String? ?? '').startsWith(starPrefix)) return p;
      }
      return null;
    }

    final yongShenList = <Map<String, dynamic>>[];
    void addYs(String label, Map<String, dynamic>? p) {
      if (p == null) return;
      final rel = selfPalace != null
          ? _fiveElementRelation(
              p['element'] as String,
              selfPalace['element'] as String,
            )
          : '未知';
      yongShenList.add({
        'role': label,
        'palaceNumber': p['palaceNumber'],
        'palaceName': p['palaceName'],
        'direction': p['direction'],
        'deity': p['deity'],
        'star': p['star'],
        'door': p['door'],
        'heavenStem': p['heavenStem'],
        'earthStem': p['earthStem'],
        'stemPattern': p['stemPattern'],
        'flags': p['flags'],
        'relationToSelf': '用神宫对日干宫: $rel',
      });
    }

    switch (topic) {
      case '婚姻':
        addYs('六合(媒妁/婚姻宫)', findByDeity('六合'));
        addYs('乙奇(女方/情感)', locateStem(chart, '乙')['heavenPalace'] as Map<String, dynamic>?);
        addYs('庚金(男方/配偶)', locateStem(chart, '庚')['heavenPalace'] as Map<String, dynamic>?);
        addYs('休门(家庭和合)', findByDoor('休门'));
      case '事业':
        addYs('开门(工作/事业)', findByDoor('开门'));
        addYs('值符(贵人/领导)', findByDeity('值符'));
        addYs('年命宫(根本)', yearLoc['heavenPalace'] as Map<String, dynamic>?);
      case '财运':
        addYs('生门(利润/产业)', findByDoor('生门'));
        addYs('戊仪(本金/资本)', locateStem(chart, '戊')['heavenPalace'] as Map<String, dynamic>?);
      case '健康':
      case '灾劫':
        addYs('天芮(病星/隐患)', findByStar('天芮'));
        addYs('天心(医药/解救)', findByStar('天心'));
        addYs('死门/伤门(病灾阻滞)', findByDoor('伤门') ?? findByDoor('死门'));
        addYs('白虎(血光/突发)', findByDeity('白虎'));
      case '学业':
        addYs('天辅(文昌/学府)', findByStar('天辅'));
        addYs('景门(考卷/成绩)', findByDoor('景门'));
        addYs('丁奇(文章/证件)', locateStem(chart, '丁')['heavenPalace'] as Map<String, dynamic>?);
      case '家庭':
      case '子女':
        addYs('年干(父母/长辈)', yearLoc['heavenPalace'] as Map<String, dynamic>?);
        addYs('时干(子女/晚辈)', locateStem(chart, (chart['hourGan'] as String?) ?? '戊')['heavenPalace'] as Map<String, dynamic>?);
        addYs('六合(家门聚合)', findByDeity('六合'));
      default:
        addYs('值符(大势)', findByDeity('值符'));
        addYs('值使门(执行)', palaceDetail(chart, (chart['zhiShiPalace'] as int?) ?? 1));
        addYs('开门(机遇)', findByDoor('开门'));
        addYs('生门(生机)', findByDoor('生门'));
    }

    return {
      'topic': topic,
      'selfDayGan': dayGan,
      'selfPalace': selfPalace == null
          ? null
          : {
              'palaceNumber': selfPalace['palaceNumber'],
              'palaceName': selfPalace['palaceName'],
              'deity': selfPalace['deity'],
              'star': selfPalace['star'],
              'door': selfPalace['door'],
              'stemPattern': selfPalace['stemPattern'],
              'flags': selfPalace['flags'],
            },
      'yongShen': yongShenList,
      'globalPatterns': chart['globalPatterns'],
    };
  }

  /// 分析任意目标年份的流年天干落入本命奇门盘的宫位象意.
  static Map<String, dynamic> analyzeTargetYear(
    Map<String, dynamic> chart,
    int targetYear,
  ) {
    final lnGz = Solar.fromYmd(targetYear, 6, 15)
        .getLunar()
        .getEightChar()
        .getYear();
    final lnGan = lnGz[0];
    final loc = locateStem(chart, lnGan);
    final hp = loc['heavenPalace'] as Map<String, dynamic>?;
    final selfPalace = locateStem(chart, (chart['dayGan'] as String?) ?? '戊')['heavenPalace']
        as Map<String, dynamic>?;

    final rel = (hp != null && selfPalace != null)
        ? _fiveElementRelation(
            hp['element'] as String,
            selfPalace['element'] as String,
          )
        : '未知';

    return {
      'year': targetYear,
      'liuNianGanZhi': lnGz,
      'effectiveStem': loc['effectiveStem'],
      'palace': hp == null
          ? null
          : {
              'palaceNumber': hp['palaceNumber'],
              'palaceName': hp['palaceName'],
              'direction': hp['direction'],
              'deity': hp['deity'],
              'star': hp['star'],
              'door': hp['door'],
              'heavenStem': hp['heavenStem'],
              'earthStem': hp['earthStem'],
              'stemPattern': hp['stemPattern'],
              'flags': hp['flags'],
            },
      'relationToSelf': rel,
    };
  }

  /// 对比多个候选年份的流年干落宫与用神共振程度.
  static Map<String, dynamic> compareCandidateYears(
    Map<String, dynamic> chart,
    List<int> years,
    String topic,
  ) {
    final uniqueYears = years.toSet().toList()..sort();
    final rows = <Map<String, dynamic>>[];

    for (final y in uniqueYears) {
      final info = analyzeTargetYear(chart, y);
      final p = info['palace'] as Map<String, dynamic>?;
      final flags = ((p?['flags'] as List?) ?? const []).cast<String>();
      final door = (p?['door'] as String?) ?? '';
      final deity = (p?['deity'] as String?) ?? '';
      final star = (p?['star'] as String?) ?? '';
      final pat = (p?['stemPattern'] as String?) ?? '';
      final rel = (info['relationToSelf'] as String?) ?? '';

      int score = 0;
      final reasons = <String>[];

      if (topic == '婚姻') {
        if (deity == '六合') {
          score += 4;
          reasons.add('流年干落六合宫(婚合之象)');
        }
        if (door == '休门' || door == '生门' || door == '开门') {
          score += 2;
          reasons.add('临吉门($door)');
        }
        if (p?['earthStem'] == '乙' || p?['earthStem'] == '庚') {
          score += 2;
          reasons.add('地盘逢乙/庚姻缘干');
        }
      } else if (topic == '健康' || topic == '灾劫' || topic == '家庭') {
        if (star.startsWith('天芮') || deity == '白虎' || deity == '腾蛇') {
          score += 3;
          reasons.add('流年落$deity/$star凶象宫');
        }
        if (door == '死门' || door == '伤门' || door == '惊门') {
          score += 3;
          reasons.add('临凶门($door)');
        }
        if (flags.any((f) => f.contains('击刑') || f.contains('入墓') || f.contains('门迫'))) {
          score += 3;
          reasons.add('宫内见${flags.join("/")}');
        }
        if (pat.contains('凶')) {
          score += 2;
          reasons.add(pat);
        }
      } else {
        if (const ['开门', '休门', '生门'].contains(door)) {
          score += 3;
          reasons.add('临三吉门($door)');
        }
        if (rel.contains('生') || rel.contains('比和')) {
          score += 2;
          reasons.add('流年宫与日干宫$rel');
        }
        if (pat.contains('吉')) {
          score += 2;
          reasons.add(pat);
        }
      }

      rows.add({
        ...info,
        'topicScore': score,
        'topicReasons': reasons,
      });
    }

    rows.sort((a, b) => (b['topicScore'] as int).compareTo(a['topicScore'] as int));
    return {
      'topic': topic,
      'rankedYears': rows,
      'topYear': rows.isNotEmpty ? rows.first['year'] : null,
    };
  }

  /// 宫位在当前月令下的旺相休囚死查询.
  static String palaceSeasonState(Map<String, dynamic> chart, int palaceNumber) {
    final monthEl = (chart['monthElement'] as String?) ??
        _monthDominantElement(
            ((chart['monthGz'] as String?) ?? '甲子').substring(1, 2));
    final el = qimenPalaceElement[palaceNumber] ?? '土';
    return _seasonStateOf(monthEl, el);
  }

  /// 1:1 复刻 Tianfu 奇门【查看全盘】: 盘面大势、伏吟反吟、月令旺相、空亡与驿马总览.
  static Map<String, dynamic> inspectFullChart(Map<String, dynamic> chart) {
    final globalPatterns =
        ((chart['globalPatterns'] as List?) ?? const []).cast<String>();
    final zhiFuNum = (chart['zhiFuPalace'] as int?) ?? 1;
    final zhiShiNum = (chart['zhiShiPalace'] as int?) ?? 1;
    return {
      'effectiveDateTime': chart['effectiveDateTime'],
      'pillars':
          '${chart['yearGz']} ${chart['monthGz']} ${chart['dayGz']} ${chart['hourGz']}',
      'dunLabel': chart['dunLabel'],
      'jieQiYuan': '${chart['jieQi']}·${chart['yuanName']}',
      'monthCommand': chart['monthCommandLabel'] ?? '',
      'zhiFu': '${chart['zhiFuStar']} 落 ${qimenPalaceNames[zhiFuNum]}',
      'zhiShi': '${chart['zhiShiDoor']} 落 ${qimenPalaceNames[zhiShiNum]}',
      'hasFuYinOrFanYin': globalPatterns.isNotEmpty,
      'globalPatterns': globalPatterns,
      'overallTone': globalPatterns.isEmpty
          ? '盘面整体平稳，无星门伏吟反吟硬阻碍，关键看用神宫与命主日干宫的生克细节'
          : '盘面见${globalPatterns.join('、')}，节奏明显偏滞或剧烈反转',
      'hourVoid': {
        'branches': chart['hourVoidBranches'],
        'palaces': ((chart['hourVoidPalaces'] as List?) ?? const [])
            .map((p) => qimenPalaceNames[p as int] ?? '$p宫')
            .toList(),
      },
      'dayVoid': {
        'branches': chart['dayVoidBranches'],
        'palaces': ((chart['dayVoidPalaces'] as List?) ?? const [])
            .map((p) => qimenPalaceNames[p as int] ?? '$p宫')
            .toList(),
      },
      'horse': {
        'branch': chart['horseBranch'] ?? _yiMaBranchOfZhi(((chart['hourGz'] as String?) ?? '甲子').substring(1, 2)),
        'palaceNumber': chart['horsePalace'],
        'palaceName': qimenPalaceNames[(chart['horsePalace'] as int?) ?? 4],
      },
    };
  }

  /// 1:1 复刻 Tianfu 奇门【决策用神选取 + 宫位拆解 + 日干对照】.
  static Map<String, dynamic> analyzeDecisionPalaces(
    Map<String, dynamic> chart,
    String question,
  ) {
    final q = question.trim();
    final palaces = _palaces(chart);
    final dayGan = (chart['dayGan'] as String?) ?? '戊';
    final hourGan = (chart['hourGan'] as String?) ?? '戊';
    final selfPalace =
        locateStem(chart, dayGan)['heavenPalace'] as Map<String, dynamic>?;

    Map<String, dynamic>? findByDoor(String door) {
      for (final p in palaces) {
        if (p['door'] == door) return p;
      }
      return null;
    }

    Map<String, dynamic>? findByDeity(String deity) {
      for (final p in palaces) {
        if (p['deity'] == deity) return p;
      }
      return null;
    }

    Map<String, dynamic>? findByStar(String starPrefix) {
      for (final p in palaces) {
        if ((p['star'] as String? ?? '').startsWith(starPrefix)) return p;
      }
      return null;
    }

    String matterLabel;
    String matterUseGodName;
    String strategyNote;
    Map<String, dynamic>? useGodPalace;

    if (RegExp(r'(休假|请假|年假|调休|休息|放假|度假|歇一歇|喘口气|躺平)').hasMatch(q)) {
      matterLabel = '休假/暂停恢复';
      matterUseGodName = '休门';
      useGodPalace = findByDoor('休门');
      strategyNote =
          '休假/休息直接取休门（主休息、恢复、暂停、调整），命主本人取日干$dayGan，通过日干宫与休门宫生克判断能否顺畅进入休息状态。';
    } else if (RegExp(r'(工作|跳槽|辞职|面试|入职|升职|加薪|岗位|项目|上班|谈薪|找工作)').hasMatch(q)) {
      matterLabel = '工作/职场决策';
      matterUseGodName = '开门';
      useGodPalace = findByDoor('开门');
      strategyNote =
          '工作、求职与职场推进取开门为用神，命主本人取日干$dayGan，比对日干宫与开门宫生克看自身动力与外部机会是否契合。';
    } else if (RegExp(r'(赚钱|投资|理财|买房|买车|生意|盈利|副业|股票|基金|开店|求财|报价)').hasMatch(q)) {
      matterLabel = '求财/交易决策';
      matterUseGodName = '生门';
      useGodPalace = findByDoor('生门');
      strategyNote =
          '求财、投资与置业取生门为利润与结果用神，命主本人取日干$dayGan，结合生门落宫旺衰与甲子戊本金情况判断盈亏节奏。';
    } else if (RegExp(r'(签约|合同|考试|答辩|汇报|方案|审批|证照|发稿|申诉|申请)').hasMatch(q)) {
      matterLabel = '文书/考核/签约';
      matterUseGodName = '景门';
      useGodPalace = findByDoor('景门');
      strategyNote =
          '文书、合同、考核与方案呈现取景门（兼参丁奇）为用神，命主取日干$dayGan，看流程是否畅通或暗藏卡顿。';
    } else if (RegExp(r'(感情|表白|见面|约会|复合|结婚|相亲|合作|合伙|谈判|谈合作)').hasMatch(q)) {
      matterLabel = '情感/人际合作';
      matterUseGodName = '六合';
      useGodPalace = findByDeity('六合');
      strategyNote =
          '情感、约见与合作事务取六合为关系用神，命主取日干$dayGan，看双方关系是相互滋养还是彼此拉扯。';
    } else if (RegExp(r'(看病|体检|健康|手术|吃药|治疗|失眠|不舒服)').hasMatch(q)) {
      matterLabel = '健康/诊治';
      matterUseGodName = '天心';
      useGodPalace = findByStar('天心');
      strategyNote =
          '健康调理取天心（医药调理）与天芮（症结）为用神，命主取日干$dayGan，评估身体承压与调理时机。';
    } else if (RegExp(r'(出行|出差|旅游|搬家|出门|去不去|动身|自驾)').hasMatch(q)) {
      matterLabel = '出行/变动决策';
      matterUseGodName = '景门';
      useGodPalace = findByDoor('景门') ??
          palaceDetail(chart, (chart['horsePalace'] as int?) ?? 4);
      strategyNote =
          '出行与迁移取景门（道路行程）兼看驿马宫，命主取日干$dayGan，评估行程阻力与动身节点。';
    } else {
      matterLabel = '当前所问之事';
      matterUseGodName = '时干$hourGan';
      useGodPalace =
          locateStem(chart, hourGan)['heavenPalace'] as Map<String, dynamic>? ??
              palaceDetail(chart, (chart['zhiShiPalace'] as int?) ?? 1);
      strategyNote =
          '常规决策以时干$hourGan落宫代表所问之事、日干$dayGan落宫代表命主本人，对照两宫生克判断落地顺逆。';
    }

    Map<String, dynamic>? enrichPalace(Map<String, dynamic>? p) {
      if (p == null) return null;
      final star = (p['star'] as String?) ?? '';
      final door = (p['door'] as String?) ?? '';
      final deity = (p['deity'] as String?) ?? '';
      final pName = (p['palaceName'] as String?) ?? '';
      return {
        ...p,
        'deityMeaning': _deityMeaning[deity] ?? '',
        'starMeaning': _starMeaning[star] ?? '',
        'doorMeaning': _doorMeaning[door] ?? '',
        'palaceXiangYi': _palaceXiangYi[pName] ?? '',
      };
    }

    final enrichedUseGod = enrichPalace(useGodPalace);
    final enrichedSelf = enrichPalace(selfPalace);

    String relationSummary = '两宫关系未知';
    String relationDynamics = '';
    if (selfPalace != null && useGodPalace != null) {
      final selfEl = selfPalace['element'] as String;
      final ugEl = useGodPalace['element'] as String;
      final rel = _fiveElementRelation(selfEl, ugEl);
      relationSummary =
          '日干$dayGan(${selfPalace['palaceName']}/$selfEl) 对 $matterUseGodName(${useGodPalace['palaceName']}/$ugEl)：$rel';
      if (selfPalace['palaceNumber'] == useGodPalace['palaceNumber']) {
        relationDynamics = '日干与用神同宫：人随事合、条件就在眼前，成败重在本宫门星格局本身';
      } else if (rel.startsWith('相克')) {
        relationDynamics =
            '命主日干宫克用神宫：最大阻力往往不在外部禁止，而是命主主观纠结、自我设限或想掌控过多；克亦主“主动”，只要自己松手拍板便可推动落地';
      } else if (rel.startsWith('受克')) {
        relationDynamics =
            '用神宫克命主日干宫：外部流程、规则或现实条件阻力较明显，不宜硬闯，宜借沟通缓冲或等应期转化';
      } else if (rel.startsWith('相生')) {
        relationDynamics = '命主日干宫生用神宫：命主主动投入精力去促成此事，付出多但推进意愿清晰';
      } else if (rel.startsWith('受生')) {
        relationDynamics = '用神宫生命主日干宫：此事对命主形成滋养与助力，顺水推舟即可受惠';
      } else {
        relationDynamics = '日干宫与用神宫比和：人、事气场一致，条件匹配度较高，平稳推进即可';
      }
    }

    return {
      'matterLabel': matterLabel,
      'useGodName': matterUseGodName,
      'useGodStrategy': strategyNote,
      'useGodPalace': enrichedUseGod,
      'selfDayGan': dayGan,
      'selfPalace': enrichedSelf,
      'comparison': {
        'relationSummary': relationSummary,
        'dynamics': relationDynamics,
      },
    };
  }

  /// 1:1 复刻 Tianfu 奇门【定数工具】: 根据值使门落宫、内外盘与月令旺衰推算参考数值区间.
  static Map<String, dynamic> estimateQuantity(
    Map<String, dynamic> chart, {
    String question = '',
  }) {
    final isYang = chart['isYangDun'] == true;
    final zsNum = (chart['zhiShiPalace'] as int?) ?? 1;
    final effPalace = zsNum == 5 ? 2 : zsNum;
    final isInner = isYang
        ? const {1, 8, 3, 4}.contains(effPalace)
        : const {9, 2, 7, 6}.contains(effPalace);
    final season = palaceSeasonState(chart, effPalace);
    final isStrong = season == '旺' || season == '相';

    // 结合值使宫洛书数、内外盘与旺衰给精简稳健参考数 (避免夸大)
    final List<int> refNumbers;
    final String ruleNote;
    if (isInner && !isStrong) {
      refNumbers = const [2, 3];
      ruleNote = '内盘且落宫休囚，取小数，倾向偏短/偏小区间（2~3）';
    } else if (isInner && isStrong) {
      refNumbers = const [3, 4];
      ruleNote = '内盘且落宫旺相，取中数，倾向适中区间（3~4）';
    } else if (!isInner && !isStrong) {
      refNumbers = const [2, 3];
      ruleNote = '外盘但落宫休囚，先取偏保守的 2~3（或遇阻拉长至半周以上）';
    } else {
      refNumbers = const [4, 5];
      ruleNote = '外盘且落宫旺相，取中大数（4~5）';
    }

    return {
      'zhiShiDoor': chart['zhiShiDoor'],
      'zhiShiPalaceNumber': effPalace,
      'zhiShiPalaceName': qimenPalaceNames[effPalace],
      'diskPosition': isInner ? '内盘' : '外盘',
      'seasonState': season,
      'isStrong': isStrong,
      'referenceNumbers': refNumbers,
      'tendency': isStrong ? '中大数/偏充裕' : '小数/偏短偏保守',
      'ruleNote': ruleNote,
    };
  }

  /// 1:1 复刻 Tianfu 奇门【定应期工具 + 查询时段应期范围】:
  /// 精确逐日扫描时间窗口内的马星逢冲、时空填实、日空填实与冲动用神/日干宫节点.
  static Map<String, dynamic> estimateTimingAndScanWindow(
    Map<String, dynamic> chart, {
    required DateTime referenceTime,
    String question = '',
  }) {
    final q = question.trim();
    final isYang = chart['isYangDun'] == true;
    final zsNum = (chart['zhiShiPalace'] as int?) ?? 1;
    final effPalace = zsNum == 5 ? 2 : zsNum;
    final isInner = isYang
        ? const {1, 8, 3, 4}.contains(effPalace)
        : const {9, 2, 7, 6}.contains(effPalace);
    final season = palaceSeasonState(chart, effPalace);
    final isStrong = season == '旺' || season == '相';

    // 1. 盘面自然应期参考数 (不强行限制在用户窗口内，供模型对比自然节奏 vs 用户限定窗口)
    final naturalDays = isInner
        ? (isStrong ? const [1, 3] : const [2, 4])
        : (isStrong ? const [5, 7] : const [8, 10]);
    final naturalDates = [
      for (final d in naturalDays)
        _fmtDateWithWeekday(referenceTime.add(Duration(days: d))),
    ];

    // 2. 确定用户限定扫描窗口
    final DateTime startDay;
    final int scanDays;
    final String windowLabel;
    if (RegExp(r'(这周|本周|这一周|本星期|这星期)').hasMatch(q)) {
      startDay = DateTime(referenceTime.year, referenceTime.month, referenceTime.day);
      final daysToSunday = (7 - startDay.weekday) + 1; // 含今天至本周日
      scanDays = daysToSunday.clamp(2, 7);
      windowLabel = '本周内（${_fmtDateWithWeekday(startDay)} 至 ${_fmtDateWithWeekday(startDay.add(Duration(days: scanDays - 1)))}）';
    } else if (RegExp(r'(下周|下星期)').hasMatch(q)) {
      final daysToNextMon = 8 - referenceTime.weekday;
      startDay = DateTime(referenceTime.year, referenceTime.month, referenceTime.day)
          .add(Duration(days: daysToNextMon));
      scanDays = 7;
      windowLabel = '下周内（${_fmtDateWithWeekday(startDay)} 至 ${_fmtDateWithWeekday(startDay.add(const Duration(days: 6)))}）';
    } else if (RegExp(r'(今天|今日|明天|明日|后天|这两天|最近两天)').hasMatch(q)) {
      startDay = DateTime(referenceTime.year, referenceTime.month, referenceTime.day);
      scanDays = 4;
      windowLabel = '近 4 日内';
    } else {
      startDay = DateTime(referenceTime.year, referenceTime.month, referenceTime.day);
      scanDays = 10;
      windowLabel = '未来 10 日内';
    }

    // 3. 收集盘面关键触发地支: 马星支、时旬空支、日空支、用神宫支、日干宫支
    final hourVoidBranches =
        ((chart['hourVoidBranches'] as List?) ?? const []).cast<String>();
    final dayVoidBranches =
        ((chart['dayVoidBranches'] as List?) ?? const []).cast<String>();
    final horseBranch = (chart['horseBranch'] as String?) ??
        _yiMaBranchOfZhi(((chart['hourGz'] as String?) ?? '甲子').substring(1, 2));
    final horseClashBranch = _zhiChongMap[horseBranch] ?? '';

    final decision = analyzeDecisionPalaces(chart, q);
    final useGodNum =
        (decision['useGodPalace'] as Map?)?['palaceNumber'] as int?;
    final selfNum = (decision['selfPalace'] as Map?)?['palaceNumber'] as int?;
    final useGodBranches =
        useGodNum != null ? (_palaceBranches[useGodNum] ?? const <String>[]) : const <String>[];
    final selfBranches =
        selfNum != null ? (_palaceBranches[selfNum] ?? const <String>[]) : const <String>[];

    final dailyScan = <Map<String, dynamic>>[];
    final hits = <Map<String, dynamic>>[];

    for (var offset = 0; offset < scanDays; offset++) {
      final dt = startDay.add(Duration(days: offset));
      final dayGz = Solar.fromYmd(dt.year, dt.month, dt.day)
          .getLunar()
          .getEightChar()
          .getDay();
      final zhi = dayGz.length > 1 ? dayGz[1] : '';
      final triggers = <String>[];
      int priority = 0;

      if (hourVoidBranches.contains(zhi)) {
        triggers.add('时空填实（能量填实、事态稳步落地）');
        priority += 5;
      }
      if (dayVoidBranches.contains(zhi)) {
        triggers.add('日空填实（心里安定、落地确定）');
        priority += 4;
      }
      if (zhi == horseClashBranch) {
        triggers.add('马星逢冲（马星在$horseBranch、$zhi冲$horseBranch：外力打破僵局、突然促成）');
        priority += 4;
      } else if (zhi == horseBranch) {
        triggers.add('临驿马日（动意萌生、启动节奏）');
        priority += 2;
      }
      if (useGodBranches.any((b) => _zhiChongMap[b] == zhi)) {
        triggers.add('冲动用神宫（触发事项节点）');
        priority += 2;
      }
      if (useGodBranches.contains(zhi)) {
        triggers.add('填实用神宫（事项自然到位）');
        priority += 2;
      }
      if (selfBranches.any((b) => _zhiChongMap[b] == zhi)) {
        triggers.add('冲动日干宫（打破自身观望纠结）');
        priority += 2;
      }

      final row = {
        'date': _fmtDate(dt),
        'weekday': _weekdayZh(dt.weekday),
        'dayGanZhi': dayGz,
        'offsetDays': offset,
        'triggers': triggers,
        'priority': priority,
      };
      dailyScan.add(row);
      if (triggers.isNotEmpty) {
        hits.add(row);
      }
    }

    return {
      'referenceDate': _fmtDateWithWeekday(referenceTime),
      'windowLabel': windowLabel,
      'zhiShiDoor': chart['zhiShiDoor'],
      'zhiShiPalaceName': qimenPalaceNames[effPalace],
      'diskPosition': isInner ? '内盘' : '外盘',
      'seasonState': season,
      'naturalTimingDays': naturalDays,
      'naturalTimingDates': naturalDates,
      'timingPriorityNote':
          '应期优先级：填实（时空/日空填实）能量最稳定、结果最确定；逢冲（马星逢冲/冲动用神）属于外力打破僵局，偏突然但能立刻破冰。',
      'hitDays': hits,
      'dailyScan': dailyScan,
    };
  }

  static String _fmtDate(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  static String _weekdayZh(int wd) => const {
        1: '周一',
        2: '周二',
        3: '周三',
        4: '周四',
        5: '周五',
        6: '周六',
        7: '周日',
      }[wd] ??
      '';

  static String _fmtDateWithWeekday(DateTime dt) =>
      '${dt.month}月${dt.day}日(${_weekdayZh(dt.weekday)})';
}
