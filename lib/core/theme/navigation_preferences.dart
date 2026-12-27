import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'theme_controller.dart';

const String kNavigationPreferencesKey = 'subs_navigation_v1';
const String kNavigationSavedPresetKey = 'subs_navigation_saved_preset_v1';

/// Fixed business identities for the four primary navigation branches.
/// NEVER route using a user-reordered visual array index — always use [branchFor].
enum DockId { subscriptions, dashboard, logs, settings }

enum DockLabels { both, icons, text }

enum DockSearch { top, inline, detached }

enum DockScroll { fixed, compact, hide }

enum DockMotion { static_, standard, bouncy }

enum GlassPreset { clear, frosted, solid, custom }

const Map<DockId, int> branchFor = {
  DockId.subscriptions: 0,
  DockId.dashboard: 1,
  DockId.logs: 2,
  DockId.settings: 3,
};

const List<DockId> canonicalDockOrder = [
  DockId.subscriptions,
  DockId.dashboard,
  DockId.logs,
  DockId.settings,
];

const Set<DockId> protectedDockIds = {
  DockId.subscriptions,
  DockId.settings,
};

DockId dockIdForBranch(int index) {
  return switch (index) {
    1 => DockId.dashboard,
    2 => DockId.logs,
    3 => DockId.settings,
    _ => DockId.subscriptions,
  };
}

String routeForDockId(DockId id) {
  return switch (id) {
    DockId.subscriptions => '/subscriptions',
    DockId.dashboard => '/dashboard',
    DockId.logs => '/logs',
    DockId.settings => '/settings',
  };
}

String defaultLabelForDockId(DockId id) {
  return switch (id) {
    DockId.subscriptions => '订阅',
    DockId.dashboard => '仪表盘',
    DockId.logs => '日志',
    DockId.settings => '设置',
  };
}

DockId? parseDockId(Object? raw) {
  if (raw is! String) return null;
  return switch (raw) {
    'subscriptions' => DockId.subscriptions,
    'dashboard' => DockId.dashboard,
    'logs' => DockId.logs,
    'settings' => DockId.settings,
    _ => null,
  };
}

String dockIdToJson(DockId id) => id.name;

String dockMotionToJson(DockMotion motion) => switch (motion) {
      DockMotion.static_ => 'static',
      DockMotion.standard => 'standard',
      DockMotion.bouncy => 'bouncy',
    };

DockMotion dockMotionFromJson(Object? raw) => switch (raw) {
      'static' => DockMotion.static_,
      'bouncy' => DockMotion.bouncy,
      _ => DockMotion.standard,
    };

String dockLabelsToJson(DockLabels labels) => labels.name;
DockLabels dockLabelsFromJson(Object? raw) => switch (raw) {
      'icons' => DockLabels.icons,
      'text' => DockLabels.text,
      _ => DockLabels.both,
    };

String dockSearchToJson(DockSearch search) => search.name;
DockSearch dockSearchFromJson(Object? raw) => switch (raw) {
      'inline' => DockSearch.inline,
      'detached' => DockSearch.detached,
      _ => DockSearch.top,
    };

String dockScrollToJson(DockScroll scroll) => scroll.name;
DockScroll dockScrollFromJson(Object? raw) => switch (raw) {
      'compact' => DockScroll.compact,
      'hide' => DockScroll.hide,
      _ => DockScroll.fixed,
    };

String glassPresetToJson(GlassPreset preset) => preset.name;
GlassPreset glassPresetFromJson(Object? raw) => switch (raw) {
      'clear' => GlassPreset.clear,
      'frosted' => GlassPreset.frosted,
      'solid' => GlassPreset.solid,
      _ => GlassPreset.custom,
    };

/// Sanitizes user-supplied navigation label to at most 4 grapheme clusters.
/// Empty string means "use default label".
String sanitizeDockLabel(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  return trimmed.characters.take(4).toString();
}

