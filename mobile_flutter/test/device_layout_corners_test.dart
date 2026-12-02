import 'dart:io';

import 'package:arcvault_mobile/core/device_layout.dart';
import 'package:arcvault_mobile/core/workspace_storage.dart';
import 'package:arcvault_mobile/models/archive_models.dart';
import 'package:arcvault_mobile/screens/workspace_shell.dart';
import 'package:arcvault_mobile/state/app_controller.dart';
import 'package:arcvault_mobile/theme/arc_theme.dart';
import 'package:arcvault_mobile/widgets/mobile_quick_format_bar.dart';
import 'package:arcvault_mobile/widgets/top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeviceLayoutInfo & Display R-Corner Geometry', () {
    test('chordInset computes exact circular arc clearance and drops to zero beyond R', () {
      expect(DeviceLayoutInfo.chordInset(48, 0), closeTo(48.0, 0.01));
      expect(DeviceLayoutInfo.chordInset(48, 24), closeTo(48.0 - 41.569, 0.05));
      expect(DeviceLayoutInfo.chordInset(48, 48), 0.0);
      expect(DeviceLayoutInfo.chordInset(48, 60), 0.0);
      expect(DeviceLayoutInfo.chordInset(0, 10), 0.0);
    });

    test('resolveEffectiveCornerRadii respects flat canvas, native Android 12+ radii, and overrides', () {
      // Flat zero-padding canvas in auto mode stays zero (no unexpected shift)
      expect(
        DeviceLayoutInfo.resolveEffectiveCornerRadii(
          formFactor: DeviceFormFactor.phone,
          topPadding: 0,
          bottomPadding: 0,
          leftPadding: 0,
          rightPadding: 0,
          mode: DisplayCornerAdaptationMode.auto,
        ),
        DisplayCornerRadii.zero,
      );

      // Native Android 12+ hardware radii are used directly in auto mode
      const nativePhone = DisplayCornerRadii(
        topLeft: 52,
        topRight: 52,
        bottomLeft: 52,
        bottomRight: 52,
      );
      expect(
        DeviceLayoutInfo.resolveEffectiveCornerRadii(
          formFactor: DeviceFormFactor.phone,
          topPadding: 32,
          bottomPadding: 16,
          leftPadding: 0,
          rightPadding: 0,
          mode: DisplayCornerAdaptationMode.auto,
          nativeRadii: nativePhone,
        ),
        nativePhone,
      );

      // Edge-to-edge phone without native channel infers rounded screen corners
      final inferredPhone = DeviceLayoutInfo.resolveEffectiveCornerRadii(
        formFactor: DeviceFormFactor.phone,
        topPadding: 36,
        bottomPadding: 20,
        leftPadding: 0,
        rightPadding: 0,
        mode: DisplayCornerAdaptationMode.auto,
        platform: TargetPlatform.android,
      );
      expect(inferredPhone.maxAll, greaterThanOrEqualTo(38.0));

      // Edge-to-edge tablet infers tablet corner radius
      final inferredTablet = DeviceLayoutInfo.resolveEffectiveCornerRadii(
        formFactor: DeviceFormFactor.tabletLandscape,
        topPadding: 24,
        bottomPadding: 16,
        leftPadding: 0,
        rightPadding: 0,
        mode: DisplayCornerAdaptationMode.auto,
      );
      expect(inferredTablet.maxAll, greaterThanOrEqualTo(22.0));

      // largeR enforces generous radii; compact disables corner clearance
      final largeR = DeviceLayoutInfo.resolveEffectiveCornerRadii(
        formFactor: DeviceFormFactor.phone,
        topPadding: 0,
        bottomPadding: 0,
        leftPadding: 0,
        rightPadding: 0,
        mode: DisplayCornerAdaptationMode.largeR,
      );
      expect(largeR.maxAll, greaterThanOrEqualTo(46.0));

      final compact = DeviceLayoutInfo.resolveEffectiveCornerRadii(
        formFactor: DeviceFormFactor.phone,
        topPadding: 32,
        bottomPadding: 16,
        leftPadding: 0,
        rightPadding: 0,
        mode: DisplayCornerAdaptationMode.compact,
        nativeRadii: nativePhone,
      );
      expect(compact, DisplayCornerRadii.zero);
    });

    test('AppSettingsModel round-trips displayCornerMode cleanly', () {
      const defaults = AppSettingsModel();
      expect(defaults.displayCornerMode, DisplayCornerAdaptationMode.auto);

      final custom = defaults.copyWith(
        displayCornerMode: DisplayCornerAdaptationMode.largeR,
      );
      final restored = AppSettingsModel.fromJson(custom.toJson());
      expect(restored.displayCornerMode, DisplayCornerAdaptationMode.largeR);

      expect(
        AppSettingsModel.fromJson(const {'displayCornerMode': 'unknown'}).displayCornerMode,
        DisplayCornerAdaptationMode.auto,
      );
    });

    testWidgets('TopBar and MobileQuickFormatBar clear large R-corners on phone and tablet',
        (tester) async {
      SharedPreferences.setMockInitialValues({'arcvault_tutorial_done_v1': true});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => '.',
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 16);

      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetPadding();
        DisplayCornerMetricsStore.instance.reset();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
      });

      final controller = AppController();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // 1. Large-R Phone (390x844, hardware 52dp corners)
      DisplayCornerMetricsStore.instance.update(const DisplayCornerRadii.uniform(52));
      final tokens = ArcThemeTokens.fromSettings(controller.settings);

      await tester.pumpWidget(
        MaterialApp(
          theme: tokens.toMaterialTheme(),
          home: Builder(
            builder: (context) {
              final layout = DeviceLayoutInfo.fromContext(context);
              expect(layout.hasLargeCorners, isTrue);
              expect(layout.topBarLeftInset, greaterThan(16));
              expect(layout.bottomBarLeftInset, greaterThan(18));
              expect(layout.bottomBarCornerRadius, greaterThan(24));

              return Scaffold(
                body: Column(
                  children: [
                    TopBar(
                      controller: controller,
                      layout: layout,
                      onOpenDrawer: () {},
                      onOpenTimelineSheet: () {},
                      onOpenAnnotationsSheet: () {},
                      onOpenBranches: () {},
                      onOpenPaperStudio: () {},
                      onOpenContextAssets: () {},
                      onOpenEvolutionStudio: () {},
                      onOpenCoverSplit: () {},
                      onOpenSync: () {},
                      onOpenSettings: () {},
                      onOpenCameraScan: () {},
                      onOpenShareIntake: () {},
                    ),
                    const Spacer(),
                    MobileQuickFormatBar(
                      isZh: true,
                      readOnly: false,
                      activeFormat: EditorFormat.markdown,
                      splitPreview: false,
                      canUndo: false,
                      canRedo: false,
                      openAnnotationCount: 0,
                      phrasebankActive: false,
                      onUndo: () {},
                      onRedo: () {},
                      onInsertSnippet: (_) {},
                      onToggleFormat: () {},
                      onToggleSplitPreview: () {},
                      onOpenAnnotations: () {},
                      onTogglePhrasebank: () {},
                      onOpenCameraScan: () {},
                      onSaveMilestone: () {},
                      onHaptic: (_) {},
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await tester.pump();

      final barContentRect = tester.getRect(
        find.descendant(
          of: find.byType(MobileQuickFormatBar),
          matching: find.byType(SingleChildScrollView),
        ),
      );
      expect(barContentRect.left, greaterThanOrEqualTo(16));
      expect(390 - barContentRect.right, greaterThanOrEqualTo(16));

      // 2. Large-R Tablet Landscape (1180x800, hardware 28dp corners & 44dp extreme corners)
      tester.view.physicalSize = const Size(1180, 800);
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 14);
      DisplayCornerMetricsStore.instance.update(const DisplayCornerRadii.uniform(28));
      await tester.pumpWidget(
        MaterialApp(
          theme: tokens.toMaterialTheme(),
          home: Builder(
            builder: (context) {
              final layout = DeviceLayoutInfo.fromContext(context);
              expect(layout.isTabletLandscape, isTrue);
              expect(layout.hasLargeCorners, isTrue);
              expect(layout.topBarLeftInset, greaterThanOrEqualTo(10));
              expect(layout.bottomContentClearance, greaterThanOrEqualTo(14));

              final extremeTablet = DeviceLayoutInfo.fromContext(
                context,
                nativeRadiiOverride: const DisplayCornerRadii.uniform(44),
              );
              expect(extremeTablet.topBarLeftInset, greaterThan(12));
              expect(extremeTablet.bottomBarLeftInset, greaterThan(14));
              expect(extremeTablet.bottomContentClearance, greaterThan(14));
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pump();
    });

    test('concentricRadiusForInset and drawerCornerRadius never throw when preferred exceeds 34', () {
      const layout = DeviceLayoutInfo(
        formFactor: DeviceFormFactor.phone,
        width: 390,
        height: 844,
        topPadding: 36,
        bottomPadding: 20,
        keyboardInset: 0,
        cornerRadii: DisplayCornerRadii.uniform(52),
      );

      expect(layout.concentricRadiusForInset(14, minRadius: 36, maxRadius: 34), 36.0);
      expect(layout.drawerCornerRadius(22.0), inInclusiveRange(22.0, 34.0));
      expect(layout.drawerCornerRadius(34.0), 34.0);
      expect(layout.drawerCornerRadius(35.0), 35.0);
      expect(layout.drawerCornerRadius(36.0), 36.0);
      expect(layout.drawerCornerRadius(100.0), 100.0);
      final zeroPreferred = layout.drawerCornerRadius(0.0);
      expect(zeroPreferred.isFinite, isTrue);
      expect(zeroPreferred, greaterThanOrEqualTo(0.0));
    });

    testWidgets(
      'WorkspaceShell renders cleanly with sidebarCornerRadius and cardCornerRadius at max 36 on large-R phone',
      (tester) async {
        final tempDir = Directory.systemTemp.createTempSync('arcvault_corners_test_');
        SharedPreferences.setMockInitialValues({
          WorkspaceStorage.onboardingKey: true,
        });
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        tester.view.padding = const FakeViewPadding(top: 36, bottom: 20);
        DisplayCornerMetricsStore.instance.update(const DisplayCornerRadii.uniform(52));

        late final AppController controller;
        addTearDown(() {
          controller.dispose();
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.view.resetPadding();
          DisplayCornerMetricsStore.instance.reset();
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });

        await tester.runAsync(() async {
          controller = AppController();
          while (!controller.isReady) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          await controller.updateSettings(
            controller.settings.copyWith(
              sidebarCornerRadius: 36.0,
              cardCornerRadius: 36.0,
            ),
          );
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: controller.themeTokens.toMaterialTheme(),
            home: WorkspaceShell(controller: controller),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byType(ErrorWidget), findsNothing);

        await tester.runAsync(() async {
          await controller.updateSettings(
            controller.settings.copyWith(
              sidebarCornerRadius: 100.0,
              cardCornerRadius: 100.0,
            ),
          );
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: controller.themeTokens.toMaterialTheme(),
            home: WorkspaceShell(controller: controller),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byType(ErrorWidget), findsNothing);
      },
    );
  });
}
