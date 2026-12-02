
import 'package:flutter_test/flutter_test.dart';
import 'package:expenses_tracker/main.dart';

void main() {
  testWidgets('Expense Tracker app launches', (WidgetTester tester) async {
    await tester.pumpWidget(const ExpenseTrackerApp());

    expect(find.text('Luffy Taro'), findsOneWidget);
  });
}
