import 'package:flutter_test/flutter_test.dart';
import 'package:billiard_cashier/main.dart';

void main() {
  testWidgets('PinLoginScreen renders SAMR Biliard', (WidgetTester tester) async {
    await tester.pumpWidget(const BilliardCashierApp());
    expect(find.text('Tozalash'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
  });
}