@immutable
class GlassMaterialTuning {
  const GlassMaterialTuning({
    this.blur = 8.0,
    this.alphaLight = 0.42,
    this.alphaDark = 0.28,
    this.refraction = 14.0,
    this.highlight = 0.46,
    this.readability = 0.75,
    this.indicatorStrength = 0.80,
    this.dispersion = 0.50,
  });

  final double blur;
  final double alphaLight;
  final double alphaDark;
  final double refraction;
  final double highlight;
  final double readability;
  final double indicatorStrength;
  final double dispersion;

  GlassMaterialTuning copyWith({
    double? blur,
    double? alphaLight,
    double? alphaDark,
    double? refraction,
    double? highlight,
    double? readability,
    double? indicatorStrength,
    double? dispersion,
  }) {
    return GlassMaterialTuning(
      blur: (blur ?? this.blur).clamp(0.0, 24.0),
      alphaLight: (alphaLight ?? this.alphaLight).clamp(0.10, 0.95),
      alphaDark: (alphaDark ?? this.alphaDark).clamp(0.10, 0.95),
      refraction: (refraction ?? this.refraction).clamp(0.0, 24.0),
      highlight: (highlight ?? this.highlight).clamp(0.0, 1.20),
      readability: (readability ?? this.readability).clamp(0.0, 1.0),
      indicatorStrength:
          (indicatorStrength ?? this.indicatorStrength).clamp(0.0, 1.20),
      dispersion: (dispersion ?? this.dispersion).clamp(0.0, 1.0),
    );
  }

  Map<String, dynamic> toJson() => {
        'blur': blur,
        'alphaLight': alphaLight,
        'alphaDark': alphaDark,
        'refraction': refraction,
        'highlight': highlight,
        'readability': readability,
        'indicatorStrength': indicatorStrength,
        'dispersion': dispersion,
      };

  static double _readDouble(Object? raw, double fallback, double min, double max) {
    if (raw is num && raw.isFinite) {
      return raw.toDouble().clamp(min, max);
    }
    return fallback;
  }

