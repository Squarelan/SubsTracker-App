import 'dart:convert';

import 'package:material_ui/material_ui.dart';

/// 冻结的订阅图标契约 v1（与 `contracts/subscription-icons/v1/icon-catalog.v1.json` 严格一致）。
const int kSubscriptionIconContractVersion = 1;
const int kSubscriptionIconMaxScalars = 16;
const int kSubscriptionIconMaxUtf8Bytes = 64;

const String kSubscriptionIconFallbackSymbol = 'card';
const String kSubscriptionIconFallbackColor = 'gray';

class SubscriptionIconColorSpec {
  const SubscriptionIconColorSpec({
    required this.id,
    required this.label,
    required this.legacyIndex,
    required this.light,
    required this.dark,
  });

  final String id;
  final String label;
  final int legacyIndex;
  final Color light;
  final Color dark;

  Color resolve(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;
}

class SubscriptionIconSymbolSpec {
  const SubscriptionIconSymbolSpec({
    required this.id,
    required this.label,
    required this.group,
    required this.iconData,
  });

  final String id;
  final String label;
  final String group;
  final IconData iconData;
}

class SubscriptionIconRuleSpec {
  const SubscriptionIconRuleSpec({
    required this.id,
    required this.color,
    required this.tokens,
  });

  final String id;
  final String color;
  final List<String> tokens;
}

const Map<String, String> kSubscriptionIconGroupLabels = {
  'media': '影音娱乐',
  'network': '网络与云',
  'work': '工作开发',
  'learning': '阅读学习',
  'communication': '通讯安全',
  'life': '生活出行',
};

const List<SubscriptionIconColorSpec> kSubscriptionIconColors = [
  SubscriptionIconColorSpec(
    id: 'blue',
    label: '蓝',
    legacyIndex: 0,
    light: Color(0xFF1867CE),
    dark: Color(0xFF296EB4),
  ),
  SubscriptionIconColorSpec(
    id: 'indigo',
    label: '靛',
    legacyIndex: 1,
    light: Color(0xFF494BC2),
    dark: Color(0xFF595AC4),
  ),
  SubscriptionIconColorSpec(
    id: 'purple',
    label: '紫',
    legacyIndex: 2,
    light: Color(0xFF8339BB),
    dark: Color(0xFF8942B9),
  ),
  SubscriptionIconColorSpec(
    id: 'pink',
    label: '粉',
    legacyIndex: 3,
    light: Color(0xFFBF2676),
    dark: Color(0xFFC13677),
  ),
  SubscriptionIconColorSpec(
    id: 'red',
    label: '红',
    legacyIndex: 4,
    light: Color(0xFFC83335),
    dark: Color(0xFFD33E43),
  ),
  SubscriptionIconColorSpec(
    id: 'orange',
    label: '橙',
    legacyIndex: 5,
    light: Color(0xFFB55400),
    dark: Color(0xFFBB5905),
  ),
  SubscriptionIconColorSpec(
    id: 'green',
    label: '绿',
    legacyIndex: 6,
    light: Color(0xFF147D4A),
    dark: Color(0xFF198557),
  ),
  SubscriptionIconColorSpec(
    id: 'teal',
    label: '青',
    legacyIndex: 7,
    light: Color(0xFF007978),
    dark: Color(0xFF0A8181),
  ),
  SubscriptionIconColorSpec(
    id: 'gray',
    label: '灰',
    legacyIndex: 8,
    light: Color(0xFF616873),
    dark: Color(0xFF686E77),
  ),
  SubscriptionIconColorSpec(
    id: 'black',
    label: '黑',
    legacyIndex: 9,
    light: Color(0xFF1C1C1E),
    dark: Color(0xFF37373C),
  ),
];

const List<SubscriptionIconSymbolSpec> kSubscriptionIconSymbols = [
  // media
  SubscriptionIconSymbolSpec(id: 'play', label: '播放', group: 'media', iconData: Icons.play_arrow_rounded),
  SubscriptionIconSymbolSpec(id: 'television', label: '电视', group: 'media', iconData: Icons.tv_rounded),
  SubscriptionIconSymbolSpec(id: 'film', label: '电影', group: 'media', iconData: Icons.movie_rounded),
  SubscriptionIconSymbolSpec(id: 'headphones', label: '耳机', group: 'media', iconData: Icons.headphones_rounded),
  SubscriptionIconSymbolSpec(id: 'music', label: '音乐', group: 'media', iconData: Icons.music_note_rounded),
  SubscriptionIconSymbolSpec(id: 'game', label: '游戏', group: 'media', iconData: Icons.sports_esports_rounded),
  // network
  SubscriptionIconSymbolSpec(id: 'cloud', label: '云存储', group: 'network', iconData: Icons.cloud_rounded),
  SubscriptionIconSymbolSpec(id: 'globe', label: '域名', group: 'network', iconData: Icons.public_rounded),
  SubscriptionIconSymbolSpec(id: 'server', label: '服务器', group: 'network', iconData: Icons.dns_rounded),
  SubscriptionIconSymbolSpec(id: 'drive', label: '硬盘', group: 'network', iconData: Icons.storage_rounded),
  SubscriptionIconSymbolSpec(id: 'wifi', label: '无线网络', group: 'network', iconData: Icons.wifi_rounded),
  SubscriptionIconSymbolSpec(id: 'network', label: '网络', group: 'network', iconData: Icons.hub_rounded),
  // work
  SubscriptionIconSymbolSpec(id: 'work', label: '工作', group: 'work', iconData: Icons.work_rounded),
  SubscriptionIconSymbolSpec(id: 'code', label: '开发', group: 'work', iconData: Icons.code_rounded),
  SubscriptionIconSymbolSpec(id: 'sparkles', label: '人工智能', group: 'work', iconData: Icons.auto_awesome_rounded),
  SubscriptionIconSymbolSpec(id: 'chip', label: '芯片', group: 'work', iconData: Icons.memory_rounded),
  SubscriptionIconSymbolSpec(id: 'terminal', label: '终端', group: 'work', iconData: Icons.terminal_rounded),
  SubscriptionIconSymbolSpec(id: 'grid', label: '工具', group: 'work', iconData: Icons.grid_view_rounded),
  // learning
  SubscriptionIconSymbolSpec(id: 'book', label: '阅读', group: 'learning', iconData: Icons.menu_book_rounded),
  SubscriptionIconSymbolSpec(id: 'study', label: '学习', group: 'learning', iconData: Icons.school_rounded),
  SubscriptionIconSymbolSpec(id: 'news', label: '新闻', group: 'learning', iconData: Icons.newspaper_rounded),
  SubscriptionIconSymbolSpec(id: 'pencil', label: '笔记', group: 'learning', iconData: Icons.edit_rounded),
  SubscriptionIconSymbolSpec(id: 'palette', label: '设计', group: 'learning', iconData: Icons.palette_rounded),
  SubscriptionIconSymbolSpec(id: 'camera', label: '相机', group: 'learning', iconData: Icons.photo_camera_rounded),
  // communication
  SubscriptionIconSymbolSpec(id: 'chat', label: '社交', group: 'communication', iconData: Icons.chat_rounded),
  SubscriptionIconSymbolSpec(id: 'send', label: '通讯', group: 'communication', iconData: Icons.send_rounded),
  SubscriptionIconSymbolSpec(id: 'mail', label: '邮件', group: 'communication', iconData: Icons.mail_rounded),
  SubscriptionIconSymbolSpec(id: 'phone', label: '电话', group: 'communication', iconData: Icons.phone_rounded),
  SubscriptionIconSymbolSpec(id: 'lock', label: '安全', group: 'communication', iconData: Icons.lock_rounded),
  SubscriptionIconSymbolSpec(id: 'key', label: '密钥', group: 'communication', iconData: Icons.key_rounded),
  // life
  SubscriptionIconSymbolSpec(id: 'card', label: '支付', group: 'life', iconData: Icons.credit_card_rounded),
  SubscriptionIconSymbolSpec(id: 'cart', label: '购物', group: 'life', iconData: Icons.shopping_cart_rounded),
  SubscriptionIconSymbolSpec(id: 'home', label: '家庭', group: 'life', iconData: Icons.home_rounded),
  SubscriptionIconSymbolSpec(id: 'car', label: '汽车', group: 'life', iconData: Icons.directions_car_rounded),
  SubscriptionIconSymbolSpec(id: 'flight', label: '出行', group: 'life', iconData: Icons.flight_rounded),
  SubscriptionIconSymbolSpec(id: 'heart', label: '健康', group: 'life', iconData: Icons.favorite_rounded),
];

const List<SubscriptionIconRuleSpec> kSubscriptionIconRules = [
  SubscriptionIconRuleSpec(id: 'music', color: 'green', tokens: ['spotify', 'music', '音乐', '网易云']),
  SubscriptionIconRuleSpec(
    id: 'play',
    color: 'red',
    tokens: ['netflix', 'youtube', 'emby', 'plex', 'disney+', 'bilibili', '影音', '视频', '流媒体', '娱乐', 'video'],
  ),
  SubscriptionIconRuleSpec(id: 'code', color: 'black', tokens: ['github', 'gitlab', '开发']),
  SubscriptionIconRuleSpec(id: 'sparkles', color: 'indigo', tokens: ['chatgpt', 'claude', 'gemini', '人工智能', 'ai']),
  SubscriptionIconRuleSpec(id: 'send', color: 'blue', tokens: ['telegram', '电报']),
  SubscriptionIconRuleSpec(id: 'globe', color: 'teal', tokens: ['vpn', '域名', '网络', 'domain', 'cloudflare']),
  SubscriptionIconRuleSpec(id: 'server', color: 'blue', tokens: ['vps', 'server', '服务器']),
  SubscriptionIconRuleSpec(id: 'cloud', color: 'blue', tokens: ['云', 'cloud', '存储', 'drive', 'dropbox']),
  SubscriptionIconRuleSpec(id: 'book', color: 'orange', tokens: ['阅读', '学习', '教育', 'book', 'kindle']),
  SubscriptionIconRuleSpec(id: 'grid', color: 'indigo', tokens: ['工具', '软件']),
  SubscriptionIconRuleSpec(id: 'chat', color: 'green', tokens: ['社交', '通讯']),
  SubscriptionIconRuleSpec(id: 'phone', color: 'teal', tokens: ['保号', '手机', 'sim卡']),
];

final Map<String, SubscriptionIconColorSpec> _kColorById = {
  for (final c in kSubscriptionIconColors) c.id: c,
};

final Map<String, SubscriptionIconSymbolSpec> _kSymbolById = {
  for (final s in kSubscriptionIconSymbols) s.id: s,
};

SubscriptionIconColorSpec lookupSubscriptionIconColor(String id) =>
    _kColorById[id] ?? _kColorById[kSubscriptionIconFallbackColor]!;

SubscriptionIconSymbolSpec lookupSubscriptionIconSymbol(String id) =>
    _kSymbolById[id] ?? _kSymbolById[kSubscriptionIconFallbackSymbol]!;

bool isValidSubscriptionIconColorId(String? id) =>
    id != null && _kColorById.containsKey(id);

bool isValidSubscriptionIconSymbolId(String? id) =>
    id != null && _kSymbolById.containsKey(id);

class SubscriptionIconPreference {
  const SubscriptionIconPreference({
    this.v = kSubscriptionIconContractVersion,
    required this.mode,
    this.value,
    this.color,
  });

