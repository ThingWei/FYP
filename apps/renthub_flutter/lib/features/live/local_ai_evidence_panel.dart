import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import 'live_photo_widgets.dart';

Map _map(dynamic value) => value is Map ? value : const {};
List<Map> _rows(dynamic value) =>
    value is List ? value.whereType<Map>().toList() : const [];
String _words(dynamic value) =>
    '${value ?? 'Unavailable'}'.replaceAll('_', ' ');
String _score(dynamic value) =>
    value is num && value.isFinite && value >= 0 && value <= 1
        ? '${(value * 100).toStringAsFixed(1)}%'
        : 'Unavailable';

/// Saved CNN/YOLO evidence belongs to Photo checks, not a second assessment.
/// Reading it never runs models or contacts Gemini.
class LocalAiEvidencePanel extends StatelessWidget {
  const LocalAiEvidencePanel(
      {super.key,
      required this.verification,
      required this.photos,
      this.fallback = const {},
      this.category = '',
      this.showFallback = false,
      this.showModelEvidence = false,
      this.selectedPhotoIndex});
  final Map verification, fallback;
  final List<String> photos;
  final String category;
  final bool showFallback;
  final bool showModelEvidence;
  final int? selectedPhotoIndex;

  @override
  Widget build(BuildContext context) {
    final fields = _map(
        verification['extracted_fields'] ?? verification['extractedFields']);
    final decision = _map(fields['localDecision']);
    final images = _rows(fields['images']);
    final warnings = (decision['warnings'] as List? ?? const []);
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
              decision['status'] == 'local_evidence_sufficient'
                  ? 'Photo checks complete'
                  : 'Review needed',
              style: Theme.of(context).textTheme.titleMedium),
          if (warnings.contains('confident_category_mismatch'))
            const Padding(
                padding: EdgeInsets.only(top: 8),
                child:
                    Text('The detected item differs from the selected type.')),
          if (warnings.contains('elevated_photo_risk'))
            const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Some photos need closer review.')),
          if (images.isEmpty)
            const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Photo checks are not available yet.')),
          for (final image in images)
            if (selectedPhotoIndex == null ||
                image['imageIndex'] == selectedPhotoIndex)
              _photo(context, image, decision),
          const SizedBox(height: 8),
          Text(
              'Photo checks support administrator review; they do not prove authenticity.',
              style: Theme.of(context).textTheme.bodySmall),
        ]);
  }

  Widget _photo(BuildContext context, Map image, Map decision) {
    final cnn = _map(image['attributeCnn']),
        object = _map(_map(image['attributeCnn'])['object']);
    final detections = _rows(image['detections']);
    final number =
        image['imageIndex'] is num ? (image['imageIndex'] as num).toInt() : -1;
    final risk = image['imageRiskScore'];
    final quality = _map(image['quality']);
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      initiallyExpanded:
          selectedPhotoIndex != null || showModelEvidence && number == 0,
      leading: const Icon(Icons.photo_outlined, color: AppColors.primary),
      title: Text('Photo ${number + 1}'),
      subtitle: Text(_itemHeadline(image, decision)),
      children: [
        Align(
            alignment: Alignment.centerLeft,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (quality['isBlurry'] == true)
                    const Text('The photo is blurred.'),
                  if (quality['isTooDark'] == true)
                    const Text('The photo is too dark.'),
                  if (quality['isTooBright'] == true)
                    const Text('The photo is too bright.'),
                  if (image['photoContext'] is Map &&
                      image['photoContext']['status'] == 'needs_review')
                    const Text(
                        'A screen, document or unclear view may affect this result.'),
                  if (risk is num && risk.isFinite && risk >= .65)
                    const Text('Photo needs closer review.'),
                  _AppearanceDetails(
                      cnn: cnn, description: _map(image['visibleDescription'])),
                  ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      initiallyExpanded: showModelEvidence,
                      title: const Text('Model evidence'),
                      children: [
                        if (cnn['status'] == 'not_trained')
                          const Text('Object details model not trained.'),
                        if (cnn['status'] == 'unavailable')
                          const Text('Object details could not be checked.'),
                        if (object.isNotEmpty)
                          Text(
                              'CNN: ${_words(object['label'])} · ${_score(object['confidence'])}'),
                        for (final head in const {
                          'colours': 'Colour',
                          'shapes': 'Shape',
                          'elements': 'Visible parts'
                        }.entries)
                          for (final prediction in _rows(cnn[head.key]))
                            Text(
                                'CNN ${head.value}: ${_words(prediction['label'])} · ${_score(prediction['confidence'])}'),
                        for (final row in detections.take(5))
                          Text(
                              'YOLO: ${_words(row['label'])} · ${_score(row['confidence'])}'),
                        if (_map(verification['extracted_fields'] ??
                                    verification['extractedFields'])[
                                'syntheticRiskOnly'] ==
                            true)
                          const Text(
                              'Photo-risk performance on real listing photos is not established.'),
                        if (image['annotatedImageJpeg'] is String)
                          _EvidenceImage(
                              encoded: image['annotatedImageJpeg'],
                              label: 'YOLO bounding boxes'),
                        if (showModelEvidence &&
                            image['annotatedImageJpeg'] is! String)
                          const Text(
                              'YOLO image not saved. Check photos to refresh it.'),
                        if (cnn['inputCropJpeg'] is String)
                          _EvidenceImage(
                              encoded: cnn['inputCropJpeg'],
                              label: cnn['status'] == 'ready'
                                  ? 'CNN input'
                                  : 'Prepared item crop'),
                        if (_rows(cnn['gradCam']).isNotEmpty) ...[
                          const Text(
                              'Highlights show areas used by the model.'),
                          for (final row in _rows(cnn['gradCam']))
                            if (row['imageJpeg'] is String)
                              _EvidenceImage(
                                  encoded: row['imageJpeg'],
                                  label: 'Grad-CAM: ${_words(row['label'])}'),
                        ],
                        if (showModelEvidence && _rows(cnn['gradCam']).isEmpty)
                          const Text(
                              'Grad-CAM is not available for this photo.'),
                      ]),
                ]))
      ],
    );
  }
}

