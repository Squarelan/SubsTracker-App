import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/navigation_preferences.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/widgets/collapsing_header.dart';
import '../../core/widgets/glass_action.dart';
import '../../core/widgets/liquid_glass.dart';
import '../../core/widgets/page_state_view.dart';
import '../../core/widgets/preference_row.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/section_group.dart';
import '../shell/dock_scroll_controller.dart';
import '../update/update_service.dart';
import 'widgets/dock_preview.dart';

/// `/settings/navigation`: V3 bottom dock & liquid glass customization with live preview.
///
/// Holds 3 isolated states: saved (`navigationPreferencesProvider`), local `_draft`, and `_previewId`.
/// Preview taps never leave this page or call business APIs.
class NavigationSettingsScreen extends ConsumerStatefulWidget {
  const NavigationSettingsScreen({super.key});

  @override
  ConsumerState<NavigationSettingsScreen> createState() =>
      _NavigationSettingsScreenState();
}

class _NavigationSettingsScreenState
    extends ConsumerState<NavigationSettingsScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  late NavigationPreferences _draft;
  DockId _previewId = DockId.subscriptions;
  DockScrollVisualState _previewVisualState = DockScrollVisualState.expanded;
  int _tab = 0; // 0=布局与行为, 1=项目管理, 2=玻璃与按钮
  bool _complexBackdrop = true;
  bool _advancedExpanded = false;
  bool _saving = false;
  bool _allowPop = false;
  bool _compactPreview = false;
  String? _conflictNotice;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _draft = ref.read(navigationPreferencesProvider);
    _scrollCtrl.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final nextCompact = _compactPreview
        ? _scrollCtrl.offset > 24
        : _scrollCtrl.offset > 96;
    if (nextCompact != _compactPreview && mounted) {
      setState(() => _compactPreview = nextCompact);
    }
  }

  bool get _isDirty => _draft != ref.read(navigationPreferencesProvider);

  Future<bool> _confirmDiscard() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('放弃未保存的更改？'),
        content: const Text('底栏与液态玻璃设置尚未应用，返回将丢弃当前草稿。'),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('继续调整'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('放弃'),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _apply() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final ok =
        await ref.read(navigationPreferencesProvider.notifier).apply(_draft);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      setState(() => _draft = ref.read(navigationPreferencesProvider));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已应用底栏与液态玻璃设置')),
      );
    } else {
      setState(() => _saveError = '保存失败，草稿已保留，请重试');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('保存失败，请重试')),
      );
    }
  }

  Future<void> _saveCombo() async {
    final ok = await ref
        .read(navigationPreferencesProvider.notifier)
        .saveCustomCombo(_draft);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? '已保存为本机自定义组合' : '保存组合失败，请重试')),
    );
  }

  void _loadSavedCombo() {
    final combo =
        ref.read(navigationPreferencesProvider.notifier).loadCustomCombo();
    if (combo == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('暂无已保存的自定义组合')),
      );
      return;
    }
    setState(() {
      _draft = combo;
      _conflictNotice = null;
    });
  }

  void _moveItem(int oldIdx, int newIdx) {
    final list = List<DockId>.from(_draft.order);
    final item = list.removeAt(oldIdx);
    list.insert(newIdx.clamp(0, list.length), item);
    setState(() => _draft = _draft.copyWith(order: list));
  }

  void _moveItemStep(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _draft.order.length) return;
    final list = List<DockId>.from(_draft.order);
    final item = list.removeAt(index);
    list.insert(target, item);
    setState(() => _draft = _draft.copyWith(order: list));
  }

  Future<void> _renameItem(DockId id) async {
    final current = _draft.labelsById[id] ?? '';
    final existingLower = _draft.order
        .where((e) => e != id)
        .map((e) => _draft.labelFor(e).toLowerCase())
        .toSet();

    final result = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDockItemDialog(
        defaultLabel: defaultLabelForDockId(id),
        initialValue: current,
        existingLower: existingLower,
      ),
    );
    if (result == null || !mounted) return;
    final nextLabels = Map<DockId, String>.from(_draft.labelsById);
    if (result.isEmpty) {
      nextLabels.remove(id);
    } else {
      nextLabels[id] = result;
    }
    setState(() => _draft = _draft.copyWith(labelsById: nextLabels));
  }

  void _cyclePreviewVisualState() {
    setState(() {
      _previewVisualState = switch (_previewVisualState) {
        DockScrollVisualState.expanded =>
          _draft.effectiveScroll == DockScroll.hide
              ? DockScrollVisualState.hidden
              : DockScrollVisualState.compact,
        _ => DockScrollVisualState.expanded,
      };
    });
  }

  void _setLabels(DockLabels labels) {
    String? notice;
    var nextScroll = _draft.scroll;
    if (labels == DockLabels.text && _draft.scroll == DockScroll.compact) {
      nextScroll = DockScroll.fixed;
      notice = '「仅文字」与「收成图标」互斥，已自动切换为「始终显示」';
    }
    setState(() {
      _draft = _draft.copyWith(labels: labels, scroll: nextScroll);
      _conflictNotice = notice;
    });
  }

  void _setScroll(DockScroll scroll) {
    String? notice;
    var nextScroll = scroll;
    if (scroll == DockScroll.compact && _draft.labels == DockLabels.text) {
      nextScroll = DockScroll.fixed;
      notice = '「仅文字」与「收成图标」互斥，已保留「始终显示」';
    }
    setState(() {
      _draft = _draft.copyWith(scroll: nextScroll);
      _conflictNotice = notice;
      _previewVisualState = DockScrollVisualState.expanded;
    });
  }

  void _selectPreset(GlassPreset preset) {
    final material = switch (preset) {
      GlassPreset.clear => const GlassMaterialTuning(
          blur: 5,
          alphaLight: 0.30,
          alphaDark: 0.18,
          refraction: 18,
          highlight: 0.62,
          readability: 0.65,
        ),
      GlassPreset.frosted => const GlassMaterialTuning(
          blur: 14,
          alphaLight: 0.60,
          alphaDark: 0.46,
          refraction: 9,
          highlight: 0.38,
          readability: 0.85,
        ),
      GlassPreset.solid => const GlassMaterialTuning(
          blur: 0,
          alphaLight: 0.94,
          alphaDark: 0.94,
          refraction: 0,
          highlight: 0.18,
          readability: 1.0,
        ),
      GlassPreset.custom => _draft.material,
    };
    setState(() => _draft = _draft.copyWith(preset: preset, material: material));
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(navigationPreferencesProvider);
    final globalGlass =
        ref.watch(themeControllerProvider.select((s) => s.glassEnabled));
    final hasUpdate = ref.watch(
      updateControllerProvider.select((s) => s.hasUnignoredUpdate),
    );
    final isAndroidShader =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final semantic = context.semantic;
    final isDirty = _draft != saved;
    final isWide = MediaQuery.sizeOf(context).width >= 720;

    final preview = DockPreview(
      draft: _draft,
      previewId: _previewId,
      onPreviewSelect: (id) => setState(() => _previewId = id),
      onPreviewSearch: () {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            duration: Duration(seconds: 1),
            content: Text('预览：此处将打开订阅搜索并记住当前来源页'),
          ),
        );
      },
      complexBackdrop: _complexBackdrop,
      onToggleBackdrop: (v) => setState(() => _complexBackdrop = v),
      visualState: _previewVisualState,
      onToggleCompact: _cyclePreviewVisualState,
      compact: !isWide && _compactPreview,
      hasUpdate: hasUpdate,
    );

    final tabsBar = Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SegmentedButton<int>(
        segments: const [
          ButtonSegment(value: 0, label: Text('布局与行为')),
          ButtonSegment(value: 1, label: Text('项目管理')),
          ButtonSegment(value: 2, label: Text('玻璃与按钮')),
        ],
        selected: {_tab},
        onSelectionChanged: (s) => setState(() => _tab = s.first),
      ),
    );

    final tabContent = switch (_tab) {
      1 => _buildItemsTab(semantic),
      2 => _buildGlassTab(semantic, globalGlass, isAndroidShader),
      _ => _buildLayoutTab(semantic),
    };

    final footerBar = SafeArea(
      top: false,
      child: GlassOpaqueBackdropScope(
        opaqueBackdrop: true,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            border: Border(top: BorderSide(color: semantic.border, width: 0.7)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () => setState(() {
                      _draft = const NavigationPreferences();
                      _conflictNotice = null;
                    }),
                    child: const Text('恢复默认'),
                  ),
                  TextButton(
                    onPressed: isDirty
                        ? () => setState(() {
                              _draft = saved;
                              _conflictNotice = null;
                              _saveError = null;
                            })
                        : null,
                    child: const Text('撤销调整'),
                  ),
                  TextButton(
                    onPressed: _saveCombo,
                    child: const Text('保存为组合'),
                  ),
                  TextButton(
                    onPressed: _loadSavedCombo,
                    child: const Text('套用组合'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              GlassCapsuleButton(
                label: _saveError != null ? '重试应用设置' : '应用设置',
                tone: GlassActionTone.accent,
                size: GlassCapsuleSize.primary,
                expand: true,
                loading: _saving,
                onPressed: (isDirty || _saveError != null) ? _apply : null,
              ),
            ],
          ),
        ),
      ),
    );

    return PopScope(
      canPop: _allowPop || !_isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final discard = await _confirmDiscard();
        if (discard && context.mounted) {
          setState(() => _allowPop = true);
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        body: isWide
            ? Column(
                children: [
                  SizedBox(
                    height: 68,
                    child: CustomScrollView(
                      physics: const NeverScrollableScrollPhysics(),
                      slivers: [
                        MiuixCollapsingHeaderSliver(
                          title: '底栏与液态玻璃',
                          forceCompact: true,
                          actionsReservedWidth: 108,
                          leading: GlassIconButton(
                            icon: Icons.arrow_back_rounded,
                            tooltip: '返回',
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                          actions: [
                            GlassCapsuleButton(
                              key: const Key('nav_settings_apply_button'),
                              label: '应用',
                              size: GlassCapsuleSize.toolbar,
                              tone: GlassActionTone.accent,
                              loading: _saving,
                              onPressed:
                                  (isDirty || _saveError != null) ? _apply : null,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          flex: 5,
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Center(child: preview),
                          ),
                        ),
                        Expanded(
                          flex: 6,
                          child: SingleChildScrollView(
                            controller: _scrollCtrl,
                            padding: const EdgeInsets.fromLTRB(8, 12, 20, 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (_saveError != null)
                                  PageStatusBanner.warning(
                                    context,
                                    message: _saveError!,
                                    margin: const EdgeInsets.only(bottom: 12),
                                  ),
                                tabsBar,
                                tabContent,
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  footerBar,
                ],
              )
            : Column(
                children: [
                  Expanded(
                    child: CustomScrollView(
                      controller: _scrollCtrl,
                      slivers: [
                        MiuixCollapsingHeaderSliver(
                          title: '底栏与液态玻璃',
                          forceCompact: context.isCompactLandscape,
                          actionsReservedWidth: 108,
                          leading: GlassIconButton(
                            icon: Icons.arrow_back_rounded,
                            tooltip: '返回',
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                          actions: [
                            GlassCapsuleButton(
                              key: const Key('nav_settings_apply_button'),
                              label: '应用',
                              size: GlassCapsuleSize.toolbar,
                              tone: GlassActionTone.accent,
                              loading: _saving,
                              onPressed:
                                  (isDirty || _saveError != null) ? _apply : null,
                            ),
                          ],
                        ),
                        SliverPersistentHeader(
                          pinned: true,
                          delegate: _StickyPreviewDelegate(
                            height: preview.heightFor(context) + 16,
                            backgroundColor:
                                Theme.of(context).scaffoldBackgroundColor,
                            rebuildKey: (
                              _draft,
                              _previewId,
                              _complexBackdrop,
                              _previewVisualState,
                              !isWide && _compactPreview,
                              hasUpdate,
                              Theme.of(context).brightness,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                              child: preview,
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                          sliver: SliverList.list(
                            children: [
                              if (_saveError != null)
                                PageStatusBanner.warning(
                                  context,
                                  message: _saveError!,
                                  margin: const EdgeInsets.only(bottom: 12),
                                ),
                              tabsBar,
                              tabContent,
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  footerBar,
                ],
              ),
      ),
    );
  }

  Widget _buildLayoutTab(AppSemanticColors semantic) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_conflictNotice != null)
          PageStatusBanner.warning(
            context,
            message: _conflictNotice!,
            margin: const EdgeInsets.only(bottom: 12),
          ),
        SectionGroup(
          title: '快捷方案与形态',
          padding: const EdgeInsets.all(14),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GlassCapsuleButton(
                  key: const Key('nav_dynamic_preset_button'),
                  icon: Icons.auto_awesome_rounded,
                  label: '应用「灵动」推荐（独立搜索 · 滚缩）',
                  tone: GlassActionTone.neutral,
                  size: GlassCapsuleSize.primary,
                  onPressed: () => setState(() {
                    _draft = NavigationPreferences.dynamicPreset(base: _draft);
                    _conflictNotice = null;
                  }),
                ),
                const SizedBox(height: 14),
                Text(
                  '底栏形态',
                  style: TextStyle(fontSize: 12.5, color: semantic.secondaryText),
                ),
                const SizedBox(height: 8),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('悬浮胶囊')),
                    ButtonSegment(value: false, label: Text('贴底导航')),
                  ],
                  selected: {_draft.floating},
                  onSelectionChanged: (s) =>
                      setState(() => _draft = _draft.copyWith(floating: s.first)),
                ),
                const SizedBox(height: 14),
                Text(
                  '标签模式',
                  style: TextStyle(fontSize: 12.5, color: semantic.secondaryText),
                ),
                const SizedBox(height: 8),
                SegmentedButton<DockLabels>(
                  segments: const [
                    ButtonSegment(value: DockLabels.both, label: Text('图文')),
                    ButtonSegment(value: DockLabels.icons, label: Text('仅图标')),
                    ButtonSegment(value: DockLabels.text, label: Text('仅文字')),
                  ],
                  selected: {_draft.labels},
                  onSelectionChanged: (s) => _setLabels(s.first),
                ),
                const SizedBox(height: 14),
                Text(
                  '搜索入口',
                  style: TextStyle(fontSize: 12.5, color: semantic.secondaryText),
                ),
                const SizedBox(height: 8),
                SegmentedButton<DockSearch>(
                  segments: const [
                    ButtonSegment(value: DockSearch.top, label: Text('仅顶部')),
                    ButtonSegment(value: DockSearch.inline, label: Text('并入底栏')),
                    ButtonSegment(value: DockSearch.detached, label: Text('独立圆钮')),
                  ],
                  selected: {_draft.search},
                  onSelectionChanged: (s) =>
                      setState(() => _draft = _draft.copyWith(search: s.first)),
                ),
                const SizedBox(height: 14),
                Text(
                  '向下浏览时',
                  style: TextStyle(fontSize: 12.5, color: semantic.secondaryText),
                ),
                const SizedBox(height: 8),
                SegmentedButton<DockScroll>(
                  segments: const [
                    ButtonSegment(value: DockScroll.fixed, label: Text('始终显示')),
                    ButtonSegment(value: DockScroll.compact, label: Text('收成图标')),
                    ButtonSegment(value: DockScroll.hide, label: Text('自动隐藏')),
                  ],
                  selected: {_draft.effectiveScroll},
                  onSelectionChanged: (s) => _setScroll(s.first),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionGroup(
          title: '尺寸与位置',
          padding: const EdgeInsets.all(14),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _LabeledSlider(
                  label: '底栏高度',
                  valueText: '${_draft.height} dp',
                  value: _draft.height.toDouble(),
                  min: 56,
                  max: 76,
                  divisions: 10,
                  onChanged: (v) => setState(
                    () => _draft = _draft.copyWith(height: v.round()),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('自定义百分比宽度'),
                  subtitle: Text(
                    _draft.floating ? '关闭时沿用左右 16dp 边距' : '贴底模式下不可用',
                  ),
                  value: _draft.widthPercent != null,
                  onChanged: !_draft.floating
                      ? null
                      : (v) => setState(() {
                            _draft = v
                                ? _draft.copyWith(widthPercent: 94)
                                : _draft.copyWith(clearWidthPercent: true);
                          }),
                ),
                _LabeledSlider(
                  label: '宽度占比',
                  valueText: _draft.widthPercent != null
                      ? '${_draft.widthPercent}%'
                      : '边距 ${_draft.sideMargin}dp',
                  value: (_draft.widthPercent ?? 94).toDouble(),
                  min: 74,
                  max: 98,
                  divisions: 24,
                  onChanged: (_draft.floating && _draft.widthPercent != null)
                      ? (v) => setState(
                            () => _draft = _draft.copyWith(widthPercent: v.round()),
                          )
                      : null,
                ),
                _LabeledSlider(
                  label: '底距（安全区外）',
                  valueText: '${_draft.bottomGap} dp',
                  value: _draft.bottomGap.toDouble(),
                  min: 8,
                  max: 36,
                  divisions: 28,
                  onChanged: _draft.floating
                      ? (v) => setState(
                            () => _draft = _draft.copyWith(bottomGap: v.round()),
                          )
                      : null,
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionGroup(
          title: '手势与动效',
          children: [
            PreferenceSwitchRow(
              title: const Text('横向拖动切换标签'),
              subtitle: const Text('拖动预览液滴指示器，松手提交一次'),
              value: _draft.drag,
              onChanged: (v) =>
                  setState(() => _draft = _draft.copyWith(drag: v)),
            ),
            PreferenceSwitchRow(
              title: const Text('触觉反馈'),
              subtitle: const Text('按钮点按与跨槽拖动时轻震一次'),
              value: _draft.haptics,
              onChanged: (v) =>
                  setState(() => _draft = _draft.copyWith(haptics: v)),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '动效强度（不覆盖系统减少动态效果）',
                    style: TextStyle(fontSize: 12.5, color: semantic.secondaryText),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<DockMotion>(
                    segments: const [
                      ButtonSegment(value: DockMotion.static_, label: Text('静态')),
                      ButtonSegment(value: DockMotion.standard, label: Text('标准')),
                      ButtonSegment(value: DockMotion.bouncy, label: Text('弹性')),
                    ],
                    selected: {_draft.motion},
                    onSelectionChanged: (s) =>
                        setState(() => _draft = _draft.copyWith(motion: s.first)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildItemsTab(AppSemanticColors semantic) {
    return SectionGroup(
      title: '排序、显隐与名称（长按拖动或使用上下移按钮）',
      children: [
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _draft.order.length,
          onReorderItem: _moveItem,
          itemBuilder: (context, index) {
            final id = _draft.order[index];
            final isProtected = protectedDockIds.contains(id);
            final isHidden = _draft.hidden.contains(id);
            final customLabel = _draft.labelsById[id];
            final displayLabel = _draft.labelFor(id);

            return ListTile(
              key: ValueKey('dock_item_${id.name}'),
              leading: ReorderableDragStartListener(
                index: index,
                child: const Icon(Icons.drag_handle_rounded),
              ),
              title: Text(displayLabel),
              subtitle: Text(
                isProtected
                    ? '核心入口不可隐藏 · 默认「${defaultLabelForDockId(id)}」'
                    : (customLabel != null
                        ? '原用途：${defaultLabelForDockId(id)}'
                        : (isHidden ? '已隐藏（可从右上角 ⋯ 进入）' : '显示在底栏中')),
                style: TextStyle(fontSize: 12, color: semantic.tertiaryText),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: '上移',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                    onPressed: index > 0 ? () => _moveItemStep(index, -1) : null,
                  ),
                  IconButton(
                    tooltip: '下移',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                    onPressed: index < _draft.order.length - 1
                        ? () => _moveItemStep(index, 1)
                        : null,
                  ),
                  IconButton(
                    tooltip: '重命名',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    onPressed: () => _renameItem(id),
                  ),
                  Switch(
                    key: Key('dock_visible_${id.name}'),
                    value: !isHidden,
                    onChanged: isProtected
                        ? null
                        : (visible) {
                            final next = Set<DockId>.from(_draft.hidden);
                            if (visible) {
                              next.remove(id);
                            } else {
                              next.add(id);
                            }
                            setState(() => _draft = _draft.copyWith(hidden: next));
                          },
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildGlassTab(
    AppSemanticColors semantic,
    bool globalGlass,
    bool isAndroidShader,
  ) {
    final m = _draft.material;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!globalGlass)
          PageStatusBanner.warning(
            context,
            message: '全局液态玻璃总开关已关闭，所有入口当前以实底渲染；下方参数已保留。',
            actionLabel: '开启',
            onAction: () =>
                ref.read(themeControllerProvider.notifier).setGlassEnabled(true),
            margin: const EdgeInsets.only(bottom: 12),
          ),
        SectionGroup(
          title: '材质预设与按钮',
          padding: const EdgeInsets.all(14),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in const [
                      (GlassPreset.clear, '通透'),
                      (GlassPreset.frosted, '磨砂'),
                      (GlassPreset.solid, '实色'),
                      (GlassPreset.custom, '自定义'),
                    ])
                      ChoiceChip(
                        label: Text(entry.$2),
                        selected: _draft.preset == entry.$1,
                        onSelected: (_) => _selectPreset(entry.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('液态玻璃按钮'),
                  subtitle: const Text('控制顶部圆钮、保存胶囊与弹层主按钮'),
                  value: _draft.glassButtons,
                  onChanged: (v) =>
                      setState(() => _draft = _draft.copyWith(glassButtons: v)),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionGroup(
          title: '高级调节',
          trailing: TextButton(
            onPressed: () =>
                setState(() => _advancedExpanded = !_advancedExpanded),
            child: Text(_advancedExpanded ? '收起' : '展开'),
          ),
          children: [
            if (_advancedExpanded)
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _LabeledSlider(
                      label: '背景模糊',
                      valueText: '${m.blur.toStringAsFixed(0)} dp',
                      value: m.blur,
                      min: 0,
                      max: 24,
                      onChanged: (v) => setState(
                        () => _draft = _draft.copyWith(
                          preset: GlassPreset.custom,
                          material: m.copyWith(blur: v),
                        ),
                      ),
                    ),
                    _LabeledSlider(
                      label: '亮色底色浓度',
                      valueText: '${(m.alphaLight * 100).round()}%',
                      value: m.alphaLight,
                      min: 0.10,
                      max: 0.95,
                      onChanged: (v) => setState(
                        () => _draft = _draft.copyWith(
                          preset: GlassPreset.custom,
                          material: m.copyWith(alphaLight: v),
                        ),
                      ),
                    ),
                    _LabeledSlider(
                      label: '暗色底色浓度',
                      valueText: '${(m.alphaDark * 100).round()}%',
                      value: m.alphaDark,
                      min: 0.10,
                      max: 0.95,
                      onChanged: (v) => setState(
                        () => _draft = _draft.copyWith(
                          preset: GlassPreset.custom,
                          material: m.copyWith(alphaDark: v),
                        ),
                      ),
                    ),
                    _LabeledSlider(
                      label: '边缘高光',
                      valueText: '${(m.highlight * 100).round()}%',
                      value: m.highlight,
                      min: 0,
                      max: 1.2,
                      onChanged: (v) => setState(
                        () => _draft = _draft.copyWith(
                          preset: GlassPreset.custom,
                          material: m.copyWith(highlight: v),
                        ),
                      ),
                    ),
                    _LabeledSlider(
                      label: '可读性保护',
                      valueText: '${(m.readability * 100).round()}%',
                      value: m.readability,
                      min: 0,
                      max: 1,
                      onChanged: (v) => setState(
                        () => _draft = _draft.copyWith(
                          preset: GlassPreset.custom,
                          material: m.copyWith(readability: v),
                        ),
                      ),
                    ),
                    if (isAndroidShader) ...[
                      _LabeledSlider(
                        label: '透镜折射强度（Android）',
                        valueText: '${m.refraction.toStringAsFixed(0)} dp',
                        value: m.refraction,
                        min: 0,
                        max: 24,
                        onChanged: (v) => setState(
                          () => _draft = _draft.copyWith(
                            preset: GlassPreset.custom,
                            material: m.copyWith(refraction: v),
                          ),
                        ),
                      ),
                      _LabeledSlider(
                        label: '拖动色散（Android）',
                        valueText: '${(m.dispersion * 100).round()}%',
                        value: m.dispersion,
                        min: 0,
                        max: 1,
                        onChanged: (v) => setState(
                          () => _draft = _draft.copyWith(
                            preset: GlassPreset.custom,
                            material: m.copyWith(dispersion: v),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _StickyPreviewDelegate extends SliverPersistentHeaderDelegate {
  const _StickyPreviewDelegate({
    required this.height,
    required this.backgroundColor,
    required this.rebuildKey,
    required this.child,
  });

  final double height;
  final Color backgroundColor;
  final Object rebuildKey;
  final Widget child;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ColoredBox(color: backgroundColor, child: child);
  }

  @override
  bool shouldRebuild(covariant _StickyPreviewDelegate oldDelegate) =>
      height != oldDelegate.height ||
      backgroundColor != oldDelegate.backgroundColor ||
      rebuildKey != oldDelegate.rebuildKey;
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    required this.onChanged,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  color: onChanged == null
                      ? semantic.tertiaryText
                      : Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
            Text(
              valueText,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: onChanged == null
                    ? semantic.tertiaryText
                    : Theme.of(context).colorScheme.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _RenameDockItemDialog extends StatefulWidget {
  const _RenameDockItemDialog({
    required this.defaultLabel,
    required this.initialValue,
    required this.existingLower,
  });

  final String defaultLabel;
  final String initialValue;
  final Set<String> existingLower;

  @override
  State<_RenameDockItemDialog> createState() => _RenameDockItemDialogState();
}

class _RenameDockItemDialogState extends State<_RenameDockItemDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clean = sanitizeDockLabel(_ctrl.text);
    final isDup =
        clean.isNotEmpty && widget.existingLower.contains(clean.toLowerCase());
    return AlertDialog(
      title: Text('重命名「${widget.defaultLabel}」'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: InputDecoration(
          labelText: '显示名称（1–4 个字符，留空恢复默认）',
          hintText: widget.defaultLabel,
          errorText: isDup ? '与其他入口名称重复' : null,
        ),
        onChanged: (_) => setState(() {}),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: isDup ? null : () => Navigator.of(context).pop(clean),
          child: const Text('确定'),
        ),
      ],
    );
  }
}
