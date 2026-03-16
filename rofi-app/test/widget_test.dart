import 'package:flutter_test/flutter_test.dart';
import 'package:rofi_app/main.dart';

void main() {
  testWidgets('app smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const RofiApp());
  });
}
