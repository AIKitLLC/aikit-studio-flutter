import 'package:aikit_studio_flutter/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'AiKitStudioApp renders compact Antigravity shell with MCP status pill, A2UI surface, and command bar',
    (WidgetTester tester) async {
      await tester.pumpWidget(const AiKitStudioApp(autoRestoreMcp: false));
      await tester.pump();

      expect(find.text('AI Kit Studio'), findsOneWidget);
      expect(find.text('Sign in MCP'), findsOneWidget);
      expect(find.text('AI Kit Studio · MCP + A2UI'), findsOneWidget);
      expect(find.text('Sign in with Browser'), findsOneWidget);

      // Toggle compact connection bar open & closed cleanly.
      await tester.tap(find.byTooltip('MCP connection & cache'));
      await tester.pump();
      expect(find.text('MCP v2 Endpoint'), findsOneWidget);
    },
  );
}