  const SubscriptionIconPreference.auto({this.color})
      : v = kSubscriptionIconContractVersion,
        mode = 'auto',
        value = null;

  const SubscriptionIconPreference.symbol(String symbolId, {this.color})
      : v = kSubscriptionIconContractVersion,
        mode = 'symbol',
        value = symbolId;

  const SubscriptionIconPreference.character(String char, {this.color})
      : v = kSubscriptionIconContractVersion,
        mode = 'character',
        value = char;

  final int v;
  final String mode; // 'auto' | 'symbol' | 'character'
  final String? value;
  final String? color;

  bool get isAutoDefault => mode == 'auto' && value == null && color == null;

  String get sourceLabel {
    if (mode == 'character') return '自定义字符';
    if (mode == 'symbol') return '手动图标';
    if (color != null) return '仅改颜色';
    return '自动匹配';
  }

  Map<String, dynamic> toJson() => {
        'v': v,
        'mode': mode,
        'value': value,
        'color': color,
      };

  static SubscriptionIconPreference? tryParseStrict(dynamic raw) {
    final res = validateSubscriptionIconPreference(raw);
    return res.preference;
  }

  /// 读取服务端返回的未知/未来版本偏好时安全降级（不阻断列表展示）。
  static SubscriptionIconPreference? tryParseLenient(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final rawColor = map['color'];
    final safeColor =
        rawColor is String && isValidSubscriptionIconColorId(rawColor)
            ? rawColor
            : null;
    final rawV = map['v'];
    if (rawV is int && rawV > kSubscriptionIconContractVersion) {
      return SubscriptionIconPreference(
        v: rawV,
        mode: 'auto',
        value: null,
        color: safeColor,
      );
    }
    final strict = validateSubscriptionIconPreference(map);
    if (strict.valid) return strict.preference;
    final rawMode = map['mode'];
    if (rawMode == 'symbol' && safeColor != null) {
      return SubscriptionIconPreference.auto(color: safeColor);
    }
    return safeColor != null
        ? SubscriptionIconPreference.auto(color: safeColor)
        : const SubscriptionIconPreference.auto();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SubscriptionIconPreference &&
          other.v == v &&
          other.mode == mode &&
          other.value == value &&
          other.color == color;

  @override
  int get hashCode => Object.hash(v, mode, value, color);
}

class SubscriptionIconState {
  const SubscriptionIconState({
    required this.revision,
    required this.icon,
    this.updatedAt,
    this.updatedBy,
  });

