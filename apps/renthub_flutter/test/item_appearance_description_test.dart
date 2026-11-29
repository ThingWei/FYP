import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:renthub_flutter/core/theme/app_theme.dart';
import 'package:renthub_flutter/features/live/local_ai_evidence_panel.dart';

Widget appearanceHost(Map cnn,
        {double scale = 1,
        Map decision = const {},
        Map description = const {},
        List<Map> detections = const []}) =>
    MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
                body: SingleChildScrollView(
                    child: LocalAiEvidencePanel(
                        photos: const [],
                        selectedPhotoIndex: 0,
                        verification: {
                          'extracted_fields': {
                            'localDecision': decision,
                            'images': [
                              {
                                'imageIndex': 0,
                                'attributeCnn': cnn,
                                'visibleDescription': description,
                                'detections': detections
                              }
                            ]
                          }
                        })))));

const observed = {
  'status': 'ready',
  'foregroundStatus': 'estimated',
  'attributeChecks': {
    'colour': 'identified',
    'shape': 'identified',
    'element': 'identified'
  },
  'colours': [
    {'label': 'black', 'confidence': .9, 'state': 'visible'}
  ],
  'shapes': [
    {'label': 'rectangular', 'confidence': .85, 'state': 'visible'}
  ],
  'elements': [
    {'label': 'screen', 'confidence': .92, 'state': 'visible'},
    {'label': 'buttons', 'confidence': .88, 'state': 'visible'}
  ],
};

