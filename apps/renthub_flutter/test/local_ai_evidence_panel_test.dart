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
    final button = find.widgetWithText(OutlinedButton, 'Run local assessment');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    expect(api.localCalls, 1);
    expect(find.text('Assessing locally…'), findsOneWidget);
    api.local.complete({
      'itemVerification': {
        'extracted_fields': {
          'attributeModel': {
            'status': 'ready',
            'modelVersion': 'fixture-version'
          }
        }
      },
      'itemVisionReview': {'state': 'not_required'}
    });
    await tester.pumpAndSettle();
    expect(find.text('Version: fixture-version'), findsOneWidget);
    controller.profile = fixture.owner;
    controller.notifyListeners();
    await tester.pumpAndSettle();
    expect(
        find.text('Assessment unavailable for this account.'), findsOneWidget);
    expect(find.text('Version: fixture-version'), findsNothing);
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
      expect(find.text('AI item assessment'), findsOneWidget);
      expect(find.text('Attribute model not trained'), findsOneWidget);
      final local = tester.getTopLeft(find.text('AI item assessment')).dy;
      final fallback =
          tester.getTopLeft(find.text('Gemini supplementary assessment')).dy;
      expect(local, lessThan(fallback));
      expect(
          find.textContaining('Not required. Local models provided sufficient'),
          findsOneWidget);
      expect(find.textContaining('Elevated risk'), findsOneWidget);
      expect(find.textContaining('missing parts or damage'), findsOneWidget);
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
    expect(find.textContaining('Fallback reason: attribute model not trained'),
        findsOneWidget);
    expect(find.textContaining('No confident detection'), findsOneWidget);
    expect(find.text('screen · 100.0%'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
