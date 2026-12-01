import 'dart:io';

import 'package:arcvault_mobile/core/workspace_storage.dart';
import 'package:arcvault_mobile/models/archive_models.dart';
import 'package:arcvault_mobile/state/app_controller.dart';
import 'package:arcvault_mobile/theme/arc_theme.dart';
import 'package:arcvault_mobile/widgets/modals/settings_modal.dart';
import 'package:arcvault_mobile/widgets/sidebar_panel.dart';
import 'package:arcvault_mobile/widgets/touch_scroll_scrubber.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrapWithTheme(Widget child, {MobileThemeId themeId = MobileThemeId.light}) {
  final tokens = ArcThemeTokens.fromSettings(AppSettingsModel(theme: themeId));
  return MaterialApp(
    theme: tokens.toMaterialTheme(),
    home: Scaffold(body: child),
  );
}

double _handleOpacity(WidgetTester tester) {
  final handleFinder = find.byType(ScrubberHandleGlyph);
  final opacityFinder = find.ancestor(of: handleFinder, matching: find.byType(AnimatedOpacity)).first;
  return tester.widget<AnimatedOpacity>(opacityFinder).opacity;
}

double _pillOpacity(WidgetTester tester) {
  final pillFinder = find.byType(ScrubberLabelPill);
  final opacityFinder = find.ancestor(of: pillFinder, matching: find.byType(AnimatedOpacity)).first;
  return tester.widget<AnimatedOpacity>(opacityFinder).opacity;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TouchScrollScrubber Helpers', () {
    test('extractHeadings parses Markdown, LaTeX, and Chinese headings while skipping code fences', () {
      const sample = '''
# **引言**与`背景` [@zotero:001]
正文内容
```markdown
# 代码块中的伪标题
\\section{代码块中的LaTeX}
```
\\part{第一部分}
\\chapter*{文献综述}
\\section{方法论推导 [@endnote:002]}
\\subsection{细节 {A}}
\\subsubsection*{消融实验}
第一章 实验评估
这是一段超过四十八个字符的普通中文正文内容第一部分只是在叙述背景所以不应该被当成章节标题来识别
第二篇 总结与展望
''';

      final headings = TouchScrollScrubber.extractHeadings(sample);
      expect(
        headings.map((h) => (title: h.title, level: h.level)).toList(),
        [
          (title: '引言与背景', level: 1),
          (title: '第一部分', level: 1),
          (title: '文献综述', level: 1),
          (title: '方法论推导', level: 2),
          (title: '细节 A', level: 3),
          (title: '消融实验', level: 4),
          (title: '第一章 实验评估', level: 2),
          (title: '第二篇 总结与展望', level: 2),
        ],
      );

      expect(TouchScrollScrubber.resolveHeadingAtRatio(headings, 0.01)?.title, '引言与背景');
      expect(TouchScrollScrubber.resolveHeadingAtRatio(headings, 0.60)?.title, '方法论推导');
      expect(TouchScrollScrubber.resolveHeadingAtRatio(headings, 0.99)?.title, '第二篇 总结与展望');
    });

    test('resolveHeadingAtRatio returns first heading when near top within 0.08', () {
      const headings = [
        ScrubberHeading(title: 'Intro', level: 1, ratio: 0.05),
        ScrubberHeading(title: 'Methods', level: 2, ratio: 0.50),
      ];
      expect(TouchScrollScrubber.resolveHeadingAtRatio(headings, 0.0)?.title, 'Intro');
      expect(TouchScrollScrubber.resolveHeadingAtRatio(headings, 0.45)?.title, 'Intro');
      expect(TouchScrollScrubber.resolveHeadingAtRatio(headings, 0.50)?.title, 'Methods');
    });

    test('computeMetrics, computeRatioFromPointerY, and resolveShape align with Tauri', () {
      expect(
        TouchScrollScrubber.computeMetrics(
          scrollOffset: 0,
          maxScrollExtent: 20,
          viewportExtent: 400,
          trackHeight: 300,
        ).scrollable,
        isFalse,
      );

      final mid = TouchScrollScrubber.computeMetrics(
        scrollOffset: 500,
        maxScrollExtent: 1000,
        viewportExtent: 400,
        trackHeight: 300,
        minThumbHeight: 40,
      );
      expect(mid.scrollable, isTrue);
      expect(mid.ratio, closeTo(0.5, 0.0001));
      expect(mid.percent, 50);
      expect(mid.thumbTop, closeTo(130.0, 0.0001));

      expect(
        TouchScrollScrubber.computeRatioFromPointerY(
          pointerY: 250,
          trackTop: 100,
          trackHeight: 300,
          thumbHeight: 60,
          grabOffset: 30,
        ),
        closeTo(0.5, 0.0001),
      );
      expect(
        TouchScrollScrubber.computeRatioFromPointerY(
          pointerY: 500,
          trackTop: 100,
          trackHeight: 300,
          thumbHeight: 60,
          grabOffset: 30,
        ),
        1.0,
      );

      expect(
        TouchScrollScrubber.resolveShape(MobileThemeId.m3Expressive, ScrollScrubberShape.auto),
        ScrollScrubberShape.m3Burst,
      );
      expect(
        TouchScrollScrubber.resolveShape(MobileThemeId.paper, ScrollScrubberShape.auto),
        ScrollScrubberShape.squircle,
      );
      expect(
        TouchScrollScrubber.resolveShape(MobileThemeId.dark, ScrollScrubberShape.auto),
        ScrollScrubberShape.orb,
      );
    });
  });

  group('TouchScrollScrubber Widget Behavior', () {
    testWidgets('starts hidden without vertical track and never blocks right-edge taps', (tester) async {
      final scrollCtrl = ScrollController();
      addTearDown(scrollCtrl.dispose);
      var edgeTapCount = 0;

      await tester.pumpWidget(
        _wrapWithTheme(
          SizedBox(
            width: 380,
            height: 600,
            child: TouchScrollScrubberOverlay(
              scrollController: scrollCtrl,
              scrubberSettings: const ScrollScrubberSettingsModel(),
              onHaptic: (_) {},
              documentText: '# 第一章\n\n内容',
              child: ListView(
                controller: scrollCtrl,
                children: [
                  Align(
                    alignment: Alignment.topRight,
                    child: SizedBox(
                      width: 64,
                      height: 48,
                      child: ElevatedButton(
                        key: const Key('edge-btn'),
                        onPressed: () => edgeTapCount++,
                        child: const Text('Edge'),
                      ),
                    ),
                  ),
                  for (var i = 0; i < 30; i++)
                    SizedBox(height: 60, child: Text('Item $i')),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(_handleOpacity(tester), 0.0);
      expect(_pillOpacity(tester), 0.0);

      // No full-height vertical track container should be present
      final narrowTracks = tester.widgetList<Container>(find.byType(Container)).where((c) {
        final constraints = c.constraints;
        return constraints != null && constraints.maxWidth == 3.0;
      });
      expect(narrowTracks, isEmpty);

      await tester.tap(find.byKey(const Key('edge-btn')));
      await tester.pump();
      expect(edgeTapCount, 1);
    });

    testWidgets('fades in both handle and heading pill on scroll and auto-fades after 2s idle', (tester) async {
      final scrollCtrl = ScrollController();
      addTearDown(scrollCtrl.dispose);

      final docText = [
        '# 引言',
        for (var i = 0; i < 40; i++) '引言段落 $i',
        '\\section{方法论}',
        for (var i = 0; i < 40; i++) '方法段落 $i',
      ].join('\n');

      await tester.pumpWidget(
        _wrapWithTheme(
          SizedBox(
            width: 380,
            height: 600,
            child: TouchScrollScrubberOverlay(
              scrollController: scrollCtrl,
              scrubberSettings: const ScrollScrubberSettingsModel(),
              onHaptic: (_) {},
              documentText: docText,
              child: ListView.builder(
                controller: scrollCtrl,
                itemCount: 50,
                itemBuilder: (_, i) => SizedBox(height: 50, child: Text('Line $i')),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(_handleOpacity(tester), 0.0);

      scrollCtrl.jumpTo(400);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));

      expect(_handleOpacity(tester), 1.0);
      expect(_pillOpacity(tester), 1.0);
      expect(find.text('引言'), findsOneWidget);

      // Still visible before 2s
      await tester.pump(const Duration(milliseconds: 1500));
      expect(_handleOpacity(tester), 1.0);
      expect(_pillOpacity(tester), 1.0);

      // Auto-fades out after 2s total idle
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 400));
      expect(_handleOpacity(tester), 0.0);
      expect(_pillOpacity(tester), 0.0);
    });

    testWidgets('dragging pauses 2s timer, scrolls container with haptics, and restarts timer on release',
        (tester) async {
      final scrollCtrl = ScrollController();
      addTearDown(scrollCtrl.dispose);
      final haptics = <HapticPattern>[];

      final docText = [
        '# 第一章 引言',
        for (var i = 0; i < 40; i++) '段落 $i',
        '第二章 实验与评估',
        for (var i = 0; i < 40; i++) '实验 $i',
      ].join('\n');

      await tester.pumpWidget(
        _wrapWithTheme(
          SizedBox(
            width: 380,
            height: 600,
            child: TouchScrollScrubberOverlay(
              scrollController: scrollCtrl,
              scrubberSettings: const ScrollScrubberSettingsModel(),
              onHaptic: haptics.add,
              documentText: docText,
              child: ListView.builder(
                controller: scrollCtrl,
                itemCount: 60,
                itemBuilder: (_, i) => SizedBox(height: 50, child: Text('Row $i')),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      scrollCtrl.jumpTo(100);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(_handleOpacity(tester), 1.0);

      final handleCenter = tester.getCenter(find.byType(ScrubberHandleGlyph));
      final gesture = await tester.startGesture(handleCenter);
      await tester.pump();
      await gesture.moveBy(const Offset(0, 260));
      await tester.pump();

      expect(scrollCtrl.offset, greaterThan(400));
      expect(find.text('第二章 实验与评估'), findsOneWidget);
      expect(haptics, contains(HapticPattern.light));
      expect(haptics, contains(HapticPattern.selection));

      // Timer must remain paused while still dragging past 3s
      await tester.pump(const Duration(seconds: 3));
      expect(_handleOpacity(tester), 1.0);
      expect(_pillOpacity(tester), 1.0);

      // Releasing restarts the 2s timer
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1500));
      expect(_handleOpacity(tester), 1.0);

      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 400));
      expect(_handleOpacity(tester), 0.0);
      expect(_pillOpacity(tester), 0.0);
    });

    testWidgets('tapping outside the handle dismisses scrubber early and lets tap reach underlying UI',
        (tester) async {
      final scrollCtrl = ScrollController();
      addTearDown(scrollCtrl.dispose);
      var tapped = false;

      await tester.pumpWidget(
        _wrapWithTheme(
          SizedBox(
            width: 380,
            height: 600,
            child: TouchScrollScrubberOverlay(
              scrollController: scrollCtrl,
              scrubberSettings: const ScrollScrubberSettingsModel(),
              onHaptic: (_) {},
              documentText: '# 第一章\n\n内容',
              child: ListView.builder(
                controller: scrollCtrl,
                itemCount: 40,
                itemBuilder: (_, i) => i == 4
                    ? ListTile(
                        key: const Key('target-row'),
                        title: const Text('Tap Target'),
                        onTap: () => tapped = true,
                      )
                    : SizedBox(height: 55, child: Text('Row $i')),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      scrollCtrl.jumpTo(120);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(_handleOpacity(tester), 1.0);

      await tester.tap(find.byKey(const Key('target-row')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(tapped, isTrue);
      expect(_handleOpacity(tester), 0.0);
      expect(_pillOpacity(tester), 0.0);
    });

    testWidgets('ScrubberSectionAnchor reads topmost visible card title as ListView scrolls',
        (tester) async {
      final scrollCtrl = ScrollController();
      addTearDown(scrollCtrl.dispose);

      await tester.pumpWidget(
        _wrapWithTheme(
          SizedBox(
            width: 380,
            height: 500,
            child: TouchScrollScrubberOverlay(
              scrollController: scrollCtrl,
              scrubberSettings: const ScrollScrubberSettingsModel(),
              onHaptic: (_) {},
              fallbackTitle: '默认标题',
              child: ListView.builder(
                controller: scrollCtrl,
                itemCount: 15,
                itemBuilder: (_, i) => ScrubberSectionAnchor(
                  title: '卡片标题 #$i',
                  child: SizedBox(height: 120, child: Text('Card body $i')),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      scrollCtrl.jumpTo(370);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));

      expect(find.descendant(of: find.byType(ScrubberLabelPill), matching: find.text('卡片标题 #3')),
          findsOneWidget);

      await tester.pump(const Duration(milliseconds: 2100));
    });

    testWidgets('SettingsModal and SidebarPanel scroll with TouchScrollScrubberOverlay without errors',
        (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('arcvault_scrubber_test_');
      SharedPreferences.setMockInitialValues({
        WorkspaceStorage.onboardingKey: true,
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );

      late final AppController controller;
      addTearDown(() {
        controller.dispose();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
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
      });

      final tokens = controller.themeTokens;

      // 1. SettingsModal Touch & Sync tab renders live preview and scrolls cleanly
      await tester.pumpWidget(
        MaterialApp(
          theme: tokens.toMaterialTheme(),
          home: SettingsModal(
            controller: controller,
            initialTab: SettingsTab.device,
            onOpenSync: () {},
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(TouchScrollScrubberOverlay), findsOneWidget);
      expect(find.byType(ScrubberLabelPill), findsWidgets);

      final listFinder = find.descendant(
        of: find.byType(SettingsModal),
        matching: find.byType(ListView),
      ).last;
      await tester.drag(listFinder, const Offset(0, -250));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(milliseconds: 2100));

      // 2. SidebarPanel renders and scrolls with TouchScrollScrubberOverlay
      await tester.pumpWidget(
        MaterialApp(
          theme: tokens.toMaterialTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 600,
              child: SidebarPanel(
                controller: controller,
                isDrawer: false,
                onImportPicked: () async {},
                onOpenVaultLock: () {},
                onOpenTrash: () {},
                onOpenSync: () {},
                onOpenCameraScan: () {},
                onOpenShareIntake: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(TouchScrollScrubberOverlay), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dragging handle tracks finger 1:1 without slop jump or runaway acceleration',
        (tester) async {
      final scrollCtrl = ScrollController();
      addTearDown(scrollCtrl.dispose);

      await tester.pumpWidget(
        _wrapWithTheme(
          SizedBox(
            width: 380,
            height: 600,
            child: TouchScrollScrubberOverlay(
              scrollController: scrollCtrl,
              scrubberSettings: const ScrollScrubberSettingsModel(),
              onHaptic: (_) {},
              documentText: '# 第一章\n\n内容',
              child: ListView.builder(
                controller: scrollCtrl,
                itemCount: 80,
                itemBuilder: (_, i) => SizedBox(height: 50, child: Text('Row $i')),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      scrollCtrl.jumpTo(300);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(_handleOpacity(tester), 1.0);

      final initialCenter = tester.getCenter(find.byType(ScrubberHandleGlyph));
      // Grab near the bottom edge of the handle (offset +14 from center) to test grabOffset
      final startPos = initialCenter + const Offset(0, 14);
      final gesture = await tester.startGesture(startPos);
      await tester.pump();

      // Move down by +30px in 6 small 5px increments
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(0, 5));
        await tester.pump();
      }

      final afterMoveCenter = tester.getCenter(find.byType(ScrubberHandleGlyph));
      final deltaY = afterMoveCenter.dy - initialCenter.dy;
      expect(deltaY, greaterThanOrEqualTo(24.0));
      expect(deltaY, lessThanOrEqualTo(36.0));

      await gesture.up();
      await tester.pump();

      // Tapping/releasing the handle without dragging must also restart the 2s fade-out timer
      final tapCenter = tester.getCenter(find.byType(ScrubberHandleGlyph));
      final tapGesture = await tester.startGesture(tapCenter);
      await tester.pump(const Duration(milliseconds: 2500));
      expect(_handleOpacity(tester), 1.0);
      await tapGesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 2100));
      await tester.pump(const Duration(milliseconds: 400));
      expect(_handleOpacity(tester), 0.0);
    });
  });
}