  factory GlassMaterialTuning.fromJson(Object? raw) {
    if (raw is! Map) return const GlassMaterialTuning();
    return GlassMaterialTuning(
      blur: _readDouble(raw['blur'], 8.0, 0.0, 24.0),
      alphaLight: _readDouble(raw['alphaLight'], 0.42, 0.10, 0.95),
      alphaDark: _readDouble(raw['alphaDark'], 0.28, 0.10, 0.95),
      refraction: _readDouble(raw['refraction'], 14.0, 0.0, 24.0),
      highlight: _readDouble(raw['highlight'], 0.46, 0.0, 1.20),
      readability: _readDouble(raw['readability'], 0.75, 0.0, 1.0),
      indicatorStrength: _readDouble(raw['indicatorStrength'], 0.80, 0.0, 1.20),
      dispersion: _readDouble(raw['dispersion'], 0.50, 0.0, 1.0),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlassMaterialTuning &&
          blur == other.blur &&
          alphaLight == other.alphaLight &&
          alphaDark == other.alphaDark &&
          refraction == other.refraction &&
          highlight == other.highlight &&
          readability == other.readability &&
          indicatorStrength == other.indicatorStrength &&
          dispersion == other.dispersion;

  @override
  int get hashCode => Object.hash(
        blur,
        alphaLight,
        alphaDark,
        refraction,
        highlight,
        readability,
        indicatorStrength,
        dispersion,
      );
}

@immutable
class NavigationPreferences {
  const NavigationPreferences({
    this.schema = 1,
    this.order = canonicalDockOrder,
    this.hidden = const {},
    this.labelsById = const {},
    this.labels = DockLabels.both,
    this.search = DockSearch.top,
    this.scroll = DockScroll.fixed,
    this.floating = true,
    this.height = 64,
    this.widthPercent,
    this.sideMargin = 16,
    this.bottomGap = 10,
    this.drag = true,
    this.haptics = true,
    this.motion = DockMotion.standard,
    this.glassButtons = true,
    this.preset = GlassPreset.custom,
    this.material = const GlassMaterialTuning(),
    this.unknownSchemaJson,
  });

  /// Recommended V3 "灵动" preset (detached search, compact-on-scroll, 94% width, 14dp gap).
  factory NavigationPreferences.dynamicPreset({
    NavigationPreferences base = const NavigationPreferences(),
  }) {
    return base.copyWith(
      floating: true,
      labels: DockLabels.both,
      search: DockSearch.detached,
      scroll: DockScroll.compact,
      height: 64,
      widthPercent: 94,
      bottomGap: 14,
      motion: DockMotion.bouncy,
      preset: GlassPreset.clear,
    );
  }

  final int schema;
  final List<DockId> order;
  final Set<DockId> hidden;
  final Map<DockId, String> labelsById;
  final DockLabels labels;
  final DockSearch search;
  final DockScroll scroll;
  final bool floating;
  final int height;
  final int? widthPercent;
  final int sideMargin;
  final int bottomGap;
  final bool drag;
  final bool haptics;
  final DockMotion motion;
  final bool glassButtons;
  final GlassPreset preset;
  final GlassMaterialTuning material;

  /// If a future app version saved `schema > 1`, preserve the raw JSON verbatim
  /// until the user explicitly hits Apply in settings.
  final String? unknownSchemaJson;

  /// Text-only labels conflict with compact-to-icon scroll mode.
  DockScroll get effectiveScroll =>
      (labels == DockLabels.text && scroll == DockScroll.compact)
          ? DockScroll.fixed
          : scroll;

  List<DockId> get visibleOrder =>
      order.where((id) => !hidden.contains(id)).toList(growable: false);

  String labelFor(DockId id) {
    final custom = labelsById[id];
    if (custom != null && custom.trim().isNotEmpty) {
      return custom.trim();
    }
    return defaultLabelForDockId(id);
  }

  static int normalizeHeight(int value) {
    final clamped = value.clamp(56, 76);
    return clamped.isOdd ? clamped + 1 : clamped;
  }

  NavigationPreferences copyWith({
    int? schema,
    List<DockId>? order,
    Set<DockId>? hidden,
    Map<DockId, String>? labelsById,
    DockLabels? labels,
    DockSearch? search,
    DockScroll? scroll,
    bool? floating,
    int? height,
    int? widthPercent,
    bool clearWidthPercent = false,
    int? sideMargin,
    int? bottomGap,
    bool? drag,
    bool? haptics,
    DockMotion? motion,
    bool? glassButtons,
    GlassPreset? preset,
    GlassMaterialTuning? material,
    String? unknownSchemaJson,
    bool clearUnknownSchemaJson = false,
  }) {
    final nextOrder = _normalizeOrder(order ?? this.order);
    final nextHidden = _normalizeHidden(hidden ?? this.hidden);
    final nextLabels = _normalizeLabels(labelsById ?? this.labelsById);
    final nextWidth = clearWidthPercent
        ? null
        : (widthPercent ?? this.widthPercent)?.clamp(74, 98);
    return NavigationPreferences(
      schema: schema ?? this.schema,
      order: nextOrder,
      hidden: nextHidden,
      labelsById: nextLabels,
      labels: labels ?? this.labels,
      search: search ?? this.search,
      scroll: scroll ?? this.scroll,
      floating: floating ?? this.floating,
      height: normalizeHeight(height ?? this.height),
      widthPercent: nextWidth,
      sideMargin: (sideMargin ?? this.sideMargin).clamp(0, 32),
      bottomGap: (bottomGap ?? this.bottomGap).clamp(8, 36),
      drag: drag ?? this.drag,
      haptics: haptics ?? this.haptics,
      motion: motion ?? this.motion,
      glassButtons: glassButtons ?? this.glassButtons,
      preset: preset ?? this.preset,
      material: material ?? this.material,
      unknownSchemaJson: clearUnknownSchemaJson
          ? null
          : (unknownSchemaJson ?? this.unknownSchemaJson),
    );
  }

  static List<DockId> _normalizeOrder(Iterable<DockId> raw) {
    final result = <DockId>[];
    for (final id in raw) {
      if (!result.contains(id)) result.add(id);
    }
    for (final id in canonicalDockOrder) {
      if (!result.contains(id)) result.add(id);
    }
    return List.unmodifiable(result);
  }

  static Set<DockId> _normalizeHidden(Iterable<DockId> raw) {
    return Set.unmodifiable(
      raw.where((id) => !protectedDockIds.contains(id)),
    );
  }

  static Map<DockId, String> _normalizeLabels(Map<DockId, String> raw) {
    final out = <DockId, String>{};
    for (final entry in raw.entries) {
      final clean = sanitizeDockLabel(entry.value);
      if (clean.isNotEmpty) {
        out[entry.key] = clean;
      }
    }
    return Map.unmodifiable(out);
  }

  Map<String, dynamic> toJson() => {
        'schema': 1,
        'order': order.map(dockIdToJson).toList(growable: false),
        'hidden': hidden.map(dockIdToJson).toList(growable: false),
        'labelsById': {
          for (final entry in labelsById.entries)
            dockIdToJson(entry.key): entry.value,
        },
        'labels': dockLabelsToJson(labels),
        'search': dockSearchToJson(search),
        'scroll': dockScrollToJson(scroll),
        'floating': floating,
        'height': height,
        'widthPercent': widthPercent,
        'sideMargin': sideMargin,
        'bottomGap': bottomGap,
        'drag': drag,
        'haptics': haptics,
        'motion': dockMotionToJson(motion),
        'glassButtons': glassButtons,
        'preset': glassPresetToJson(preset),
        'material': material.toJson(),
      };

  String encode() => jsonEncode(toJson());

  static NavigationPreferences decode(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) {
      return const NavigationPreferences();
    }
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return const NavigationPreferences();
      final schemaVal = decoded['schema'];
      final schema = schemaVal is num ? schemaVal.toInt() : 1;
      if (schema > 1) {
        return NavigationPreferences.fromJson(decoded).copyWith(
          schema: schema,
          unknownSchemaJson: rawJson,
        );
      }
      return NavigationPreferences.fromJson(decoded);
    } catch (_) {
      return const NavigationPreferences();
    }
  }

