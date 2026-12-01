import 'dart:io';

import 'package:arcvault_mobile/core/arc_typography.dart';
import 'package:arcvault_mobile/core/workspace_storage.dart';
import 'package:arcvault_mobile/models/archive_models.dart';
import 'package:arcvault_mobile/state/app_controller.dart';
import 'package:arcvault_mobile/theme/arc_theme.dart';
import 'package:arcvault_mobile/widgets/modals/settings_modal.dart';
import 'package:arcvault_mobile/widgets/phrasebank_capsule.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Future<AppController> createReadyController(
    WidgetTester tester, {
    Map<String, Object> initialPrefs = const {},
  }) async {
    final tempDir = Directory.systemTemp.createTempSync('arcvault_capsule_font_');
    SharedPreferences.setMockInitialValues({
      WorkspaceStorage.onboardingKey: true,
      ...initialPrefs,
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tempDir.path,
    );

    late final AppController controller;
    await tester.runAsync(() async {
      controller = AppController();
      while (!controller.isReady) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });

    addTearDown(() {
      controller.dispose();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    return controller;
  }

  group('PhrasebankCapsuleLayout & Persistence', () {
    test('computeBounds covers full area excluding safe insets', () {
      final bounds = PhrasebankCapsuleLayout.computeBounds(
        areaWidth: 390,
        areaHeight: 680,
        capsuleWidth: 82,
        capsuleHeight: 38,
      );
      expect(bounds.minX, 0.0);
      expect(bounds.maxX, 308.0);
      expect(bounds.minY, 0.0);
      expect(bounds.maxY, 642.0);

      final insetBounds = PhrasebankCapsuleLayout.computeBounds(
        areaWidth: 390,
        areaHeight: 680,
        capsuleWidth: 82,
        capsuleHeight: 38,
        leftSafeInset: 12,
        rightSafeInset: 14,
        bottomSafeInset: 16,
      );
      expect(insetBounds.minX, 12.0);
      expect(insetBounds.maxX, 294.0);
      expect(insetBounds.minY, 0.0);
      expect(insetBounds.maxY, 626.0);
    });

    test('snapOnDrop allows interior placement and snaps near left/right edges', () {
      final bounds = PhrasebankCapsuleLayout.computeBounds(
        areaWidth: 390,
        areaHeight: 680,
        capsuleWidth: 82,
        capsuleHeight: 38,
      );

      final interior = PhrasebankCapsuleLayout.snapOnDrop(
        rawLeft: 160,
        rawTop: 220,
        minX: bounds.minX,
        maxX: bounds.maxX,
        minY: bounds.minY,
        maxY: bounds.maxY,
      );
      expect(interior.dockedEdge, isNull);
      expect(interior.left, 160.0);
      expect(interior.normX, greaterThan(0.0));
      expect(interior.normX, lessThan(1.0));

      final nearLeft = PhrasebankCapsuleLayout.snapOnDrop(
        rawLeft: 20,
        rawTop: 120,
        minX: bounds.minX,
        maxX: bounds.maxX,
        minY: bounds.minY,
        maxY: bounds.maxY,
      );
      expect(nearLeft.dockedEdge, CapsuleDockedEdge.left);
      expect(nearLeft.left, 0.0);
      expect(nearLeft.normX, 0.0);

      final nearRight = PhrasebankCapsuleLayout.snapOnDrop(
        rawLeft: bounds.maxX - 18,
        rawTop: 400,
        minX: bounds.minX,
        maxX: bounds.maxX,
        minY: bounds.minY,
        maxY: bounds.maxY,
      );
      expect(nearRight.dockedEdge, CapsuleDockedEdge.right);
      expect(nearRight.left, bounds.maxX);
      expect(nearRight.normX, 1.0);
    });

    test('resolveLayout computes exact half-tuck offset only when docked and tucked', () {
      final leftTucked = PhrasebankCapsuleLayout.resolveLayout(
        normX: 0.0,
        normY: 0.5,
        minX: 0.0,
        maxX: 308.0,
        minY: 0.0,
        maxY: 642.0,
        capsuleWidth: 82.0,
        isTucked: true,
      );
      expect(leftTucked.dockedEdge, CapsuleDockedEdge.left);
      expect(leftTucked.visualLeft, -41.0);

      final rightTucked = PhrasebankCapsuleLayout.resolveLayout(
        normX: 1.0,
        normY: 0.5,
        minX: 0.0,
        maxX: 308.0,
        minY: 0.0,
        maxY: 642.0,
        capsuleWidth: 82.0,
        isTucked: true,
      );
      expect(rightTucked.dockedEdge, CapsuleDockedEdge.right);
      expect(rightTucked.visualLeft, 349.0);

      final middleEvenIfFlagged = PhrasebankCapsuleLayout.resolveLayout(
        normX: 0.5,
        normY: 0.5,
        minX: 0.0,
        maxX: 308.0,
        minY: 0.0,
        maxY: 642.0,
        capsuleWidth: 82.0,
        isTucked: true,
      );
      expect(middleEvenIfFlagged.dockedEdge, isNull);
      expect(middleEvenIfFlagged.visualLeft, middleEvenIfFlagged.baseLeft);
    });

    test('PhrasebankSettingsModel round-trips normalized [0..1] position and ignores legacy pixel coords', () {
      const model = PhrasebankSettingsModel(
        capsuleNormX: 0.42,
        capsuleNormY: 0.25,
      );
      final roundTripped = PhrasebankSettingsModel.fromJson(model.toJson());
      expect(roundTripped.capsuleNormX, closeTo(0.42, 0.0001));
      expect(roundTripped.capsuleNormY, closeTo(0.25, 0.0001));

      final legacyDesktopPixels = PhrasebankSettingsModel.fromJson(const {
        'enabled': true,
        'position': {'x': 800, 'y': 500},
      });
      expect(legacyDesktopPixels.capsuleNormX, isNull);
      expect(legacyDesktopPixels.capsuleNormY, isNull);
    });
  });

  group('PhrasebankFloatingCapsule Widget Behaviour', () {
    testWidgets('passes through taps, auto-tucks on right edge, untucks on tap, drags to interior & left edge, and remembers position',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = await createReadyController(tester);
      var bgTapCount = 0;
      var modalOpenCount = 0;

      Widget buildHarness(AppController c) {
        return MaterialApp(
          theme: c.themeTokens.toMaterialTheme(),
          home: Scaffold(
            body: Column(
              children: [
                const SizedBox(height: 80),
                Expanded(
                  child: Stack(
                    clipBehavior: Clip.hardEdge,
                    children: [
                      Positioned(
                        left: 24,
                        top: 24,
                        child: ElevatedButton(
                          onPressed: () => bgTapCount++,
                          child: const Text('BG_BTN'),
                        ),
                      ),
                      PhrasebankFloatingCapsule(
                        controller: c,
                        autoTuckDelay: const Duration(milliseconds: 1000),
                        onOpenModal: () => modalOpenCount++,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 84),
              ],
            ),
          ),
        );
      }

      await tester.pumpWidget(buildHarness(controller));
      await tester.pump();
      await tester.pump();
      await tester.pump();

      // Background button in workspace receives taps cleanly
      await tester.tap(find.text('BG_BTN'));
      await tester.pump();
      expect(bgTapCount, 1);

      final capsuleFinder = find.byType(ArcSurface);
      expect(capsuleFinder, findsOneWidget);

      final initialPos = tester.getTopLeft(capsuleFinder);
      final capsuleSize = tester.getSize(capsuleFinder);
      expect(initialPos.dx + capsuleSize.width, closeTo(390.0, 1.0));

      // Wait for auto-tuck on right edge
      await tester.pump(const Duration(milliseconds: 1050));
      await tester.pumpAndSettle();

      final rightTuckedPos = tester.getTopLeft(capsuleFinder);
      expect(
        rightTuckedPos.dx - initialPos.dx,
        closeTo(capsuleSize.width * 0.5, 2.0),
      );

      // First tap on visible protruding half of tucked capsule untucks without opening modal
      await tester.tapAt(
        Offset(
          rightTuckedPos.dx + 10,
          rightTuckedPos.dy + capsuleSize.height / 2,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(modalOpenCount, 0);
      expect(tester.getTopLeft(capsuleFinder).dx, closeTo(initialPos.dx, 1.5));

      // Second tap opens modal
      await tester.tap(capsuleFinder);
      await tester.pump(const Duration(milliseconds: 100));
      expect(modalOpenCount, 1);

      // Drag capsule to interior middle of page -> stays untucked and persists position
      await tester.drag(capsuleFinder, const Offset(-140, -160));
      await tester.pumpAndSettle();
      final interiorPos = tester.getTopLeft(capsuleFinder);
      expect(interiorPos.dx, greaterThan(40));
      expect(interiorPos.dx, lessThan(260));

      await tester.pump(const Duration(milliseconds: 1100));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(capsuleFinder).dx, closeTo(interiorPos.dx, 1.0));
      expect(controller.settings.phrasebank.capsuleNormX, inExclusiveRange(0.05, 0.95));

      // Re-mount a fresh widget tree with same controller -> restores remembered interior coords
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(buildHarness(controller));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(capsuleFinder).dx, closeTo(interiorPos.dx, 1.5));
      expect(tester.getTopLeft(capsuleFinder).dy, closeTo(interiorPos.dy, 1.5));

      // Drag near left edge -> snaps flush to left edge and half-tucks to the left
      await tester.drag(capsuleFinder, const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(capsuleFinder).dx, closeTo(0.0, 1.0));
      expect(controller.settings.phrasebank.capsuleNormX, 0.0);

      await tester.pump(const Duration(milliseconds: 1050));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(capsuleFinder).dx,
        closeTo(-capsuleSize.width * 0.5, 2.0),
      );
    });
  });

  group('ArcTypography & Google Fonts Settings', () {
    test('UiFontPreset & EditorFontPreset round-trip all 4 Google Fonts and aliases', () {
      for (final ui in UiFontPreset.values) {
        expect(UiFontPreset.fromWire(ui.wire), ui);
      }
      for (final ed in EditorFontPreset.values) {
        expect(EditorFontPreset.fromWire(ed.wire), ed);
      }
      expect(UiFontPreset.fromWire('noto-serif-sc'), UiFontPreset.serif);
      expect(UiFontPreset.fromWire('lxgw-wenkai-tc'), UiFontPreset.wenkai);
      expect(UiFontPreset.fromWire('zcool-xiaowei'), UiFontPreset.xiaowei);
      expect(EditorFontPreset.fromWire('noto-serif-sc'), EditorFontPreset.academicSerif);
      expect(EditorFontPreset.fromWire('lxgw-wenkai-tc'), EditorFontPreset.wenkai);
      expect(EditorFontPreset.fromWire('zcool-xiaowei'), EditorFontPreset.xiaowei);
    });

    test('ArcTypography resolves Google Fonts, custom font stacks, and Material TextTheme', () {
      final cases = <(EditorFontPreset, String)>[
        (EditorFontPreset.notoSansSc, 'Noto Sans SC'),
        (EditorFontPreset.academicSerif, 'Noto Serif SC'),
        (EditorFontPreset.wenkai, 'LXGW WenKai TC'),
        (EditorFontPreset.xiaowei, 'ZCOOL XiaoWei'),
      ];
      for (final (preset, expectedFamily) in cases) {
        final style = ArcTypography.resolveEditorTextStyle(
          TypographySettingsModel(
            editorFontPreset: preset,
            editorFontSize: 17.5,
            editorLineHeight: 1.9,
          ),
        );
        expect(style.fontFamily, expectedFamily);
        expect(style.fontSize, 17.5);
        expect(style.height, 1.9);
      }

      final customEditor = ArcTypography.resolveEditorTextStyle(
        const TypographySettingsModel(
          editorFontPreset: EditorFontPreset.custom,
          editorFontCustom: 'Georgia; color:red{}, Merriweather',
        ),
      );
      expect(customEditor.fontFamily, 'Georgia color:red');
      expect(customEditor.fontFamilyFallback, contains('Merriweather'));

      final tokens = ArcThemeTokens.fromSettings(
        const AppSettingsModel(
          typography: TypographySettingsModel(
            uiFontPreset: UiFontPreset.wenkai,
          ),
        ),
      );
      final materialTheme = tokens.toMaterialTheme();
      expect(materialTheme.textTheme.bodyMedium?.fontFamily, 'LXGW WenKai TC');
    });

    testWidgets('SettingsModal typography tab exposes all 4 Google Fonts for UI & Editor and updates state',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = await createReadyController(tester);

      await tester.pumpWidget(
        AnimatedBuilder(
          animation: controller,
          builder: (context, _) => MaterialApp(
            theme: controller.themeTokens.toMaterialTheme(),
            home: SettingsModal(
              controller: controller,
              initialTab: SettingsTab.typography,
              onOpenSync: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Noto Sans SC'), findsWidgets);
      expect(find.textContaining('Noto Serif SC'), findsWidgets);
      expect(find.textContaining('LXGW WenKai TC'), findsWidgets);
      expect(find.textContaining('ZCOOL XiaoWei'), findsWidgets);

      final listScrollable = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );

      // Select Noto Serif SC for UI (first match is inside UI card)
      final uiSerifChip = find.text('思源宋体 (Noto Serif SC)').first;
      await tester.scrollUntilVisible(uiSerifChip, 120, scrollable: listScrollable);
      await tester.tap(uiSerifChip);
      await tester.pumpAndSettle();
      expect(controller.settings.typography.uiFontPreset, UiFontPreset.serif);

      // Select ZCOOL XiaoWei for editor (last exact chip match is inside Editor card)
      final editorXiaoweiChip = find.text('站酷小薇体 (ZCOOL XiaoWei)').last;
      await tester.scrollUntilVisible(editorXiaoweiChip, 160, scrollable: listScrollable);
      await tester.tap(editorXiaoweiChip);
      await tester.pumpAndSettle();
      expect(controller.settings.typography.editorFontPreset, EditorFontPreset.xiaowei);

      // Select Custom for Editor -> shows TextField and updates custom font name
      final editorCustomChip = find.text('自定义本机字体').last;
      await tester.scrollUntilVisible(editorCustomChip, 160, scrollable: listScrollable);
      await tester.tap(editorCustomChip);
      await tester.pumpAndSettle();
      expect(controller.settings.typography.editorFontPreset, EditorFontPreset.custom);
      final customField = find.byType(TextField);
      await tester.scrollUntilVisible(customField, 120, scrollable: listScrollable);
      expect(customField, findsOneWidget);

      await tester.enterText(customField, 'Source Han Serif SC');
      await tester.pumpAndSettle();
      expect(controller.settings.typography.editorFontCustom, 'Source Han Serif SC');
    });
  });
}
