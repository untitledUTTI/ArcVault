import 'dart:io';

import 'package:arcvault_mobile/models/archive_models.dart';
import 'package:arcvault_mobile/state/app_controller.dart';
import 'package:arcvault_mobile/theme/arc_theme.dart';
import 'package:arcvault_mobile/widgets/modals/trash_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'TrashModal supports permanent deletion of a specific item and emptying all trashed items',
    (tester) async {
      final tempDir =
          Directory.systemTemp.createTempSync('arcvault_trash_purge_test_');
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      SharedPreferences.setMockInitialValues({
        'arcvault_onboarding_completed': true,
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );

      final controller = AppController();
      for (var i = 0; i < 40 && !controller.isReady; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(controller.isReady, isTrue);

      controller.createBlankDocument();
      final docA = controller.activeDoc!;
      controller.createBlankDocument();
      final docB = controller.activeDoc!;
      controller.createBlankDocument();
      final docC = controller.activeDoc!;

      // Active non-trashed doc cannot be permanently deleted
      expect(controller.permanentlyDeleteFromTrash(docC.id), 0);

      controller.moveToTrash(docA.id);
      controller.moveToTrash(docB.id);
      expect(controller.trashedDocuments.length, 2);

      final tokens = ArcThemeTokens.fromSettings(const AppSettingsModel());
      await tester.pumpWidget(
        MaterialApp(
          theme: tokens.toMaterialTheme(),
          home: Scaffold(
            body: TrashModal(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(Key('arc_trash_delete_${docA.id}')), findsOneWidget);
      expect(find.byKey(Key('arc_trash_delete_${docB.id}')), findsOneWidget);

      // Permanently delete specific item A
      await tester.tap(find.byKey(Key('arc_trash_delete_${docA.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('arc_trash_confirm_delete_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(Key('arc_trash_delete_${docA.id}')), findsNothing);
      expect(find.byKey(Key('arc_trash_delete_${docB.id}')), findsOneWidget);
      expect(controller.trashedDocuments.map((d) => d.id).toList(), [docB.id]);
      expect(controller.branchesForDoc(docA.id), isEmpty);
      expect(controller.snapshotsForDoc(docA.id), isEmpty);

      // Empty all remaining items in Trash
      await tester.tap(find.byKey(const Key('arc_trash_empty_all_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('arc_trash_confirm_delete_btn')));
      await tester.pumpAndSettle();

      expect(controller.trashedDocuments, isEmpty);
      expect(controller.branchesForDoc(docB.id), isEmpty);
      expect(controller.snapshotsForDoc(docB.id), isEmpty);
      expect(find.text('回收站当前为空'), findsOneWidget);
      expect(controller.activeSpaceDocuments.any((d) => d.id == docC.id), isTrue);

      await tester.pump(const Duration(seconds: 4));
      controller.dispose();
    },
  );
}
