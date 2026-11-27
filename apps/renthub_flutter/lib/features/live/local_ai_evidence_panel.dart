import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import 'live_listing_image.dart';

Map _map(dynamic value) => value is Map ? value : const {};
List<Map> _rows(dynamic value) =>
    value is List ? value.whereType<Map>().toList() : const [];
String _words(dynamic value) =>
    '${value ?? 'Not assessed'}'.replaceAll('_', ' ');
String _score(dynamic value) =>
    value is num && value.isFinite && value >= 0 && value <= 1
        ? '${(value * 100).toStringAsFixed(1)}%'
        : 'Unavailable';

/// Separately attributed evidence. Reading this widget never starts inference.
class LocalAiEvidencePanel extends StatelessWidget {
  const LocalAiEvidencePanel(
      {super.key,
      required this.verification,
      required this.photos,
      this.fallback = const {},
      this.category = '',
      this.showFallback = true,
      this.selectedPhotoIndex});
  final Map verification, fallback;
  final List<String> photos;
  final String category;
  final bool showFallback;
  final int? selectedPhotoIndex;

  @override
  Widget build(BuildContext context) {
    final fields = _map(
        verification['extracted_fields'] ?? verification['extractedFields']);
    final decision = _map(fields['localDecision']);
    final model = _map(fields['attributeModel']);
    final images = _rows(fields['images']);
    final warnings = {
      ...(decision['warnings'] as List? ?? const []),
      ...(verification['risk_indicators'] as List? ?? const []),
    }.toList();
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _section(context, 'AI item assessment', Icons.fact_check_outlined, [
            Text(
                decision['status'] == 'local_evidence_sufficient'
                    ? 'Local evidence sufficient'
                    : 'Administrator review needed',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
                'Selected category: ${category.isEmpty ? _words(fields['expectedCategory']) : category}'),
            Text('Assessment: ${_words(decision['status'])}'),
            for (final warning in warnings)
              Text(_words(warning),
                  style: const TextStyle(color: AppColors.warning)),
            const SizedBox(height: 8),
            const Text(
                'Confidence describes a model prediction. It is not model accuracy or proof of authenticity. Administrator approval is required.'),
            if (fields['assessedAt'] != null)
              Text('Assessed: ${fields['assessedAt']}'),
            if (fields['localInferenceMs'] != null)
              Text('Local inference: ${fields['localInferenceMs']} ms'),
          ]),
          if (images.isEmpty)
            _section(
                context, 'CNN attribute recognition', Icons.memory_outlined, [
              const Text(
                  'Attribute model not trained or no assessment is available.'),
            ]),
          for (final image in images)
            if (selectedPhotoIndex == null ||
                image['imageIndex'] == selectedPhotoIndex)
              _photo(context, image),
          _section(context, 'Model evidence and limitations',
              Icons.science_outlined, [
            Text(
                'Attribute CNN: ${model['status'] == 'not_trained' ? 'Attribute model not trained' : _words(model['status'])}'),
            if (model['modelVersion'] != null)
              Text('Version: ${model['modelVersion']}'),
            if (_map(model['evaluation']).isNotEmpty) ...[
              Text(
                  'Independent evaluation: ${_words(_map(model['evaluation'])['scope'])}'),
              Text(
                  'Object test accuracy: ${_score(_map(_map(model['evaluation'])['object'])['accuracy'])}'),
              Text(
                  'Test images: ${_map(_map(model['evaluation'])['object'])['samples'] ?? 'Unavailable'}'),
            ],
            if (model['supportedTypes'] is List)
              Text(
                  'Types with training and evaluation evidence: ${(model['supportedTypes'] as List).length} / 83'),
            if (fields['syntheticRiskOnly'] == true)
              const Text(
                  'The photo-risk CNN has synthetic-only evaluation; performance on real listing photos is not established.'),
            ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Routing and model details'),
                children: [
                  SelectableText(const JsonEncoder.withIndent('  ').convert({
                    'models': _map(fields['models']),
                    'routing': decision,
                  })),
                ]),
          ]),
          if (showFallback) GeminiSupplementaryEvidence(review: fallback),
          const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                  'Next: review the feedback and edit the listing or replace unsuitable photos before submitting for administrator approval.')),
        ]);
  }

  Widget _photo(BuildContext context, Map image) {
    final cnn = _map(image['attributeCnn']);
    final object = _map(cnn['object']);
    final number =
        image['imageIndex'] is num ? (image['imageIndex'] as num).toInt() : -1;
    final detections = _rows(image['detections']);
    final risk = image['imageRiskScore'];
    return _section(context, 'Photo ${number + 1}', Icons.photo_outlined, [
      Text('CNN attribute recognition',
          style: Theme.of(context).textTheme.titleSmall),
      Text(cnn['status'] == 'not_trained'
          ? 'Attribute model not trained'
          : 'Inference: ${_words(cnn['status'])}'),
      if (object.isNotEmpty)
        Text(
            'Object: ${_words(object['label'])} · ${_score(object['confidence'])}${object['supported'] == true ? '' : ' · Not independently evaluated'}'),
      for (final entry in const {
        'colours': 'Colours',
        'shapes': 'Shapes',
        'elements': 'Visible elements'
      }.entries) ...[
        const SizedBox(height: 8),
        Text(entry.value, style: Theme.of(context).textTheme.labelLarge),
        if (_rows(cnn[entry.key]).isEmpty)
          const Text('Not assessed or no confident prediction.'),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final row in _rows(cnn[entry.key]))
            Chip(
                label: Text(
                    '${_words(row['label'])} · ${_score(row['confidence'])}'))
        ]),
      ],
      const SizedBox(height: 8),
      const Text(
          'Unseen or obscured parts are not evidence of missing parts or damage.'),
      if (cnn['inputCropJpeg'] is String) ...[
        Text(cnn['status'] == 'ready'
            ? 'Actual CNN input crop'
            : 'Prepared crop · CNN did not run'),
        _EvidenceImage(encoded: cnn['inputCropJpeg'], label: 'CNN input crop'),
        Text(
            'Crop source: ${_words(cnn['cropSource'])}. Foreground: ${_words(cnn['foregroundStatus'])}.'),
        const Text(
            'Foreground separation is approximate. Colour predictions are withheld when it cannot be established.'),
      ],
      ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Grad-CAM explanation'),
          children: [
            const Text(
                'Grad-CAM highlights regions influencing this CNN prediction. It does not prove authenticity or precisely locate components.'),
            Text('Status: ${_words(cnn['gradCamStatus'])}'),
            for (final row in _rows(cnn['gradCam'])) ...[
              Text('${_words(row['head'])}: ${_words(row['label'])}'),
              if (row['imageJpeg'] is String)
                _EvidenceImage(
                    encoded: row['imageJpeg'],
                    label: 'Grad-CAM ${row['label']}'),
            ],
          ]),
      const Divider(),
      Text('YOLO object detection',
          style: Theme.of(context).textTheme.titleSmall),
      Text('Category evidence: ${_words(image['objectEvidenceStatus'])}'),
      for (final row in detections)
        Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
                '${_words(row['label'])} · ${_score(row['confidence'])}\n${_words(row['source'])} · ${row['modelVersion'] ?? row['version'] ?? 'Version unavailable'}\n${row['matchesCategory'] == true ? 'Compatible general object type' : 'Different object label; review context'}')),
      if (detections.isEmpty)
        const Text(
            'No confident detection. This alone does not establish a category mismatch.'),
      ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Original and YOLO image evidence'),
          children: [
            if (number >= 0 && number < photos.length) ...[
              const Text('Original uploaded image'),
              SizedBox(
                  height: 220,
                  child: LiveListingImage(
                      reference: photos[number],
                      label: 'Original listing photo ${number + 1}',
                      publicPhoto: true,
                      fit: BoxFit.contain)),
            ],
            if (image['annotatedImageJpeg'] is String) ...[
              const Text(
                  'YOLO detections mapped to original image coordinates'),
              _EvidenceImage(
                  encoded: image['annotatedImageJpeg'],
                  label: 'YOLO annotated photo ${number + 1}'),
            ],
            for (final row in detections)
              if (row['boundingBox'] is List)
                Text('${row['label']} normalized box: ${row['boundingBox']}'),
          ]),
      const Divider(),
      Text('Photo-risk CNN', style: Theme.of(context).textTheme.titleSmall),
      Text(risk is num
          ? 'Learned risk signal: ${_score(risk)}${risk >= .65 ? ' · Elevated risk' : ''}'
          : 'Photo risk not assessed'),
      const Text(
          'A photo-risk signal does not prove manipulation, authenticity, ownership or condition.'),
    ]);
  }

  Widget _section(BuildContext context, String title, IconData icon,
          List<Widget> children) =>
      Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(children: [
                      Icon(icon, color: AppColors.primary),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(title,
                              style: Theme.of(context).textTheme.titleMedium))
                    ]),
                    const SizedBox(height: 12),
                    ...children,
                  ])));
}