void main() {
  testWidgets(
      'local descriptions fill appearance without model names or false CNN attribution',
      (tester) async {
    await tester.pumpWidget(appearanceHost(const {
      'status': 'ready',
      'attributeChecks': {
        'colour': 'not_trained',
        'shape': 'not_trained',
        'element': 'not_trained'
      }
    }, description: const {
      'status': 'ready',
      'source': 'local_pretrained_caption',
      'colours': ['black'],
      'shapes': ['circular'],
      'elements': ['earcups', 'headband'],
      'caption': 'PRIVATE raw model output',
      'modelVersion': 'PRIVATE model name'
    }));
    await tester.pumpAndSettle();
    expect(find.text('Black'), findsOneWidget);
    expect(find.text('Circular'), findsOneWidget);
    expect(find.text('Earcups, headband'), findsOneWidget);
    expect(find.text('This model checks item type only.'), findsNothing);
    expect(find.textContaining('PRIVATE'), findsNothing);
  });

  testWidgets('description failure preserves previously available appearance',
      (tester) async {
    await tester.pumpWidget(appearanceHost(observed, description: const {
      'status': 'unavailable',
      'colours': ['wrong stale colour']
    }));
    await tester.pumpAndSettle();
    expect(find.text('Black'), findsOneWidget);
    expect(find.textContaining('wrong stale'), findsNothing);
  });

  testWidgets(
      'available descriptions without an explicit trait stay unidentified',
      (tester) async {
    await tester.pumpWidget(appearanceHost(const {
      'status': 'not_trained'
    }, description: const {
      'status': 'ready',
      'colours': [],
      'shapes': [],
      'elements': []
    }));
    await tester.pumpAndSettle();
    expect(find.text('Not identified'), findsNWidgets(3));
    expect(find.text('Appears'), findsNothing);
  });
  testWidgets('one server headline replaces the mixed detector guesses',
      (tester) async {
    await tester.pumpWidget(appearanceHost(const {
      'status': 'ready'
    }, decision: const {
      'views': [
        {
          'imageIndex': 0,
          'itemSummary': {'status': 'possible', 'label': 'headphones'}
        }
      ]
    }, detections: const [
      {'label': 'banana', 'confidence': .2},
      {'label': 'screwdriver', 'confidence': .3}
    ]));
    await tester.pumpAndSettle();
    expect(find.text('Possible item: headphones'), findsOneWidget);
    expect(find.textContaining('Possible item: headphones,'), findsNothing);
    await tester.tap(find.text('Model evidence'));
    await tester.pumpAndSettle();
    expect(find.text('YOLO: banana · 20.0%'), findsOneWidget);
  });
  testWidgets(
      'disagreement stays neutral and legacy records show only one guess',
      (tester) async {
    const cnn = {
      'status': 'ready',
      'object': {'label': 'headphones', 'confidence': .9, 'supported': true}
    };
    await tester.pumpWidget(appearanceHost(cnn, decision: const {
      'views': [
        {
          'imageIndex': 0,
          'itemSummary': {'status': 'needs_review'}
        }
      ]
    }));
    await tester.pumpAndSettle();
    expect(find.text('Item type needs review'), findsOneWidget);
    expect(find.textContaining('Possible item:'), findsNothing);
    await tester.pumpWidget(appearanceHost(cnn, detections: const [
      {'label': 'headphones', 'confidence': .91},
      {'label': 'banana', 'confidence': .1}
    ]));
    await tester.pumpAndSettle();
    expect(find.text('Possible item: headphones'), findsOneWidget);
  });
  for (final width in [360.0, 390.0, 1024.0, 1440.0]) {
    for (final scale in [1.0, 1.8]) {
      testWidgets('appearance labels and description at $width scale $scale',
          (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(appearanceHost(observed, scale: scale));
        await tester.pumpAndSettle();
        expect(find.text('Visible characteristics'), findsOneWidget);
        expect(
            find.text(
                'Appears black and rectangular. Visible parts: screen, buttons.'),
            findsOneWidget);
        for (final text in [
          'Colour',
          'Black',
          'Shape',
          'Rectangular',
          'Visible parts',
          'Screen, buttons'
        ]) {
          expect(find.text(text), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
      'object-only checks explain empty fields without inventing values',
      (tester) async {
    await tester.pumpWidget(appearanceHost(const {
      'status': 'ready',
      'attributeChecks': {
        'colour': 'not_trained',
        'shape': 'not_trained',
        'element': 'not_trained'
      }
    }));
    await tester.pumpAndSettle();
    expect(find.text('This model checks item type only.'), findsOneWidget);
    expect(find.text('Not identified'), findsNWidgets(3));
    expect(find.textContaining('Appears'), findsNothing);
    expect(find.text('Black'), findsNothing);
  });

  testWidgets('legacy confident arrays remain readable without new statuses',
      (tester) async {
    await tester.pumpWidget(appearanceHost({
      ...observed,
      'attributeChecks': null,
    }));
    await tester.pumpAndSettle();
    expect(find.text('Black'), findsOneWidget);
    expect(find.text('Rectangular'), findsOneWidget);
  });

  testWidgets('foreground failure suppresses stale colour and explains it',
      (tester) async {
    await tester.pumpWidget(appearanceHost({
      ...observed,
      'foregroundStatus': 'not_established',
      'attributeChecks': {
        'colour': 'foreground_unavailable',
        'shape': 'identified',
        'element': 'identified'
      }
    }));
    await tester.pumpAndSettle();
    expect(find.text('Not clear in this photo'), findsOneWidget);
    expect(find.text('Black'), findsNothing);
    expect(find.textContaining('Appears rectangular.'), findsOneWidget);
  });

  testWidgets(
      'unavailable checks and invalid entries never become descriptions',
      (tester) async {
    await tester
        .pumpWidget(appearanceHost({...observed, 'status': 'unavailable'}));
    await tester.pumpAndSettle();
    expect(find.text('Not available'), findsNWidgets(3));
    expect(find.textContaining('Appears'), findsNothing);
    await tester.pumpWidget(appearanceHost({
      ...observed,
      'colours': [
        {'label': 'black', 'confidence': double.nan},
        {'label': 'white', 'confidence': .9, 'state': 'absent'},
        {'label': 'red', 'confidence': -1},
        {'label': '', 'confidence': .9}
      ],
      'shapes': [],
      'elements': [],
    }));
    await tester.pumpAndSettle();
    expect(find.text('Not identified'), findsNWidgets(3));
    expect(find.textContaining('Appears'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('explicit unsupported labels are not described', (tester) async {
    await tester.pumpWidget(appearanceHost({
      ...observed,
      'supportedAttributes': {'colour': [], 'shape': [], 'element': []}
    }));
    await tester.pumpAndSettle();
    expect(find.text('Not identified'), findsNWidgets(3));
    expect(find.textContaining('Appears'), findsNothing);
  });
}