String _itemHeadline(Map image, Map decision) {
  final view = _rows(decision['views']).firstWhere(
      (row) => row['imageIndex'] == image['imageIndex'],
      orElse: () => const {});
  final summary = _map(view['itemSummary']);
  if (summary['status'] == 'needs_review' ||
      view['agreement'] == 'disagree' ||
      _map(image['photoContext'])['status'] == 'needs_review') {
    return 'Item type needs review';
  }
  if (summary['status'] == 'possible' &&
      summary['label'] is String &&
      (summary['label'] as String).trim().isNotEmpty) {
    return 'Possible item: ${_words(summary['label'])}';
  }
  if (summary.isNotEmpty) return 'Item type not established';
  // Older records have no server headline. Use one confidence-gated guess,
  // never concatenate all candidates or pick one to fit the listing category.
  final limits = _map(decision['thresholds']);
  bool confident(Map row, dynamic cutoff, double fallback) {
    final value = row['confidence'];
    final threshold =
        cutoff is num && cutoff.isFinite && cutoff > 0 && cutoff <= 1
            ? cutoff
            : fallback;
    return row['label'] is String &&
        (row['label'] as String).trim().isNotEmpty &&
        value is num &&
        value.isFinite &&
        value >= threshold &&
        value <= 1;
  }

  final cnn = _map(image['attributeCnn']);
  final obj = _map(cnn['object']);
  final candidates = _rows(image['detections'])
      .where((row) => confident(row, limits['yolo'], .65))
      .toList()
    ..sort(
        (a, b) => (b['confidence'] as num).compareTo(a['confidence'] as num));
  final yolo = candidates.isEmpty ? const {} : candidates.first;
  final hasCnn = cnn['status'] == 'ready' &&
      obj['supported'] == true &&
      confident(obj, limits['object'], .7);
  if (hasCnn &&
      yolo.isNotEmpty &&
      view['agreement'] != 'agree' &&
      _words(obj['label']).toLowerCase() !=
          _words(yolo['label']).toLowerCase()) {
    return 'Item type needs review';
  }
  final chosen = hasCnn ? obj : yolo;
  return chosen.isEmpty
      ? 'Item type not established'
      : 'Possible item: ${_words(chosen['label'])}';
}

class _AppearanceDetails extends StatelessWidget {
  const _AppearanceDetails({required this.cnn, this.description = const {}});
  final Map cnn, description;

