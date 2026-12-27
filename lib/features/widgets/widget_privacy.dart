/// 桌面与锁屏小组件隐私策略：开启应用锁时隐藏订阅名称与具体金额。
class WidgetPrivacyPolicy {
  const WidgetPrivacyPolicy({this.hideSensitiveDetails = false});

  final bool hideSensitiveDetails;

  String maskName(String raw) => hideSensitiveDetails ? '已锁定订阅' : raw;
  String maskAmount(String raw) =>
      hideSensitiveDetails ? (raw.isEmpty ? '' : '***') : raw;
}
