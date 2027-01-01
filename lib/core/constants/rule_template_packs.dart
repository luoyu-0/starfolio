import 'system_categories.dart';

/// 单条灵感规则模板（仅在用户主动选择规则包时按需创建，绝不自动预置入库）。
class RuleTemplateItem {
  const RuleTemplateItem({
    required this.name,
    required this.description,
    this.negativeHint = '',
    required this.colorValue,
  });

  final String name;
  final String description;
  final String negativeHint;
  final int colorValue;

  String get defaultTargetFolder => '${AppDefaults.defaultTargetFolderRoot}/$name';
}

/// 一键可选的灵感规则包。
class RuleTemplatePack {
  const RuleTemplatePack({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.audienceHint,
    required this.rules,
  });

  final String id;
  final String title;
  final String subtitle;
  final String audienceHint;
  final List<RuleTemplateItem> rules;
}

/// 内置 3 套可选灵感规则包（严格遵守零硬编码预置红线：仅在用户手动点击后才批量创建）。
abstract final class RuleTemplatePacks {
  static const String dailyId = 'daily';
  static const String acgMemeId = 'acg_meme';
  static const String studyOfficeId = 'study_office';

  static const List<RuleTemplatePack> all = [
    RuleTemplatePack(
      id: dailyId,
      title: '通用日常包',
      subtitle: '覆盖美食、风景、宠物、票据与日常随拍，适合大多数人的主力相册',
      audienceHint: '新手推荐 · 5 条规则',
      rules: [
        RuleTemplateItem(
          name: '美食探店',
          description: '餐桌食物、饮品、咖啡甜点、外卖摆盘或餐厅打卡照片',
          negativeHint: '纯外卖订单截图或支付账单不归入此类',
          colorValue: 0xFFEA580C,
        ),
        RuleTemplateItem(
          name: '旅行风景',
          description: '自然风光、海边、山川、日落、城市地标、建筑与夜景摄影',
          negativeHint: '地图导航截图或纯室内文档不归入此类',
          colorValue: 0xFF0EA5E9,
        ),
        RuleTemplateItem(
          name: '宠物萌宠',
          description: '猫咪、狗狗等宠物的日常拍照、特写或玩耍瞬间',
          negativeHint: '带大段文字的宠物表情包归入表情包而非此类',
          colorValue: 0xFFD97706,
        ),
        RuleTemplateItem(
          name: '账单票据',
          description: '电子发票、购物小票、火车票、机票、快递单号与订单支付凭证截图',
          negativeHint: '纯商品宣传图不归入此类',
          colorValue: 0xFF16A34A,
        ),
        RuleTemplateItem(
          name: '生活随拍',
          description: '聚会合影、日常记录、家居小物、自拍与街头随手拍',
          negativeHint: '纯文字截图或二次元插画不归入此类',
          colorValue: 0xFF3B5BFF,
        ),
      ],
    ),
    RuleTemplatePack(
      id: acgMemeId,
      title: '二次元与表情包',
      subtitle: '区分动漫插画、斗图表情包、游戏截图与周边谷子返图',
      audienceHint: '同好常用 · 4 条规则',
      rules: [
        RuleTemplateItem(
          name: '二次元插画',
          description: '动漫角色立绘、同人二创、游戏 CG、轻小说插图与高清二次元壁纸',
          negativeHint: '带大段搞笑配字的斗图表情包不归入此类',
          colorValue: 0xFF7C3AED,
        ),
        RuleTemplateItem(
          name: '搞笑表情包',
          description: '熊猫头、萌宠配字、动漫截图配梗字、聊天斗图与趣味段子图',
          negativeHint: '无配字的高清角色插画或纯风景壁纸不归入此类',
          colorValue: 0xFFDB2777,
        ),
        RuleTemplateItem(
          name: '游戏截图',
          description: '手游抽卡记录、战绩结算、角色面板、剧情对话与游戏内实机截图',
          negativeHint: '纯官宣无 UI 高清插画优先归入二次元插画',
          colorValue: 0xFF6366F1,
        ),
        RuleTemplateItem(
          name: '周边谷子',
          description: '手办、吧唧徽章、亚克力立牌、实体漫画、痛包与线下漫展实拍返图',
          negativeHint: '纯线上电商截图不归入此类',
          colorValue: 0xFFE11D48,
        ),
      ],
    ),
    RuleTemplatePack(
      id: studyOfficeId,
      title: '学习办公包',
      subtitle: '高效整理板书 PPT、干货截图、文档凭证与图表代码',
      audienceHint: '效率整理 · 4 条规则',
      rules: [
        RuleTemplateItem(
          name: '课堂与板书',
          description: '教室黑板板书、PPT 投影翻拍、手写笔记本、错题本与教材书页照片',
          negativeHint: '纯聊天软件对话截图不归入此类',
          colorValue: 0xFF0D9488,
        ),
        RuleTemplateItem(
          name: '文档与截图',
          description: '网页干货长图、软件界面截图、思维导图、待办清单与重要聊天备忘截图',
          negativeHint: '游戏结算界面或纯搞笑表情包不归入此类',
          colorValue: 0xFF3B5BFF,
        ),
        RuleTemplateItem(
          name: '凭证与单据',
          description: '报销单据、会议日程、活动门票、非敏感合同页与工作留存凭证',
          negativeHint: '含身份证号或银行卡号的隐私图由隐私规则拦截，不归入此类',
          colorValue: 0xFF16A34A,
        ),
        RuleTemplateItem(
          name: '图表与代码',
          description: '数据报表、统计图表、系统架构图、终端日志与代码片段截图',
          negativeHint: '普通生活照片不归入此类',
          colorValue: 0xFF6366F1,
        ),
      ],
    ),
  ];

  static RuleTemplatePack? byId(String id) {
    for (final pack in all) {
      if (pack.id == id) return pack;
    }
    return null;
  }
}
