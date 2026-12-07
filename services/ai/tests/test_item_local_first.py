"""Controlled fixtures verify routing/contracts, never measured model performance."""
import copy
import json
from types import SimpleNamespace

import cv2
import numpy as np
import pytest
import torch

from app.services.item_local_decision import decide, thresholds
from app.services.item_attribute_model import AttributeCNN, masked_loss, grad_cam
from app.services.item_attributes import availability, prepare_crop, tensor_from_crop
from app.training.item_attribute_data import load_manifest, coverage


def image(label='camera', score=.9, object_type='camera', object_score=.9):
    return {'imageIndex': 0, 'detections': [{'label': label, 'confidence': score, 'source': 'configured_item_model'}],
            'attributeCnn': {'status': 'ready', 'object': {'label': object_type, 'confidence': object_score, 'supported': True}},
            'imageRiskScore': .1}


def decision(row, supported=True):
    return decide([row], {'camera'}, {'camera'}, {'riskClassifierAvailable': True, 'detectorAvailable': True},
                  {'matchingLabels': ['camera'] if supported else []})


def test_confident_compatible_and_optional_missing_parts_need_no_fallback():
    result = decision(image())
    assert result['fallbackRequired'] is False
    assert result['views'][0]['agreement'] == 'agree'
    assert result['adminReviewRequired'] is True
    assert result['authenticityVerified'] is False


@pytest.mark.parametrize('yolo,cnn,reason', [(.64,.9,'yolo_low_confidence'),(.9,.69,'cnn_object_low_confidence')])
def test_low_confidence(yolo, cnn, reason):
    result = decision(image(score=yolo, object_score=cnn))
    assert result['fallbackRequired'] and reason in result['fallbackReasons']


def test_exact_thresholds_and_confident_mismatch():
    assert not decision(image(score=.65, object_score=.7))['fallbackRequired']
    result = decision(image('laptop', object_type='laptop'))
    assert result['warnings'] == ['confident_category_mismatch']
    assert result['fallbackRequired'] is False


def test_disagreement_and_unsupported_are_different():
    assert 'model_disagreement' in decision(image('camera', object_type='laptop'))['fallbackReasons']
    result = decision(image('laptop', object_type='laptop'), supported=False)
    assert 'category_not_supported_by_yolo' in result['fallbackReasons']
    assert 'confident_category_mismatch' not in result['warnings']


def test_different_confident_objects_across_photos_need_review():
    result = decide([image(), image('laptop', object_type='laptop')], {'camera', 'laptop'}, {'camera', 'laptop'},
                    {'riskClassifierAvailable': True}, {'matchingLabels': ['camera', 'laptop']})
    assert result['fallbackRequired']
    assert 'cross_photo_object_disagreement' in result['fallbackReasons']


def test_general_yolo_alias_and_risk_do_not_require_exact_brand_model():
    row = image('cell phone', object_type='smartphone')
    row['imageRiskScore'] = .8
    result = decide([row], {'cell phone'}, {'smartphone'}, {'riskClassifierAvailable': True}, {'matchingLabels': ['cell phone']})
    assert not result['fallbackRequired'] and 'elevated_photo_risk' in result['warnings']


def test_headline_uses_one_agreed_type_and_retains_raw_competing_guesses():
    row = image('headphones', object_type='headphones')
    row['detections'].extend([{'label': 'banana', 'confidence': .2}, {'label': 'screwdriver', 'confidence': .3}])
    result = decide([row], {'headphones'}, {'headphones'}, {'riskClassifierAvailable': True}, {'matchingLabels': ['headphones']})
    assert result['views'][0]['itemSummary'] == {'status': 'possible', 'label': 'headphones'}
    assert len(row['detections']) == 3


def test_confident_disagreement_and_context_have_neutral_headlines():
    row = image('banana', object_type='headphones')
    assert decision(row)['views'][0]['itemSummary'] == {'status': 'needs_review'}
    row = image()
    row['photoContext'] = {'status': 'needs_review'}
    assert decision(row)['views'][0]['itemSummary'] == {'status': 'needs_review'}


