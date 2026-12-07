import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:renthub_flutter/features/live/local_ai_evidence_panel.dart';
import 'package:renthub_flutter/core/theme/app_theme.dart';
import 'dart:async';
import 'package:renthub_flutter/features/live/admin_item_assessment_panel.dart';
import 'package:renthub_flutter/features/live/live_renthub_controller.dart';
import 'gemini_item_review_test.dart' as vision;
import 'booking_case_usability_test.dart' as fixture;

class _LocalApi extends vision.VisionApi {
  final local = Completer<dynamic>();
  int localCalls = 0;
  @override
  Future<dynamic> request(String method, String path, {Object? body}) {
    if (path.endsWith('/local-assessment')) {
      localCalls++;
      return local.future;
    }
    return super.request(method, path, body: body);
  }
}

void main() {
  for (final width in [360.0, 390.0, 1024.0, 1440.0]) {
    testWidgets('admin immediately shows CNN, YOLO and Grad-CAM at $width',
        (t) async {
      await t.binding.setSurfaceSize(Size(width, 1000));
      addTearDown(() => t.binding.setSurfaceSize(null));
      const picture =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
      await t.pumpWidget(MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
              body: SingleChildScrollView(
                  child: LocalAiEvidencePanel(
                      showModelEvidence: true,
                      photos: const [],
                      verification: const {
                'extracted_fields': {
                  'images': [
                    {
                      'imageIndex': 0,
                      'annotatedImageJpeg': picture,
                      'detections': [
                        {'label': 'camera', 'confidence': .92}
                      ],
                      'attributeCnn': {
                        'status': 'ready',
                        'object': {
                          'label': 'camera',
                          'confidence': .91,
                          'supported': true
                        },
                        'shapes': [
                          {'label': 'rectangular', 'confidence': .85}
                        ],
                        'gradCam': [
                          {
                            'head': 'object',
                            'label': 'camera',
                            'imageJpeg': picture
                          }
                        ]
                      }
                    }
                  ]
                }
              })))));
      await t.pumpAndSettle();
      expect(find.text('CNN: camera \u00b7 91.0%'), findsOneWidget);
      expect(find.text('CNN Shape: rectangular \u00b7 85.0%'), findsOneWidget);
      expect(find.text('YOLO: camera \u00b7 92.0%'), findsOneWidget);
      final boxes = find.byWidgetPredicate((widget) =>
          widget is Image && widget.semanticLabel == 'YOLO bounding boxes');
      expect(boxes, findsOneWidget);
      expect(
          find.byWidgetPredicate((widget) =>
              widget is Image && widget.semanticLabel == 'Grad-CAM: camera'),
          findsOneWidget);
      await t.ensureVisible(boxes);
      await t
          .tap(find.ancestor(of: boxes, matching: find.byType(InkWell)).first);
      await t.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await t.tap(find.byTooltip('Close photo'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('admin local action loads once and account change hides evidence',
      (tester) async {
    final api = _LocalApi()..value = {'state': 'not_required'};
    final controller = LiveRentHubController(api)..profile = vision.admin;
    addTearDown(controller.dispose);
    await tester.pumpWidget(fixture.host(
        const Scaffold(
            body: SingleChildScrollView(
                child: AdminItemAssessmentPanel(record: {
          'publicId': 'l-camera',
          'category': 'Devices',
          'images': ['one', 'two', 'three'],
          'itemVisionReview': {'state': 'not_required'}
        }))),
        controller: controller));
    await tester.pumpAndSettle();
    final button = find.widgetWithText(OutlinedButton, 'Check photos');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    expect(api.localCalls, 1);
    expect(find.text('Checking photos…'), findsOneWidget);
    api.local.complete({
      'itemVerification': {
        'extracted_fields': {
          'localDecision': {
            'status': 'local_evidence_sufficient',
            'fallbackRequired': false
          },
          'attributeModel': {'status': 'ready'},
          'images': [
            {
              'imageIndex': 0,
              'attributeCnn': {
                'status': 'ready',
                'object': {
                  'label': 'camera',
                  'confidence': .9,
                  'supported': true
                }
              }
            }
          ]
        }
      },
      'itemVisionReview': {'state': 'not_required'}
    });
    await tester.pumpAndSettle();
    expect(find.text('Possible item: camera'), findsOneWidget);
    controller.profile = fixture.owner;
    controller.notifyListeners();
    await tester.pumpAndSettle();
    expect(
        find.text('Assessment unavailable for this account.'), findsOneWidget);
    expect(find.text('Possible item: camera'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  for (final width in [360.0, 390.0]) {
    testWidgets('local evidence precedes supplementary findings at $width',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
              body: SingleChildScrollView(
            child: LocalAiEvidencePanel(
                category: 'Devices',
                photos: const [],
                verification: const {
                  'extracted_fields': {
                    'localDecision': {
                      'status': 'local_evidence_sufficient',
                      'fallbackRequired': false,
                      'warnings': []
                    },
                    'attributeModel': {'status': 'not_trained'},
                    'images': [
                      {
                        'imageIndex': 0,
                        'attributeCnn': {'status': 'not_trained'},
                        'imageRiskScore': .8,
                        'detections': [
                          {
                            'label': 'camera',
                            'confidence': .9,
                            'source': 'configured_item_model',
                            'modelVersion': 'test-fixture',
                            'matchesCategory': true
                          }
                        ]
                      }
                    ],
                  }
                },
                fallback: const {
                  'state': 'not_required',
                  'fallbackStatus': 'not_required'
                }),
          ))));
      expect(find.text('Photo checks complete'), findsOneWidget);
      expect(find.text('AI item assessment'), findsNothing);
      expect(find.textContaining('Gemini'), findsNothing);
      expect(find.text('Possible item: camera'), findsOneWidget);
      await tester.tap(find.text('Photo 1'));
      await tester.pumpAndSettle();
      expect(find.text('Photo needs closer review.'), findsOneWidget);
      await tester.ensureVisible(find.text('Model evidence'));
      await tester.tap(find.text('Model evidence'));
      await tester.pumpAndSettle();
      expect(find.text('Object details model not trained.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('unknown optional attributes do not become hardcoded predictions',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: LocalAiEvidencePanel(photos: [], verification: {
      'extracted_fields': {
        'images': [
          {
            'imageIndex': 0,
            'attributeCnn': {'status': 'unavailable'},
            'detections': []
          }
        ]
      }
    }, fallback: {
      'fallbackStatus': 'disabled',
      'routing': {
        'fallbackReasons': ['attribute_model_not_trained']
      }
    })))));
    expect(find.textContaining('Gemini'), findsNothing);
    expect(find.text('Item type not established'), findsOneWidget);
    expect(find.text('screen · 100.0%'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
