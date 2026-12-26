import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/features/subscriptions/widgets/math_amount_field.dart';

void main() {
  testWidgets('MathKeypadSheet evaluates expression live and commits result',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final controller = TextEditingController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: MathAmountField(controller: controller, currency: 'CNY'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('math_keypad_button')));
    await tester.pumpAndSettle();

    for (final key in ['(', '1', '5', '＋', '3', ')', '×', '2']) {
      await tester.tap(find.text(key).last);
      await tester.pump();
    }

    expect(
      tester.widget<Text>(find.byKey(const Key('keypad_preview_display'))).data,
      '= ¥36.00',
    );

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(controller.text, '36.00');
  });

  testWidgets('MathKeypadSheet displays error and blocks commit on divide by 0',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final controller = TextEditingController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          home: Scaffold(
            body: MathAmountField(controller: controller, currency: 'USD'),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('math_keypad_button')));
    await tester.pumpAndSettle();

    for (final key in ['1', '0', '÷', '0']) {
      await tester.tap(find.text(key).last);
      await tester.pump();
    }

    expect(
      tester.widget<Text>(find.byKey(const Key('keypad_preview_display'))).data,
      '除数不能为 0',
    );

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    // 弹窗未被关闭，controller 未被写入非法值
    expect(find.byKey(const Key('keypad_expr_display')), findsOneWidget);
    expect(controller.text, isEmpty);
  });
}
