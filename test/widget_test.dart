import 'package:aikit_studio_flutter/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'AiKitStudioApp opens on Chat & A2UI with MCP auto-approve and navigates all 5 tabs',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const AiKitStudioApp(autoRestoreMcp: false));
    await tester.pumpAndSettle();

    // Tab 0: Chat-First Proactive Dynamic A2UI Workspace
    expect(find.text('AI Kit Studio'), findsOneWidget);
    expect(find.textContaining('Local ACP Runtime'), findsOneWidget);
    expect(find.text('Auto-Approve All'), findsOneWidget);
    expect(find.text('Proactive A2UI'), findsOneWidget);
    expect(find.text('Main Copilot'), findsOneWidget);
    expect(find.text('New Thread'), findsOneWidget);
    expect(find.text('Propose Config'), findsOneWidget);
    expect(find.text('Propose OPS'), findsOneWidget);
    expect(find.text('Propose UI'), findsOneWidget);

    // Inline A2UI card in chat live-mutates the Flutter app UI on click
    final emeraldBtn = find.text('Apply Emerald OPS UI');
    await tester.ensureVisible(emeraldBtn);
    await tester.pumpAndSettle();
    await tester.tap(emeraldBtn);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Applied dynamic A2UI UI upgrade'),
      findsOneWidget,
    );

    // Tab 1: 2-Way Studio Drive & Fleet
    await tester.tap(find.text('Drive'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('2-Way Studio Drive & Fleet Node'),
      findsOneWidget,
    );
    expect(find.textContaining('Live AGUL Telemetry'), findsOneWidget);
    expect(find.text('Server-First (0 tok)'), findsOneWidget);
    expect(find.text('Start on Server'), findsWidgets);
    expect(find.text('Drive Parallel (3/3)'), findsOneWidget);
    expect(find.text('Drive with AGY ACP (Local)'), findsWidgets);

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
    expect(find.textContaining('Emitted `userAction` Events (2)'), findsOneWidget);
  });
}
