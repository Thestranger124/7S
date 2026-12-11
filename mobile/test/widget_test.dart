import 'package:flutter_test/flutter_test.dart';
import 'package:seven_stars/main.dart';

void main() {
  testWidgets('7*Stars app launches', (WidgetTester tester) async {
    await tester.pumpWidget(const SevenStarsApp());
    expect(find.byType(SevenStarsApp), findsOneWidget);
  });
}
