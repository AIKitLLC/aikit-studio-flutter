import 'package:aikit_studio_flutter/domain/models/a2ui_models.dart';
import 'package:aikit_studio_flutter/ui/core/a2ui/a2ui_surface_renderer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('A2uiSurfaceRenderer binds dataModelUpdate and emits userAction',
      (tester) async {
    final store = A2uiSurfaceStore();
    store.applyMessage(<String, dynamic>{
      'surfaceUpdate': <String, dynamic>{
        'surfaceId': 's1',
        'components': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'root',
            'component': <String, dynamic>{
              'Column': <String, dynamic>{
                'children': <String, dynamic>{
                  'explicitList': <String>['heading', 'confirm'],
                },
              },
            },
          },
          <String, dynamic>{
            'id': 'heading',
            'component': <String, dynamic>{
              'Text': <String, dynamic>{
                'text': <String, dynamic>{'path': '/headline'},
                'usageHint': 'h2',
              },
            },
          },
          <String, dynamic>{
            'id': 'confirm',
            'component': <String, dynamic>{
              'Button': <String, dynamic>{
                'primary': true,
                'label': 'Approve WHY',
                'action': <String, dynamic>{
                  'name': 'approve_why',
                  'context': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'key': 'choice',
                      'value': <String, dynamic>{'path': '/choice'},
                    },
                  ],
                },
              },
            },
          },
        ],
      },
    });
    store.applyMessage(<String, dynamic>{
      'dataModelUpdate': <String, dynamic>{
        'surfaceId': 's1',
        'contents': <Map<String, dynamic>>[
          <String, dynamic>{'key': 'headline', 'valueString': 'Pick Project WHY'},
          <String, dynamic>{'key': 'choice', 'valueString': 'option-1'},
        ],
      },
    });
    store.applyMessage(<String, dynamic>{
      'beginRendering': <String, dynamic>{'surfaceId': 's1', 'root': 'root'},
    });

    A2uiUserAction? emitted;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: A2uiSurfaceRenderer(
            surface: store.renderingSurfaces.single,
            onUserAction: (action) => emitted = action,
          ),
        ),
      ),
    );

    expect(find.text('Pick Project WHY'), findsOneWidget);
    await tester.tap(find.text('Approve WHY'));
    await tester.pumpAndSettle();

    expect(emitted, isNotNull);
    expect(emitted!.name, 'approve_why');
    expect(emitted!.surfaceId, 's1');
    expect(emitted!.context['choice'], 'option-1');

    // deleteSurface removes it cleanly
    store.applyMessage(<String, dynamic>{
      'deleteSurface': <String, dynamic>{'surfaceId': 's1'},
    });
    expect(store.renderingSurfaces, isEmpty);
  });
}
