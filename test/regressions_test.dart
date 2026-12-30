import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:expenses_tracker/main.dart';
import 'package:expenses_tracker/auth.dart';
import 'package:expenses_tracker/database/database_helper.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });
  Future<void> wait(WidgetTester tester, [int n = 8]) async {
    for (var i = 0; i < n; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }
  Future<void> start(WidgetTester tester) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('bug');
      await DatabaseHelper.instance.close();
      await databaseFactory.setDatabasesPath(dir.path);
    });
    await tester.pumpWidget(const ExpenseTrackerApp());
    await wait(tester, 14);
  }
  Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('keyboard keeps the login field focused', (tester) async {
    await start(tester);
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    EditableTextState field() => tester.state<EditableTextState>(find.byType(EditableText).first);
    final before = field();
    expect(before.widget.focusNode.hasFocus, isTrue);
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    addTearDown(tester.view.resetViewInsets);
    await tester.pump(const Duration(milliseconds: 300));
    expect(field().widget.focusNode.hasFocus, isTrue, reason: 'focus was lost when the keyboard opened');
    await stop(tester);
  });

  testWidgets('saving income with the keyboard open does not crash', (tester) async {
    tester.view.physicalSize = const Size(1800, 2700);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('bug');
      await DatabaseHelper.instance.close();
      await databaseFactory.setDatabasesPath(dir.path);
      await Auth.register('ram', 'test-pass');
    });
    await tester.pumpWidget(const ExpenseTrackerApp());
    await wait(tester, 14);
    await tester.tap(find.byIcon(Icons.savings_rounded));
    await wait(tester, 3);
    await tester.enterText(find.byType(TextField).at(0), 'Pay');
    await tester.enterText(find.byType(TextField).at(1), '100');
    tester.view.viewInsets = const FakeViewPadding(bottom: 700);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.text('Save income'));
    await tester.pump();
    await tester.tap(find.text('Save income'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(milliseconds: 30));
    tester.view.resetViewInsets(); // the keyboard closes while the sheet slides away
    await tester.pump(const Duration(milliseconds: 30));
    await wait(tester, 4);
    expect(tester.takeException(), isNull);
    await stop(tester);
  });
}
