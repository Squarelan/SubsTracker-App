import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/features/subscriptions/widgets/reminder_rules_editor.dart';

Widget _wrap(SharedPreferences prefs, Widget child) {
  return ProviderScope(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    child: MaterialApp(
      theme: AppTheme.build(
        preset: AppThemePreset.vercelBlack,
        brightness: Brightness.light,
      ),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
}

void main() {
  testWidgets('validates before_expiry and after_expiry strictly without clamping',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    List<ReminderRule> rules = [];
    await tester.pumpWidget(
      _wrap(
        prefs,
        StatefulBuilder(
          builder: (context, setState) => ReminderRulesEditor(
            rules: rules,
            templates: const [],
            onChanged: (next) => setState(() => rules = next),
          ),
        ),
      ),
    );

    await tester.tap(find.text('添加规则'));
    await tester.pumpAndSettle();

    // Invalid before_expiry > 3650
    await tester.enterText(find.byKey(const Key('rule_number_field')), '4000');
    await tester.pump();
    await tester.tap(find.text('保存规则'));
    await tester.pump();
    expect(find.text('请输入 0–3650 之间的整数'), findsOneWidget);
    expect(rules, isEmpty);

    // Negative value rejected
    await tester.enterText(find.byKey(const Key('rule_number_field')), '-1');
    await tester.pump();
    await tester.tap(find.text('保存规则'));
    await tester.pump();
    expect(find.text('请输入 0–3650 之间的整数'), findsOneWidget);

    // Switch to after_expiry: validates 1–720
    await tester.tap(find.text('逾期后'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('rule_number_field')), '0');
    await tester.pump();
    await tester.tap(find.text('保存规则'));
    await tester.pump();
    expect(find.text('请输入 1–720 之间的整数（小时）'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('rule_number_field')), '721');
    await tester.pump();
    await tester.tap(find.text('保存规则'));
    await tester.pump();
    expect(find.text('请输入 1–720 之间的整数（小时）'), findsOneWidget);

    // Valid value saves cleanly
    await tester.enterText(find.byKey(const Key('rule_number_field')), '12');
    await tester.pump();
    await tester.tap(find.text('保存规则'));
    await tester.pumpAndSettle();
    expect(rules.length, 1);
    expect(rules.first.type, 'after_expiry');
    expect(rules.first.repeatInterval, 12);
    expect(rules.first.matchMode, isNull);
    expect(rules.first.repeatInWindow, isNull);
  });

  testWidgets('confirms replacing existing rules and clones template with fresh ids',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final original = ReminderRule(
      id: 'orig-1',
      type: 'before_expiry',
      value: 5,
      unit: 'days',
      matchMode: 'exact',
      isEnabled: true,
      createdAt: '2026-01-01T00:00:00Z',
      acknowledgedAt: '2026-01-02T00:00:00Z',
    );
    List<ReminderRule> rules = [original];
    final tpl = ReminderRuleTemplate(
      id: 'tpl-1',
      name: '常用提醒',
      rules: [
        ReminderRule(
          id: 'tpl-rule-1',
          type: 'on_expiry',
          value: 0,
          unit: 'days',
          isEnabled: true,
          createdAt: '2026-01-01T00:00:00Z',
          acknowledgedAt: '2026-01-03T00:00:00Z',
        ),
      ],
    );

    await tester.pumpWidget(
      _wrap(
        prefs,
        StatefulBuilder(
          builder: (context, setState) => ReminderRulesEditor(
            rules: rules,
            templates: [tpl],
            onChanged: (next) => setState(() => rules = next),
          ),
        ),
      ),
    );

    await tester.tap(find.text('模版 (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('常用提醒'));
    await tester.pumpAndSettle();

    // Must show confirmation dialog
    expect(find.text('替换当前规则'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(rules.first.id, 'orig-1');

    // Reopen and confirm replace
    await tester.tap(find.text('模版 (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('常用提醒'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('替换'));
    await tester.pumpAndSettle();

    expect(rules.length, 1);
    expect(rules.first.id, isNot('tpl-rule-1'));
    expect(rules.first.id, isNot('orig-1'));
    expect(rules.first.acknowledgedAt, isNull);
    expect(rules.first.type, 'on_expiry');
  });
}