def test_one_available_model_and_no_confident_model_headlines():
    row = image(object_score=.5)
    assert decision(row)['views'][0]['itemSummary'] == {'status': 'possible', 'label': 'camera'}
    row = image(score=.1)
    assert decision(row)['views'][0]['itemSummary'] == {'status': 'possible', 'label': 'camera'}
    row = image(score=.1, object_score=.1)
    assert decision(row)['views'][0]['itemSummary'] == {'status': 'not_identified'}


def test_missing_model_is_explicit_and_invalid_threshold_fails_closed(monkeypatch):
    monkeypatch.setenv('ITEM_CNN_OBJECT_THRESHOLD', 'nan')
    assert thresholds()['object'] == .7
    row = image()
    row['attributeCnn'] = {'status': 'not_trained'}
    assert 'attribute_model_not_trained' in decision(row)['fallbackReasons']
    monkeypatch.setenv('ITEM_ATTRIBUTE_MODEL_DIR', 'models/nonexistent-test-attributes')
    assert availability()[0] is None
    assert availability()[2]['status'] == 'not_trained'


def test_real_head_shapes_masked_loss_and_gradients():
    labels = {'object': ['camera', 'book'], 'colour': ['red'], 'shape': ['rectangular'], 'element': ['lens']}
    torch.manual_seed(11)
    model = AttributeCNN(labels).eval()  # Untrained fixture; never exported/deployed as a real model.
    inputs = torch.randn(1, 3, 224, 224)
    outputs = model(inputs)
    assert {k: tuple(v.shape) for k, v in outputs.items()} == {'object': (1,2), 'colour': (1,1), 'shape': (1,1), 'element': (1,1)}
    targets = {'object': torch.tensor([0]), **{h: torch.ones(1,1) for h in ['colour','shape','element']}}
    masks = {'object': torch.tensor([True]), **{h: torch.zeros(1,1) for h in ['colour','shape','element']}}
    assert torch.allclose(masked_loss(outputs, targets, masks), torch.nn.functional.cross_entropy(outputs['object'], targets['object']))
    cam = grad_cam(model, inputs, 'object', int(outputs['object'].argmax(1)))
    assert cam is None or cam.shape == (224,224) and np.isfinite(cam).all() and cam.min() >= 0 and cam.max() <= 1


def test_preprocessing_has_same_actual_input_and_unknown_background():
    crop, foreground = prepare_crop(np.full((240,320,3), 255, dtype=np.uint8))
    assert crop.shape == (224,224,3) and tensor_from_crop(crop).shape == (3,224,224)
    assert not foreground


def test_manifest_rejects_item_leakage_and_masks_unobserved_parts(tmp_path):
    rows = []
    for i, split in enumerate(['train','validation','test']):
        image_data = np.random.default_rng(i).integers(0,256,(50,70,3),dtype=np.uint8)
        cv2.imwrite(str(tmp_path / f'{i}.png'), image_data)
        rows.append({'path': f'{i}.png', 'split': split, 'object': 'camera', 'item_id': f'item-{i}',
                     'license': 'owner_permission', 'license_reviewed': True, 'source': 'local_reviewed',
                     'element': {'lens': 'visible', 'ports': 'obscured'}})
    manifest = tmp_path / 'manifest.jsonl'
    manifest.write_text('\n'.join(json.dumps(r) for r in rows), encoding='utf-8')
    splits = load_manifest(manifest)
    assert coverage(splits)['supportedTypes'] == ['camera']
    from app.training.train_item_attributes import AttributeImages
    _, targets, masks = AttributeImages(splits['train'])[0]
    from app.training.item_attribute_data import LABELS
    assert not masks['element'][LABELS['element'].index('ports')]
    rows[-1]['item_id'] = rows[0]['item_id']
    manifest.write_text('\n'.join(json.dumps(r) for r in rows), encoding='utf-8')
    with pytest.raises(ValueError, match='crosses splits'):
        load_manifest(manifest)


