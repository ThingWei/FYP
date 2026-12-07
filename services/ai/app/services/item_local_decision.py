"""The sole local routing policy. Confidence is not authenticity or accuracy."""
import math
import os

POLICY = 'renthub-local-first-v1'
LOW_CONFIDENCE_REASONS = frozenset({'yolo_low_confidence', 'cnn_object_low_confidence',
                                    'model_disagreement', 'cross_photo_object_disagreement'})


def gemini_eligible(decision):
    return bool(decision and decision.get('fallbackRequired') and
                LOW_CONFIDENCE_REASONS.intersection(decision.get('fallbackReasons', [])))


def thresholds():
    def value(name, default):
        try:
            result = float(os.getenv(name, default))
            return result if math.isfinite(result) and .01 <= result <= 1 else default
        except ValueError:
            return default
    return {'yolo': value('ITEM_YOLO_ROUTING_THRESHOLD', .65),
            'object': value('ITEM_CNN_OBJECT_THRESHOLD', .70),
            'attribute': value('ITEM_CNN_ATTRIBUTE_THRESHOLD', .70), 'photoRisk': .65}


def item_summary(image, yolo, obj, confident_cnn, agree):
    """One advisory headline; raw competing candidates remain in model evidence."""
    if (image.get('photoContext', {}).get('status') == 'needs_review'
            or yolo and confident_cnn and not agree):
        return {'status': 'needs_review'}
    if confident_cnn:
        return {'status': 'possible', 'label': obj['label']}
    if yolo:
        return {'status': 'possible', 'label': yolo['label']}
    return {'status': 'not_identified'}


def decide(images, allowed, expected_types, models, coverage, limits=None):
    from .item_verification import expected_labels, normalize
    from .item_domains import PRODUCT_TYPES
    limits = limits or thresholds()
    reasons, warnings, views, observed_types = [], [], [], set()
    if not models.get('riskClassifierAvailable'):
        reasons.append('photo_risk_unavailable')
    for image in images:
        detections = image.get('detections', [])
        # A document/screen context cannot supply reliable evidence of a physical object.
        reliable = [d for d in detections if d['confidence'] >= limits['yolo']]
        yolo = max(reliable, key=lambda d: d['confidence'], default=None)
        cnn = image.get('attributeCnn', {})
        obj = cnn.get('object', {})
        confident_cnn = (cnn.get('status') == 'ready' and obj.get('supported') is True
                         and obj.get('confidence', 0) >= limits['object'])
        if confident_cnn:
            observed_types.add(obj.get('label'))
        yolo_match = bool(yolo and normalize(yolo['label']) in allowed)
        cnn_match = bool(confident_cnn and obj.get('label') in expected_types)
        # General detector labels can match several CNN catalogue types.
        predicted_labels = set().union(*(expected_labels(c, s, obj.get('label'))
                                         for c, subcats in PRODUCT_TYPES.items()
                                         for s in subcats)) if confident_cnn else set()
        agree = bool(yolo and confident_cnn and normalize(yolo['label']) in predicted_labels)
        supported = bool(coverage.get('matchingLabels'))
        if supported and yolo and confident_cnn and agree and not yolo_match and not cnn_match:
            warnings.append('confident_category_mismatch')
            status = 'confident_mismatch'
        else:
            status = 'compatible' if yolo_match and cnn_match and agree else 'uncertain'
            if not supported:
                reasons.append('category_not_supported_by_yolo')
            elif not yolo:
                reasons.append('yolo_low_confidence' if models.get('detectorAvailable') else 'yolo_unavailable')
            if cnn.get('status') != 'ready':
                reasons.append('attribute_model_not_trained' if cnn.get('status') == 'not_trained' else 'attribute_model_unavailable')
            elif not confident_cnn:
                reasons.append('cnn_object_low_confidence' if obj.get('supported') else 'cnn_type_not_evaluated')
            if yolo and confident_cnn and not agree:
                reasons.append('model_disagreement')
        if image.get('photoContext', {}).get('status') == 'needs_review':
            reasons.append('physical_object_context_uncertain')
        if image.get('detectorUnavailable') or image.get('riskClassifierUnavailable'):
            reasons.append('local_inference_incomplete')
        if image.get('imageRiskScore', 0) >= limits['photoRisk']:
            warnings.append('elevated_photo_risk')
        q = image.get('quality', {})
        if q.get('isBlurry') or q.get('isTooDark') or q.get('isTooBright') or q.get('hasUsableResolution') is False:
            reasons.append('image_quality_limits_assessment')
        # Colour/shape/parts are optional. No guessed absence or fallback for an unseen port.
        views.append({'imageIndex': image.get('imageIndex'), 'status': status,
                      'itemSummary': item_summary(image, yolo, obj, confident_cnn, agree),
                      'agreement': 'agree' if agree else 'disagree' if yolo and confident_cnn else 'not_assessable'})
    if not images:
        reasons.append('local_assessment_incomplete')
    if len(observed_types) > 1:
        reasons.append('cross_photo_object_disagreement')
    reasons = list(dict.fromkeys(reasons))
    return {'policyVersion': POLICY, 'thresholds': limits, 'fallbackRequired': bool(reasons),
            'fallbackReasons': reasons, 'warnings': list(dict.fromkeys(warnings)), 'views': views,
            'status': 'needs_review' if reasons or warnings else 'local_evidence_sufficient',
            'adminReviewRequired': True, 'authenticityVerified': False}