  factory NavigationPreferences.fromJson(Map<dynamic, dynamic> json) {
    final parsedOrder = <DockId>[];
    final rawOrder = json['order'];
    if (rawOrder is List) {
      for (final item in rawOrder) {
        final id = parseDockId(item);
        if (id != null && !parsedOrder.contains(id)) {
          parsedOrder.add(id);
        }
      }
    }
    final order = _normalizeOrder(parsedOrder);

    final parsedHidden = <DockId>{};
    final rawHidden = json['hidden'];
    if (rawHidden is List) {
      for (final item in rawHidden) {
        final id = parseDockId(item);
        if (id != null && !protectedDockIds.contains(id)) {
          parsedHidden.add(id);
        }
      }
    }

    final parsedLabels = <DockId, String>{};
    final rawLabels = json['labelsById'];
    if (rawLabels is Map) {
      for (final entry in rawLabels.entries) {
        final id = parseDockId(entry.key);
        if (id != null && entry.value is String) {
          final clean = sanitizeDockLabel(entry.value as String);
          if (clean.isNotEmpty) parsedLabels[id] = clean;
        }
      }
    }

    final rawHeight = json['height'];
    final height = rawHeight is num && rawHeight.isFinite
        ? normalizeHeight(rawHeight.round())
        : 64;

    final rawWidth = json['widthPercent'];
    final widthPercent = rawWidth is num && rawWidth.isFinite
        ? rawWidth.round().clamp(74, 98)
        : null;

    final rawSide = json['sideMargin'];
    final sideMargin = rawSide is num && rawSide.isFinite
        ? rawSide.round().clamp(0, 32)
        : 16;

    final rawGap = json['bottomGap'];
    final bottomGap = rawGap is num && rawGap.isFinite
        ? rawGap.round().clamp(8, 36)
        : 10;

    return NavigationPreferences(
      schema: 1,
      order: order,
      hidden: Set.unmodifiable(parsedHidden),
      labelsById: Map.unmodifiable(parsedLabels),
      labels: dockLabelsFromJson(json['labels']),
      search: dockSearchFromJson(json['search']),
      scroll: dockScrollFromJson(json['scroll']),
      floating: json['floating'] is bool ? json['floating'] as bool : true,
      height: height,
      widthPercent: widthPercent,
      sideMargin: sideMargin,
      bottomGap: bottomGap,
      drag: json['drag'] is bool ? json['drag'] as bool : true,
      haptics: json['haptics'] is bool ? json['haptics'] as bool : true,
      motion: dockMotionFromJson(json['motion']),
      glassButtons:
          json['glassButtons'] is bool ? json['glassButtons'] as bool : true,
      preset: glassPresetFromJson(json['preset']),
      material: GlassMaterialTuning.fromJson(json['material']),
    );
  }