@pytest.mark.parametrize('required', [False, True])
def test_direct_cloud_endpoint_must_assess_locally_first(monkeypatch, required):
    from app.routers import verification as router
    from app.schemas import ItemVisionRequest
    from app.services import gemini_item_review, item_assessment_cache, item_verification
    calls, local_calls = [], []
    monkeypatch.setattr(item_verification, 'runtime_signature', lambda: f'endpoint-fixture-{required}')
    def local(request):
        local_calls.append(request)
        return SimpleNamespace(extracted_fields={'localDecision': {'fallbackRequired': required, 'fallbackReasons': ['cnn_object_low_confidence'] if required else [], 'policyVersion': 'renthub-local-first-v1'}})
    monkeypatch.setattr(router.service, 'verify_item', local)
    monkeypatch.setattr(gemini_item_review, 'review', lambda request: calls.append(request) or {'state': 'ready'})
    request = ItemVisionRequest(images=[{'content_base64': f'controlled-endpoint-fixture-{i}'} for i in range(3)],
                                processing_authorized=True, fallback_requested=True, expected_category='Devices', expected_subcategory='Cameras')
    result = router.review_item_vision(request)
    assert len(local_calls) == 1 and len(calls) == int(required)
    if not required:
        assert result['providerCalled'] is False and result['fallbackStatus'] == 'not_required'


def test_local_decision_cache_is_bound_to_actual_input_and_model_version():
    from app.schemas import ItemVisionRequest
    from app.services.item_assessment_cache import lookup, remember
    request = ItemVisionRequest(images=[{'content_base64': f'cache-fixture-{i}'} for i in range(3)],
                                processing_authorized=True, expected_category='Devices')
    remember(request, {'fallbackRequired': False}, 'weights-v1')
    assert lookup(request, 'weights-v1')['fallbackRequired'] is False
    assert lookup(request, 'weights-v2') is None
    request.images[0].content_base64 = 'different-photo'
    assert lookup(request, 'weights-v1') is None


def test_direct_cloud_endpoint_without_choice_does_not_run_local_or_gemini(monkeypatch):
    from app.routers import verification as router
    from app.schemas import ItemVisionRequest
    from app.services import gemini_item_review
    def unexpected(*args):
        raise AssertionError('An unrequested cloud check must do no inference')
    monkeypatch.setattr(router.service, 'verify_item', unexpected)
    monkeypatch.setattr(gemini_item_review, 'review', unexpected)
    request = ItemVisionRequest(images=[{'content_base64': f'unrequested-{i}'} for i in range(3)],
                                processing_authorized=True, expected_category='Devices')
    result = router.review_item_vision(request)
    assert result['providerCalled'] is False
    assert result['reason'] == 'not_requested'

@pytest.mark.parametrize('reason,eligible', [
    ('cnn_object_low_confidence', True), ('yolo_low_confidence', True),
    ('model_disagreement', True), ('cross_photo_object_disagreement', True),
    ('photo_risk_unavailable', False), ('attribute_model_unavailable', False),
    ('image_quality_limits_assessment', False), ('local_assessment_outdated', False),
])
def test_cloud_is_confidence_gated_even_for_direct_requests(monkeypatch, reason, eligible):
    from app.routers import verification as router
    from app.schemas import ItemVisionRequest
    from app.services import gemini_item_review, item_verification
    monkeypatch.setattr(item_verification, 'runtime_signature', lambda: f'confidence-gate-{reason}')
    monkeypatch.setattr(router.service, 'verify_item', lambda request: SimpleNamespace(extracted_fields={
        'localDecision': {'fallbackRequired': True, 'fallbackReasons': [reason], 'geminiEligible': True}}))
    calls = []
    monkeypatch.setattr(gemini_item_review, 'review', lambda request: calls.append(request) or {'state': 'ready'})
    request = ItemVisionRequest(images=[{'content_base64': f'confidence-{reason}-{i}'} for i in range(3)],
                               processing_authorized=True, fallback_requested=True,
                               expected_category='Devices', expected_subcategory='Cameras')
    result = router.review_item_vision(request)
    assert bool(calls) == eligible
    if not eligible:
        assert result['providerCalled'] is False