  final int revision;
  final SubscriptionIconPreference icon;
  final String? updatedAt;
  final String? updatedBy;

  static SubscriptionIconState? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final revRaw = map['revision'];
    final revision = revRaw is int ? revRaw : (revRaw is num ? revRaw.toInt() : 0);
    if (revision < 0) return null;
    final icon = SubscriptionIconPreference.tryParseLenient(map['icon']) ??
        const SubscriptionIconPreference.auto();
    return SubscriptionIconState(
      revision: revision,
      icon: icon,
      updatedAt: map['updatedAt'] as String?,
      updatedBy: map['updatedBy'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'revision': revision,
        'icon': icon.toJson(),
        if (updatedAt != null) 'updatedAt': updatedAt,
        if (updatedBy != null) 'updatedBy': updatedBy,
      };
}

class ResolvedSubscriptionIcon {
  const ResolvedSubscriptionIcon({
    required this.mode,
    required this.value,
    required this.color,
  });

  final String mode; // 'symbol' | 'character'
  final String value;
  final String color;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ResolvedSubscriptionIcon &&
          other.mode == mode &&
          other.value == value &&
          other.color == color;

  @override
  int get hashCode => Object.hash(mode, value, color);
}

class SubscriptionIconValidationResult {
  const SubscriptionIconValidationResult._({
    required this.valid,
    this.preference,
    this.error,
  });

