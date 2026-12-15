import 'package:flutter_test/flutter_test.dart';
import 'package:hakimi_vocab/main.dart';

void main() {
  testWidgets('HakimiVocab app smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const HakimiVocabApp());
    expect(find.text('HakimiVocab'), findsWidgets);
  });
}
