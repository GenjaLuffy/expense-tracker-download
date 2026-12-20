import 'package:flutter_test/flutter_test.dart';
import 'package:expenses_tracker/main.dart';

void main() {
  test('cash groups thousands and keeps two decimals', () {
    expect(cash(0), 'रु. 0.00');
    expect(cash(1234.5), 'रु. 1,234.50');
    expect(cash(1234567.891), 'रु. 1,234,567.89');
    expect(cash(-1500), '-रु. 1,500.00');
  });

  test('fmt pads day and month', () {
    expect(fmt(DateTime(2026, 1, 5)), '05/01/2026');
  });
}
