import '../../../domain/models/mcp_models.dart';

/// Builds compact A2UI v0.8 surface specs sent through MCP `studio_render_ui`
/// so the server validates, caches, and serves canonical A2UI v0.8 payloads.
class StudioA2uiSurfaceBuilder {
  const StudioA2uiSurfaceBuilder._();

  static List<Map<String, dynamic>> signedOutWelcome(String surfaceId) {
    return <Map<String, dynamic>>[
      <String, dynamic>{
        'surfaceUpdate': <String, dynamic>{
          'surfaceId': surfaceId,
          'components': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'root',
              'component': <String, dynamic>{
                'Card': <String, dynamic>{'child': 'col'},
              },
            },
            <String, dynamic>{
              'id': 'col',
              'component': <String, dynamic>{
                'Column': <String, dynamic>{
                  'children': <String, dynamic>{
                    'explicitList': <String>['h', 'sub', 'btn'],
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 'h',
              'component': <String, dynamic>{
                'Text': <String, dynamic>{
                  'usageHint': 'h3',
                  'text': <String, dynamic>{
                    'literalString': 'AI Kit Studio · MCP + A2UI',
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 'sub',
              'component': <String, dynamic>{
                'Text': <String, dynamic>{
                  'usageHint': 'caption',
                  'text': <String, dynamic>{
                    'literalString':
                        'Server-driven native A2UI workspace powered by MCP v2 (studio_render_ui + KV/RAM cache). Sign in once in your browser.',
                  },
                },
              },
            },
            <String, dynamic>{
              'id': 'btn',
              'component': <String, dynamic>{
                'Button': <String, dynamic>{
                  'primary': true,
                  'label': 'Sign in with Browser',
                  'action': <String, dynamic>{'name': 'sign_in_mcp'},
                },
              },
            },
          ],
        },
      },
      <String, dynamic>{
        'beginRendering': <String, dynamic>{'surfaceId': surfaceId, 'root': 'root'},
      },
    ];
  }

  static List<Map<String, dynamic>> workspace(
    String surfaceId, {
    required List<Map<String, dynamic>> orgs,
    required List<Map<String, dynamic>> workItems,
  }) {
    final itemIds = <String>[];
    final components = <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'root',
        'component': <String, dynamic>{
          'Column': <String, dynamic>{
            'children': <String, dynamic>{
              'explicitList': <String>['header-card', 'items-card'],
            },
          },
        },
      },
      <String, dynamic>{
        'id': 'header-card',
        'component': <String, dynamic>{
          'Card': <String, dynamic>{'child': 'header-col'},
        },
      },
      <String, dynamic>{
        'id': 'header-col',
        'component': <String, dynamic>{
          'Column': <String, dynamic>{
            'children': <String, dynamic>{
              'explicitList': <String>['title', 'meta', 'actions'],
            },
          },
        },
      },
      <String, dynamic>{
        'id': 'title',
        'component': <String, dynamic>{
          'Text': <String, dynamic>{
            'usageHint': 'h3',
            'text': <String, dynamic>{'literalString': 'Studio Workspace'},
          },
        },
      },
      <String, dynamic>{
        'id': 'meta',
        'component': <String, dynamic>{
          'Text': <String, dynamic>{
            'usageHint': 'caption',
            'text': <String, dynamic>{
              'literalString':
                  '${orgs.length} organization(s) · ${workItems.length} recent work item(s) · Server-driven A2UI v0.8',
            },
          },
        },
      },
      <String, dynamic>{
        'id': 'actions',
        'component': <String, dynamic>{
          'Row': <String, dynamic>{
            'children': <String, dynamic>{
              'explicitList': <String>['btn-items', 'btn-projects', 'btn-tools'],
            },
          },
        },
      },
      _actionButton(
        'btn-items',
        'Work Items',
        'load_view',
        const <String, dynamic>{'view': 'work_items'},
        primary: true,
      ),
      _actionButton(
        'btn-projects',
        'Projects',
        'load_view',
        const <String, dynamic>{'view': 'projects'},
      ),
      _actionButton(
        'btn-tools',
        'MCP Tools',
        'load_view',
        const <String, dynamic>{'view': 'tools'},
      ),
    ];

    if (workItems.isEmpty) {
      itemIds.add('empty-items');
      components.add(<String, dynamic>{
        'id': 'empty-items',
        'component': <String, dynamic>{
          'Text': <String, dynamic>{
            'usageHint': 'caption',
            'text': <String, dynamic>{'literalString': 'No active work items returned.'},
          },
        },
      });
    } else {
      for (var i = 0; i < workItems.length; i += 1) {
        final item = workItems[i];
        final cid = 'wi-$i';
        itemIds.add(cid);
        final state = (item['state'] ?? item['status'] ?? 'open').toString();
        final label = (item['title'] ?? item['id'] ?? 'Work Item').toString();
        components.add(<String, dynamic>{
          'id': cid,
          'component': <String, dynamic>{
            'Text': <String, dynamic>{
              'text': <String, dynamic>{'literalString': '[$state] $label'},
            },
          },
        });
      }
    }

    components.addAll(<Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'items-card',
        'component': <String, dynamic>{
          'Card': <String, dynamic>{'child': 'items-col'},
        },
      },
      <String, dynamic>{
        'id': 'items-col',
        'component': <String, dynamic>{
          'Column': <String, dynamic>{
            'children': <String, dynamic>{'explicitList': itemIds},
          },
        },
      },
    ]);

    return _envelope(surfaceId, components);
  }

