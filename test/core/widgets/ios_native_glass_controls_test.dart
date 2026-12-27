import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/navigation_preferences.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/core/widgets/glass_action.dart';
import 'package:substracker_app/core/widgets/glass_action_menu.dart';
import 'package:substracker_app/core/widgets/ios_native_glass_controls.dart';

void main() {
  testWidgets('实色预设优先于 iOS 原生玻璃能力', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({
      'subs_theme_glass': true,
      kNavigationPreferencesKey:
          const NavigationPreferences(preset: GlassPreset.solid).encode(),
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        iosNativeGlassControlsSupportedProvider.overrideWith((_) async => true),
      ],
      child: MaterialApp(
        theme: AppTheme.build(preset: AppThemePreset.classicBlueBlack, brightness: Brightness.dark),
        home: Scaffold(body: Row(children: [
          GlassIconButton(icon: Icons.add_rounded, tooltip: '新建', onPressed: () {}),
          GlassCapsuleButton(label: '保存', size: GlassCapsuleSize.toolbar,
            tone: GlassActionTone.accent, onPressed: () {}),
          GlassActionMenuButton(actions: [
            GlassMenuAction(id: 'refresh', label: '刷新', icon: Icons.refresh_rounded, onSelected: () {}),
          ]),
        ])),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView), findsNothing);
  });
  test('iconDataToSfSymbol maps core toolbar and menu icons', () {
    expect(iconDataToSfSymbol(Icons.add_rounded), 'plus');
    expect(iconDataToSfSymbol(Icons.tune_rounded), 'slider.horizontal.3');
    expect(iconDataToSfSymbol(Icons.arrow_back_rounded), 'chevron.backward');
    expect(iconDataToSfSymbol(Icons.more_horiz_rounded), 'ellipsis');
    expect(iconDataToSfSymbol(Icons.delete_outline_rounded), 'trash');
    expect(iconDataToSfSymbol(Icons.search_rounded), 'magnifyingglass');
    expect(iconDataToSfSymbol(Icons.refresh_rounded), 'arrow.clockwise');
    expect(iconDataToSfSymbol(null), isNull);
  });

  test('NativeLiquidGlassControls.swift is registered in Xcode project and AppDelegate', () {
    final swift = File('ios/Runner/NativeLiquidGlassControls.swift');
    expect(swift.existsSync(), isTrue);
    final swiftSrc = swift.readAsStringSync();
    expect(swiftSrc, contains('UIButton.Configuration'));
    expect(swiftSrc, contains('.prominentGlass()'));
    expect(swiftSrc, contains('.glass()'));
    expect(swiftSrc, contains('UIMenu'));
    expect(swiftSrc, contains('#if compiler(>=6.2)'));
    expect(swiftSrc, contains('#available(iOS 26.0, *)'));

    final appDelegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    expect(appDelegate, contains('getNativeGlassCapabilities'));
    expect(appDelegate, contains('native_liquid_glass_button'));
    expect(appDelegate, contains('native_liquid_glass_menu'));

    final pbxproj = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    expect(pbxproj, contains('NativeLiquidGlassControls.swift in Sources'));
  });

  testWidgets('iOS 26 capability gating activates UiKitView for toolbar controls, never subtleRow',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          iosNativeGlassControlsSupportedProvider.overrideWith((_) async => true),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.dark,
          ),
          home: Scaffold(
            body: Row(
              children: [
                GlassIconButton(
                  icon: Icons.add_rounded,
                  tooltip: '新建订阅',
                  tone: GlassActionTone.accent,
                  onPressed: () {},
                ),
                GlassCapsuleButton(
                  label: '保存',
                  size: GlassCapsuleSize.toolbar,
                  tone: GlassActionTone.accent,
                  onPressed: () {},
                ),
                GlassActionMenuButton(
                  actions: [
                    GlassMenuAction(
                      id: 'refresh',
                      label: '刷新',
                      icon: Icons.refresh_rounded,
                      onSelected: () {},
                    ),
                    GlassMenuAction(
                      id: 'delete',
                      label: '删除',
                      icon: Icons.delete_outline_rounded,
                      isDanger: true,
                      onSelected: () {},
                    ),
                  ],
                ),
                GlassIconButton.subtleRow(
                  tooltip: '行操作',
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Expect exactly 3 UiKitViews: add + save + overflow menu (subtleRow must remain 0 PlatformView!)
    expect(find.byType(UiKitView), findsNWidgets(3));
  });

  testWidgets('iOS native controls fall back to Flutter when glass is disabled or animations reduced',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({'subs_theme_glass': false});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          iosNativeGlassControlsSupportedProvider.overrideWith((_) async => true),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.light,
          ),
          home: Scaffold(
            body: GlassIconButton(
              icon: Icons.add_rounded,
              tooltip: '新建订阅',
              onPressed: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView), findsNothing);

    // Also test glassButtons=false in NavigationPreferences with global glass enabled
    SharedPreferences.setMockInitialValues({
      'subs_theme_glass': true,
      kNavigationPreferencesKey:
          const NavigationPreferences(glassButtons: false).encode(),
    });
    final prefs2 = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs2),
          iosNativeGlassControlsSupportedProvider.overrideWith((_) async => true),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.light,
          ),
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: GlassIconButton(
                icon: Icons.add_rounded,
                tooltip: '新建订阅',
                onPressed: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView), findsNothing);
  });

  test('iosNativeGlassControlsSupportedProvider parses device_ops capability response', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel(kDeviceOpsChannelName),
      (call) async {
        if (call.method == 'getNativeGlassCapabilities') {
          return {'iosMajorVersion': 26, 'supportsNativeLiquidGlassControls': true};
        }
        return null;
      },
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel(kDeviceOpsChannelName), null);
    });

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final supported = await container.read(iosNativeGlassControlsSupportedProvider.future);
    expect(supported, isTrue);
  });
}
