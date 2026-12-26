class ReminderRule {
  const ReminderRule({
    required this.id,
    required this.type,
    required this.value,
    required this.unit,
    this.matchMode,
    this.repeatInWindow,
    this.repeatInterval,
    this.repeatUntil = 'renewed',
    this.isEnabled = true,
    this.createdAt,
    this.acknowledgedAt,
  });

  final String id;
  final String type; // 'before_expiry' | 'on_expiry' | 'after_expiry'
  final int value;
  final String unit; // 'days' | 'hours'
  final String? matchMode; // 'range' | 'exact'
  final String? repeatInWindow; // 'once' | 'every_hour' | null
  final int? repeatInterval;
  final String repeatUntil; // 'renewed' | 'acknowledged' | 'never'
  final bool isEnabled;
  final String? createdAt;
  final String? acknowledgedAt;

  factory ReminderRule.fromJson(Map<String, dynamic> json) {
    return ReminderRule(
      id: json['id'] as String? ?? '',
      type: json['type'] as String? ?? 'before_expiry',
      value: (json['value'] as num?)?.toInt() ?? 0,
      unit: json['unit'] as String? ?? 'days',
      matchMode: json['matchMode'] as String?,
      repeatInWindow: json['repeatInWindow'] as String?,
      repeatInterval: (json['repeatInterval'] as num?)?.toInt(),
      repeatUntil: json['repeatUntil'] as String? ?? 'renewed',
      isEnabled: json['isEnabled'] != false,
      createdAt: json['createdAt'] as String?,
      acknowledgedAt: json['acknowledgedAt'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        if (id.isNotEmpty) 'id': id,
        'type': type,
        'value': value,
        'unit': unit,
        if (matchMode != null) 'matchMode': matchMode,
        if (repeatInWindow != null) 'repeatInWindow': repeatInWindow,
        'repeatInterval': repeatInterval,
        'repeatUntil': repeatUntil,
        'isEnabled': isEnabled,
        if (createdAt != null) 'createdAt': createdAt,
        if (acknowledgedAt != null) 'acknowledgedAt': acknowledgedAt,
      };
}

class ReminderRuleTemplate {
  const ReminderRuleTemplate({
    required this.id,
    required this.name,
    required this.rules,
  });

  final String id;
  final String name;
  final List<ReminderRule> rules;

  factory ReminderRuleTemplate.fromJson(Map<String, dynamic> json) {
    final rawRules = json['rules'];
    final rules = rawRules is List
        ? rawRules
            .whereType<Map>()
            .map((e) => ReminderRule.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <ReminderRule>[];
    return ReminderRuleTemplate(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      rules: rules,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'rules': rules.map((r) => r.toJson()).toList(),
      };
}