  static List<Map<String, dynamic>> listCard(
    String surfaceId, {
    required String heading,
    required List<String> rows,
    String emptyText = 'No items found.',
  }) {
    final ids = <String>['head'];
    final components = <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'head',
        'component': <String, dynamic>{
          'Text': <String, dynamic>{
            'usageHint': 'h3',
            'text': <String, dynamic>{'literalString': heading},
          },
        },
      },
    ];
    if (rows.isEmpty) {
      ids.add('empty');
      components.add(<String, dynamic>{
        'id': 'empty',
        'component': <String, dynamic>{
          'Text': <String, dynamic>{
            'usageHint': 'caption',
            'text': <String, dynamic>{'literalString': emptyText},
          },
        },
      });
    } else {
      for (var i = 0; i < rows.length; i += 1) {
        final id = 'row-$i';
        ids.add(id);
        components.add(<String, dynamic>{
          'id': id,
          'component': <String, dynamic>{
            'Text': <String, dynamic>{
              'text': <String, dynamic>{'literalString': rows[i]},
            },
          },
        });
      }
    }
    components.addAll(<Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'root',
        'component': <String, dynamic>{
          'Card': <String, dynamic>{'child': 'col'},
        },
      },
      <String, dynamic>{
        'id': 'col',
        'component': <String, dynamic>{
          'Column': <String, dynamic>{
            'children': <String, dynamic>{'explicitList': ids},
          },
        },
      },
    ]);
    return _envelope(surfaceId, components);
  }

  static List<Map<String, dynamic>> toolsCard(
    String surfaceId,
    List<McpToolDescriptor> tools, {
    String? heading,
  }) {
    return listCard(
      surfaceId,
      heading: heading ?? 'MCP v2 Operations (${tools.length})',
      rows: tools
          .map(
            (t) => '• ${t.name} [${t.area}] — ${t.description.split('\n').first}',
          )
          .toList(growable: false),
      emptyText: 'No matching MCP operations found.',
    );
  }

  static List<Map<String, dynamic>> execResult(
    String toolName,
    String output, {
    required bool isError,
  }) {
    return _envelope(
      'studio-exec-result',
      <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'root',
          'component': <String, dynamic>{
            'Card': <String, dynamic>{'child': 'col'},
          },
        },
        <String, dynamic>{
          'id': 'col',
          'component': <String, dynamic>{
            'Column': <String, dynamic>{
              'children': <String, dynamic>{
                'explicitList': <String>['h', 'code'],
              },
            },
          },
        },
        <String, dynamic>{
          'id': 'h',
          'component': <String, dynamic>{
            'Text': <String, dynamic>{
              'usageHint': 'h3',
              'text': <String, dynamic>{
                'literalString': isError ? 'Error · $toolName' : 'Result · $toolName',
              },
            },
          },
        },
        <String, dynamic>{
          'id': 'code',
          'component': <String, dynamic>{
            'CodeBlock': <String, dynamic>{
              'code': output,
              'language': 'json',
            },
          },
        },
      ],
    );
  }

  static List<Map<String, dynamic>> _envelope(
    String surfaceId,
    List<Map<String, dynamic>> components,
  ) {
    return <Map<String, dynamic>>[
      <String, dynamic>{
        'surfaceUpdate': <String, dynamic>{
          'surfaceId': surfaceId,
          'components': components,
        },
      },
      <String, dynamic>{
        'beginRendering': <String, dynamic>{'surfaceId': surfaceId, 'root': 'root'},
      },
    ];
  }

  static Map<String, dynamic> _actionButton(
    String id,
    String label,
    String actionName,
    Map<String, dynamic> ctx, {
    bool primary = false,
  }) {
    return <String, dynamic>{
      'id': id,
      'component': <String, dynamic>{
        'Button': <String, dynamic>{
          'primary': primary,
          'label': label,
          'action': <String, dynamic>{
            'name': actionName,
            'context': ctx.entries
                .map(
                  (e) => <String, dynamic>{
                    'key': e.key,
                    'value': <String, dynamic>{'literalString': e.value.toString()},
                  },
                )
                .toList(growable: false),
          },
        },
      },
    };
  }
}