  List<String> _labels(String key, String head) {
    if (description['status'] == 'ready' && description[key] is List) {
      final values = (description[key] as List)
          .whereType<String>()
          .where((label) => label.trim().isNotEmpty && label.length <= 80)
          .take(8)
          .map((label) => _words(label).trim())
          .toSet()
          .toList();
      if (values.isNotEmpty) return values;
    }
    if (cnn['status'] != 'ready' ||
        (key == 'colours' && cnn['foregroundStatus'] == 'not_established')) {
      return const [];
    }
    final check = _map(cnn['attributeChecks'])[head];
    if (check != null && check != 'identified') return const [];
    final supported = _map(cnn['supportedAttributes'])[head];
    return {
      for (final row in _rows(cnn[key]))
        if (row['label'] is String &&
            (row['label'] as String).trim().isNotEmpty &&
            (row['state'] == null || row['state'] == 'visible') &&
            row['confidence'] is num &&
            (row['confidence'] as num).isFinite &&
            (row['confidence'] as num) >= 0 &&
            (row['confidence'] as num) <= 1 &&
            (supported is! List || supported.contains(row['label'])))
          _words(row['label']).trim(),
    }.toList();
  }

  @override
  Widget build(BuildContext context) {
    final colours = _labels('colours', 'colour');
    final shapes = _labels('shapes', 'shape');
    final parts = _labels('elements', 'element');
    final appearance = [...colours, ...shapes];
    final checks = _map(cnn['attributeChecks']);
    final typeOnly = description['status'] != 'ready' &&
        cnn['status'] == 'ready' &&
        const ['colour', 'shape', 'element']
            .every((head) => checks[head] == 'not_trained');
    final summary = [
      if (appearance.isNotEmpty) 'Appears ${appearance.join(' and ')}.',
      if (parts.isNotEmpty) 'Visible parts: ${parts.join(', ')}.',
    ].join(' ');
    String value(List<String> labels, String head) {
      if (labels.isNotEmpty) {
        final text = labels.join(', ');
        return '${text[0].toUpperCase()}${text.substring(1)}';
      }
      if (cnn['status'] != 'ready' && description['status'] != 'ready') {
        return 'Not available';
      }
      if (checks[head] == 'foreground_unavailable' ||
          head == 'colour' && cnn['foregroundStatus'] == 'not_established') {
        return 'Not clear in this photo';
      }
      return 'Not identified';
    }

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Visible characteristics',
            style: Theme.of(context).textTheme.titleSmall),
        if (summary.isNotEmpty && description['status'] != 'ready' ||
            typeOnly) ...[
          const SizedBox(height: 8),
          Text(typeOnly ? 'This model checks item type only.' : summary),
        ],
        const SizedBox(height: 8),
        _AppearanceRow(label: 'Colour', value: value(colours, 'colour')),
        _AppearanceRow(label: 'Shape', value: value(shapes, 'shape')),
        _AppearanceRow(label: 'Visible parts', value: value(parts, 'element')),
      ]),
    );
  }
}

class _AppearanceRow extends StatelessWidget {
  const _AppearanceRow({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: LayoutBuilder(builder: (context, constraints) {
        final title = Text(label,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: AppColors.secondaryText));
        final content = Text(value);
        if (constraints.maxWidth < 280 ||
            MediaQuery.textScalerOf(context).scale(14) > 21) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title,
                const SizedBox(height: 4),
                content,
              ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 96, child: title),
          const SizedBox(width: 8),
          Expanded(child: content),
        ]);
      }));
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
          child: Column(children: [
            Text(label, style: Theme.of(context).textTheme.bodySmall),
            Semantics(
                button: true,
                label: 'Enlarge $label',
                child: InkWell(
                    onTap: () =>
                        showPhotoBytes(context, base64Decode(encoded), label),
                    child: Container(
                        width: double.infinity,
                        height: 224,
                        color: AppColors.surface,
                        child: Image.memory(base64Decode(encoded),
                            height: 224,
                            fit: BoxFit.contain,
                            semanticLabel: label,
                            gaplessPlayback: true,
                            errorBuilder: (_, error, stack) =>
                                const Text('Evidence image unavailable.'))))),
          ]));
    } on FormatException {
      return const Text('Evidence image unavailable.');
    }
  }
}