class _EvidenceImage extends StatelessWidget {
  const _EvidenceImage({required this.encoded, required this.label});
  final String encoded, label;
  @override
  Widget build(BuildContext context) {
    try {
      if (encoded.length > 600000) {
        return const Text('Evidence image is too large.');
      }
      return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Image.memory(base64Decode(encoded),
              height: 224,
              fit: BoxFit.contain,
              semanticLabel: label,
              gaplessPlayback: true,
              errorBuilder: (_, error, stack) =>
                  const Text('Evidence image unavailable.')));
    } on FormatException {
      return const Text('Evidence image unavailable.');
    }
  }
}

class GeminiSupplementaryEvidence extends StatelessWidget {
  const GeminiSupplementaryEvidence({super.key, required this.review});
  final Map review;
  @override
  Widget build(BuildContext context) {
    final reasons =
        _map(review['routing'])['fallbackReasons'] as List? ?? const [];
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Gemini supplementary assessment',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(review['fallbackStatus'] == 'not_required' ||
                          review['state'] == 'not_required'
                      ? 'Not required. Local models provided sufficient assessment evidence.'
                      : 'Status: ${_words(review['fallbackStatus'] ?? review['state'])}'),
                  for (final reason in reasons)
                    Text('Fallback reason: ${_words(reason)}'),
                  if (review['reason'] != null &&
                      review['state'] != 'not_required')
                    Text(_words(review['reason'])),
                  if (review['state'] == 'ready') ...[
                    const Text(
                        'Supplementary findings do not replace local warnings or administrator review.'),
                    for (final row in _rows(
                        _map(review['observations'])['photo_findings'])) ...[
                      Text('Photo ${row['photo']}'),
                      for (final text in [
                        ...(row['observations'] as List? ?? const []),
                        ...(row['concerns'] as List? ?? const [])
                      ])
                        Text('$text'),
                    ],
                  ],
                ])));
  }
}
