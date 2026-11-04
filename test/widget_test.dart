import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/main.dart';

void main() {
  testWidgets('App shows login screen when not signed in',
      (WidgetTester tester) async {
    await tester.pumpWidget(const HuddleApp());
    await tester.pumpAndSettle();

    expect(find.text('Huddle'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
  });
}