  /// Visual equality check (excludes raw unknownSchemaJson metadata).
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is NavigationPreferences &&
        listEquals(order, other.order) &&
        setEquals(hidden, other.hidden) &&
        mapEquals(labelsById, other.labelsById) &&
        labels == other.labels &&
        search == other.search &&
        scroll == other.scroll &&
        floating == other.floating &&
        height == other.height &&
        widthPercent == other.widthPercent &&
        sideMargin == other.sideMargin &&
        bottomGap == other.bottomGap &&
        drag == other.drag &&
        haptics == other.haptics &&
        motion == other.motion &&
        glassButtons == other.glassButtons &&
        preset == other.preset &&
        material == other.material;
  }

  @override
  int get hashCode => Object.hash(
        Object.hashAll(order),
        Object.hashAll(canonicalDockOrder.where(hidden.contains)),
        Object.hashAll(
          canonicalDockOrder.map((id) => '${id.name}:${labelsById[id] ?? ''}'),
        ),
        labels,
        search,
        scroll,
        floating,
        height,
        widthPercent,
        sideMargin,
        bottomGap,
        drag,
        haptics,
        motion,
        glassButtons,
        preset,
        material,
      );
}

/// Device-level navigation & liquid glass preferences (survives server switch / logout / lock).
class NavigationPreferencesController extends Notifier<NavigationPreferences> {
  @override
  NavigationPreferences build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return NavigationPreferences.decode(
      prefs.getString(kNavigationPreferencesKey),
    );
  }

  /// Persists the draft atomically. Returns `false` and keeps prior state on write failure.
  Future<bool> apply(NavigationPreferences next) async {
    try {
      final clean = next.copyWith(schema: 1, clearUnknownSchemaJson: true);
      final ok = await ref
          .read(sharedPreferencesProvider)
          .setString(kNavigationPreferencesKey, clean.encode());
      if (!ok) return false;
      state = clean;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> saveCustomCombo(NavigationPreferences draft) async {
    try {
      final clean = draft.copyWith(schema: 1, clearUnknownSchemaJson: true);
      return await ref
          .read(sharedPreferencesProvider)
          .setString(kNavigationSavedPresetKey, clean.encode());
    } catch (_) {
      return false;
    }
  }

  NavigationPreferences? loadCustomCombo() {
    final raw =
        ref.read(sharedPreferencesProvider).getString(kNavigationSavedPresetKey);
    if (raw == null || raw.trim().isEmpty) return null;
    return NavigationPreferences.decode(raw);
  }
}

final navigationPreferencesProvider =
    NotifierProvider<NavigationPreferencesController, NavigationPreferences>(
  NavigationPreferencesController.new,
);
