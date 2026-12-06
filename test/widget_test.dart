import 'package:aikit_studio_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('AiKitStudioApp navigates across all 5 workspaces cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const AiKitStudioApp(autoRestoreMcp: false));
    await tester.pumpAndSettle();

    // Tab 0: 2-Way Studio Drive & Fleet (AGUL + A2UI)
    expect(find.text('AI Kit Studio'), findsOneWidget);
    expect(
      find.textContaining('2-Way Studio Drive & Fleet Node'),
      findsOneWidget,
    );
    expect(find.textContaining('Live AGUL Telemetry'), findsOneWidget);
    expect(find.text('Drive with AGY ACP (Local)'), findsWidgets);
    expect(find.text('Enable Fleet Node'), findsOneWidget);

    // Tab 1: ACP Chat (with MCP-in-ACP toggle)
    await tester.tap(find.text('ACP Chat'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Local ACP Runtime'), findsOneWidget);
    expect(find.textContaining('Attach Studio MCP v2'), findsOneWidget);

    // Tab 2: MCP v2 Explorer
    await tester.tap(find.text('MCP v2').first);
    await tester.pumpAndSettle();
    expect(find.text('Sign in with AI Kit Studio'), findsOneWidget);
    expect(find.text('get_work_items'), findsWidgets);

    // Tab 3: AGUL Renderer
    await tester.tap(find.text('AGUL UI'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dogfood Loop Health'), findsOneWidget);
    expect(find.text('Evaluate AGUL View'), findsOneWidget);

    // Tab 4: A2UI Surfaces
    await tester.tap(find.text('A2UI'));
    await tester.pumpAndSettle();
    expect(
      find.text('Confirm Project WHY for Desktop AI Provider'),
      findsOneWidget,
    );
    expect(find.text('Confirm WHY & Drive'), findsOneWidget);

    // Trigger an A2UI userAction and verify it logs the envelope
    await tester.tap(find.text('Confirm WHY & Drive'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Emitted `userAction` Events (1)'), findsOneWidget);
  });
}