  const SubscriptionIconValidationResult.ok(SubscriptionIconPreference pref)
      : this._(valid: true, preference: pref);

  const SubscriptionIconValidationResult.fail(String message)
      : this._(valid: false, error: message);

  final bool valid;
  final SubscriptionIconPreference? preference;
  final String? error;
}

const Set<String> _kAllowedPreferenceKeys = {'v', 'mode', 'value', 'color'};

bool _isForbiddenRune(int cp) {
  // ASCII & C1 controls
  if (cp <= 0x001F || (cp >= 0x007F && cp <= 0x009F)) return true;
  // ASCII & common Unicode whitespace
  if (cp == 0x0020 ||
      cp == 0x00A0 ||
      cp == 0x1680 ||
      (cp >= 0x2000 && cp <= 0x200A) ||
      cp == 0x2028 ||
      cp == 0x2029 ||
      cp == 0x202F ||
      cp == 0x205F ||
      cp == 0x3000) {
    return true;
  }
  // HTML angle brackets
  if (cp == 0x003C || cp == 0x003E) return true;
  // Zero-width / bidi / format controls (allow ZWJ 0x200D only inside cluster)
  if (cp == 0x061C ||
      cp == 0x200B ||
      cp == 0x200C ||
      cp == 0x200E ||
      cp == 0x200F ||
      (cp >= 0x202A && cp <= 0x202E) ||
      (cp >= 0x2060 && cp <= 0x206F) ||
      cp == 0xFEFF) {
    return true;
  }
  return false;
}

/// 严格校验单字符图标输入（供选择器实时提示与契约单测共用）。
String? validateSubscriptionIconCharacter(String value) {
  if (value.isEmpty) return '请输入 1 个字符或 Emoji';
  final runes = value.runes.toList(growable: false);
  if (runes.length > kSubscriptionIconMaxScalars) {
    return '字符过长（最多 $kSubscriptionIconMaxScalars 个 Unicode 标量）';
  }
  if (utf8.encode(value).length > kSubscriptionIconMaxUtf8Bytes) {
    return '字符字节数超出限制';
  }
  if (runes.first == 0x200D || runes.last == 0x200D) {
    return '不支持孤立连接符';
  }
  if (runes.first == 0xFE0F) {
    return '不支持孤立变体选择符';
  }
  for (final cp in runes) {
    if (_isForbiddenRune(cp)) {
      return '包含不支持的空白、控制符或特殊字符';
    }
  }
  if (value.characters.length != 1) {
    return '仅支持输入单个字符或单个 Emoji';
  }
  return null;
}

SubscriptionIconValidationResult validateSubscriptionIconPreference(
  dynamic raw,
) {
  if (raw is! Map) {
    return const SubscriptionIconValidationResult.fail('图标偏好格式无效');
  }
  final map = <String, dynamic>{};
  for (final entry in raw.entries) {
    if (entry.key is! String) {
      return const SubscriptionIconValidationResult.fail('图标偏好键名无效');
    }
    map[entry.key as String] = entry.value;
  }
  if (map.length != _kAllowedPreferenceKeys.length ||
      !map.keys.every(_kAllowedPreferenceKeys.contains)) {
    return const SubscriptionIconValidationResult.fail('包含未知或缺失的图标字段');
  }

  final v = map['v'];
  if (v is! int || v != kSubscriptionIconContractVersion) {
    return const SubscriptionIconValidationResult.fail('不支持的图标契约版本');
  }

  final color = map['color'];
  if (color != null && (color is! String || !isValidSubscriptionIconColorId(color))) {
    return const SubscriptionIconValidationResult.fail('不支持的颜色 ID');
  }
  final validColor = color as String?;

  final mode = map['mode'];
  final value = map['value'];
  if (mode == 'auto') {
    if (value != null) {
      return const SubscriptionIconValidationResult.fail('自动模式下 value 必须为 null');
    }
    return SubscriptionIconValidationResult.ok(
      SubscriptionIconPreference.auto(color: validColor),
    );
  }
  if (mode == 'symbol') {
    if (value is! String || !isValidSubscriptionIconSymbolId(value)) {
      return const SubscriptionIconValidationResult.fail('未识别的符号 ID');
    }
    return SubscriptionIconValidationResult.ok(
      SubscriptionIconPreference.symbol(value, color: validColor),
    );
  }
  if (mode == 'character') {
    if (value is! String) {
      return const SubscriptionIconValidationResult.fail('自定义字符必须为字符串');
    }
    final charErr = validateSubscriptionIconCharacter(value);
    if (charErr != null) {
      return SubscriptionIconValidationResult.fail(charErr);
    }
    return SubscriptionIconValidationResult.ok(
      SubscriptionIconPreference.character(value, color: validColor),
    );
  }
  return const SubscriptionIconValidationResult.fail('不支持的图标模式');
}

/// 轻量 NFKC 兼容折叠：处理全角 ASCII（`０-９`/`Ａ-Ｚ`/`ａ-ｚ` 等）与全角空格，随后小写与 trim。
String normalizeIconMatchText(String input) {
  final sb = StringBuffer();
  for (final rune in input.runes) {
    if (rune == 0x3000) {
      sb.writeCharCode(0x0020);
    } else if (rune >= 0xFF01 && rune <= 0xFF5E) {
      sb.writeCharCode(rune - 0xFEE0);
    } else {
      sb.writeCharCode(rune);
    }
  }
  return sb.toString().toLowerCase().trim();
}

bool _isAsciiAlnum(int codeUnit) =>
    (codeUnit >= 0x30 && codeUnit <= 0x39) ||
    (codeUnit >= 0x41 && codeUnit <= 0x5A) ||
    (codeUnit >= 0x61 && codeUnit <= 0x7A);

bool _tokenMatches(String normalized, String token) {
  if (token != 'ai') {
    return normalized.contains(token);
  }
  var start = 0;
  while (true) {
    final idx = normalized.indexOf('ai', start);
    if (idx < 0) return false;
    final leftOk = idx == 0 || !_isAsciiAlnum(normalized.codeUnitAt(idx - 1));
    final rightIdx = idx + 2;
    final rightOk = rightIdx >= normalized.length ||
        !_isAsciiAlnum(normalized.codeUnitAt(rightIdx));
    if (leftOk && rightOk) return true;
    start = idx + 1;
  }
}

ResolvedSubscriptionIcon resolveSubscriptionIcon({
  required List<String> fields,
  SubscriptionIconPreference? choice,
}) {
  final autoResolved = _resolveAuto(fields);
  if (choice == null || choice.v > kSubscriptionIconContractVersion) {
    final safeColor =
        isValidSubscriptionIconColorId(choice?.color) ? choice!.color! : autoResolved.color;
    return ResolvedSubscriptionIcon(
      mode: 'symbol',
      value: autoResolved.value,
      color: safeColor,
    );
  }

  final color = isValidSubscriptionIconColorId(choice.color)
      ? choice.color!
      : autoResolved.color;

  if (choice.mode == 'symbol' && isValidSubscriptionIconSymbolId(choice.value)) {
    return ResolvedSubscriptionIcon(
      mode: 'symbol',
      value: choice.value!,
      color: color,
    );
  }
  if (choice.mode == 'character' &&
      choice.value != null &&
      validateSubscriptionIconCharacter(choice.value!) == null) {
    return ResolvedSubscriptionIcon(
      mode: 'character',
      value: choice.value!,
      color: color,
    );
  }
  return ResolvedSubscriptionIcon(
    mode: 'symbol',
    value: autoResolved.value,
    color: color,
  );
}

ResolvedSubscriptionIcon _resolveAuto(List<String> fields) {
  for (final rawField in fields) {
    final normalized = normalizeIconMatchText(rawField);
    if (normalized.isEmpty) continue;
    for (final rule in kSubscriptionIconRules) {
      for (final token in rule.tokens) {
        if (_tokenMatches(normalized, token)) {
          return ResolvedSubscriptionIcon(
            mode: 'symbol',
            value: rule.id,
            color: rule.color,
          );
        }
      }
    }
  }
  return const ResolvedSubscriptionIcon(
    mode: 'symbol',
    value: kSubscriptionIconFallbackSymbol,
    color: kSubscriptionIconFallbackColor,
  );
}
