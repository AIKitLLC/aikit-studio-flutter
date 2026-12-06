import 'package:aikit_studio_flutter/domain/models/agul_models.dart';
import 'package:aikit_studio_flutter/ui/core/agul/agul_renderer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('resolveJsonPointer resolves nested objects and array indices', () {
    final data = <String, dynamic>{
      'metrics': <String, dynamic>{'freeSlots': '2 / 3'},
      'items': <String>['alpha', 'beta'],
    };
    expect(resolveJsonPointer(data, '/metrics/freeSlots'), '2 / 3');
    expect(resolveJsonPointer(data, '/items/1'), 'beta');
    expect(resolveJsonPointer(data, '/missing/path'), isNull);
  });

  testWidgets('AgulSchemaForm renders x-agul choice-cards and submits nested payload',
      (tester) async {
    Map<String, dynamic>? submitted;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AgulSchemaForm(
              schema: const <String, dynamic>{
                'type': 'object',
                'properties': <String, dynamic>{
                  'query': <String, dynamic>{
                    'type': 'object',
                    'required': <String>['project'],
                    'properties': <String, dynamic>{
                      'project': <String, dynamic>{
                        'type': 'string',
                        'title': 'Project ID',
                      },
                      'mode': <String, dynamic>{
                        'type': 'string',
                        'title': 'Mode',
                        'x-agul-widget': 'choice-cards',
                        'x-agul-choices': <Map<String, String>>[
                          {'value': 'fast', 'label': 'Fast'},
                          {'value': 'deep', 'label': 'Deep'},
                        ],
                      },
                    },
                  },
                },
              },
              initialValues: const <String, dynamic>{
                'query.project': 'proj-1',
                'query.mode': 'fast',
              },
              submitLabel: 'Execute',
              onSubmit: (payload) => submitted = payload,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Deep'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Execute'));
    await tester.pumpAndSettle();

    expect(submitted, <String, dynamic>{
      'query': <String, dynamic>{'project': 'proj-1', 'mode': 'deep'},
    });
  });

  testWidgets('AgulResultView renders official widgets and skips hidden/unknown nodes',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AgulResultView(
              nodes: const <AgulViewNode>[
                AgulViewNode(widget: 'headline', bind: '/title'),
                AgulViewNode(widget: 'score-meter', bind: '/score', label: 'Health'),
                AgulViewNode(widget: 'metric', bind: '/slots', label: 'Slots', hidden: true),
                AgulViewNode(widget: 'future-unknown-widget', bind: '/title'),
                AgulViewNode(widget: 'tips', bind: '/tips', label: 'Tips'),
              ],
              data: const <String, dynamic>{
                'title': 'All Schedules Green',
                'score': 92,
                'slots': '3/3',
                'tips': <String>['Avoid autoStart:true on 4h sweeps'],
              },
            ),
          ),
        ),
      ),
    );

    expect(find.text('All Schedules Green'), findsOneWidget);
    expect(find.text('92 / 100'), findsOneWidget);
    expect(find.text('Avoid autoStart:true on 4h sweeps'), findsOneWidget);
    expect(find.text('Slots'), findsNothing);
  });
}
