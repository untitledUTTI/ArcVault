import 'package:arcvault_mobile/core/quick_format.dart';
import 'package:arcvault_mobile/models/archive_models.dart';
import 'package:arcvault_mobile/theme/arc_theme.dart';
import 'package:arcvault_mobile/widgets/mobile_quick_format_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('applyQuickFormatEdit', () {
    test('wraps and unwraps inline selection in Markdown', () {
      final wrapped = applyQuickFormatEdit(
        'hello world',
        6,
        11,
        QuickFormatCommandId.bold,
        EditorFormat.markdown,
      );
      expect(wrapped.text, 'hello **world**');
      expect(wrapped.selectionStart, 8);
      expect(wrapped.selectionEnd, 13);

      final unwrapped = applyQuickFormatEdit(
        wrapped.text,
        wrapped.selectionStart,
        wrapped.selectionEnd,
        QuickFormatCommandId.bold,
        EditorFormat.markdown,
      );
      expect(unwrapped.text, 'hello world');
      expect(unwrapped.selectionStart, 6);
      expect(unwrapped.selectionEnd, 11);
    });

    test('toggles and replaces headings at line start', () {
      final h2 = applyQuickFormatEdit(
        'Title\nNext',
        2,
        2,
        QuickFormatCommandId.h2,
        EditorFormat.markdown,
      );
      expect(h2.text, '## Title\nNext');

      final h3 = applyQuickFormatEdit(
        h2.text,
        5,
        5,
        QuickFormatCommandId.h3,
        EditorFormat.markdown,
      );
      expect(h3.text, '### Title\nNext');

      final off = applyQuickFormatEdit(
        h3.text,
        5,
        5,
        QuickFormatCommandId.h3,
        EditorFormat.markdown,
      );
      expect(off.text, 'Title\nNext');
    });

    test('adapts to LaTeX mode and generates tableGrid', () {
      final bold = applyQuickFormatEdit(
        'text',
        0,
        4,
        QuickFormatCommandId.bold,
        EditorFormat.latex,
      );
      expect(bold.text, r'\textbf{text}');

      final mdTable = applyQuickFormatEdit(
        'Before',
        6,
        6,
        QuickFormatCommandId.tableGrid,
        EditorFormat.markdown,
        options: const QuickFormatOptions(rows: 3, cols: 2),
      );
      expect(
        mdTable.text,
        'Before\n| 列1 | 列2 |\n| --- | --- |\n|   |   |\n|   |   |',
      );
    });
  });

  group('MobileQuickFormatBar', () {
    Widget buildBar({
      required bool showFormatCategories,
      void Function(QuickFormatCommandId, QuickFormatOptions)? onApplyFormat,
    }) {
      final theme = ArcThemeTokens.fromSettings(const AppSettingsModel());
      return MaterialApp(
        theme: ThemeData(extensions: [theme]),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: MobileQuickFormatBar(
              isZh: true,
              keyboardDocked: showFormatCategories,
              showFormatCategories: showFormatCategories,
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
              onApplyFormat: onApplyFormat,
              onToggleFormat: () {},
              onToggleSplitPreview: () {},
              onOpenAnnotations: () {},
              onTogglePhrasebank: () {},
              onOpenCameraScan: () {},
              onSaveMilestone: () {},
              onHaptic: (_) {},
            ),
          ),
        ),
      );
    }

    testWidgets('hides format categories when keyboard is closed', (tester) async {
      await tester.pumpWidget(buildBar(showFormatCategories: false));
      expect(find.text('格式'), findsNothing);
      expect(find.text('标题'), findsNothing);
      expect(find.text('表/公式'), findsNothing);
      expect(find.text('预览'), findsOneWidget);
    });

    testWidgets('shows categories when keyboard open and opens secondary popover',
        (tester) async {
      QuickFormatCommandId? executedCmd;
      QuickFormatOptions? executedOpts;

      await tester.pumpWidget(
        buildBar(
          showFormatCategories: true,
          onApplyFormat: (cmd, opts) {
            executedCmd = cmd;
            executedOpts = opts;
          },
        ),
      );

      expect(find.text('格式'), findsOneWidget);
      expect(find.text('标题'), findsOneWidget);
      expect(find.text('表/公式'), findsOneWidget);

      await tester.tap(find.text('格式'));
      await tester.pumpAndSettle();

      expect(find.text('粗体'), findsOneWidget);
      expect(find.text('斜体'), findsOneWidget);

      await tester.tap(find.text('粗体'));
      await tester.pumpAndSettle();

      expect(executedCmd, QuickFormatCommandId.bold);
      expect(find.text('粗体'), findsNothing);

      await tester.tap(find.text('表/公式'));
      await tester.pumpAndSettle();
      expect(find.text('插入 3 × 3 表格'), findsOneWidget);
      expect(find.text('行内公式'), findsOneWidget);

      await tester.tap(find.text('行内公式'));
      await tester.pumpAndSettle();
      expect(executedCmd, QuickFormatCommandId.inlineMath);
      expect(executedOpts?.rows, 3);
    });
  });
}
