"""Local-description contracts and fallbacks; generated fixtures are not accuracy evidence."""
import hashlib
import json
import time
from types import SimpleNamespace

import numpy as np
import pytest
import torch

from app.services import item_description as descriptions
from app.services.item_local_decision import decide


@pytest.fixture(autouse=True)
def offline(monkeypatch):
    monkeypatch.setenv('ITEM_DESCRIPTION_ENABLED', 'false')
    descriptions.CACHE.clear()


def test_traits_are_explicit_not_guessed_from_item_class_or_scene():
    result = descriptions.caption_traits('Black headphones with circular earcups and a curved headband on a white desk.')
    assert result['colours'] == ['black']
    assert set(result['shapes']) == {'circular', 'curved'}
    assert result['elements'] == ['earcups', 'headband']
    assert descriptions.caption_traits('A smartphone.')['shapes'] == []
    assert descriptions.caption_traits('A phone. The background is blue.')['colours'] == []
    assert descriptions.caption_traits('A black phone with a white background.')['colours'] == ['black']
    assert descriptions.caption_traits('A phone with a green logo.')['colours'] == []
    result = descriptions.caption_traits('Black headphones resting on a wooden surface. '
        'They have a curved headband and ear cushions. The background has purple flowers.')
    assert result['colours'] == ['black'] and result['shapes'] == ['curved']
    assert set(result['elements']) == {'headband', 'earcups'}


def test_negated_hidden_or_uncertain_parts_do_not_become_present():
    result = descriptions.caption_traits('Black headphones without a microphone. Possibly red buttons. Hidden camera.')
    assert result['elements'] == []
    assert result['colours'] == ['black']
    result = descriptions.caption_traits('An original genuine black smartphone.')
    assert result['summary'] == 'Appears black.'
    assert 'confidence' not in result


def test_invalid_and_large_captions_are_bounded():
    assert descriptions.caption_traits(None)['summary'] == ''
    assert len(descriptions.caption_traits('black red screen ' * 1000)['summary']) <= 600


def test_crop_uses_highest_scored_region_not_selected_listing_category():
    photo = np.zeros((100, 120, 3), dtype=np.uint8)
    crop, box = descriptions.selected_crop(photo, [
        {'confidence': .7, 'boundingBox': [0, 0, 1, 1]},
        {'confidence': .9, 'boundingBox': [.1, .2, .8, .9]},
        {'confidence': float('nan'), 'boundingBox': [0, 0, 1, 1]},
        {'confidence': 1., 'boundingBox': [1, 0, 0, 1]}])
    assert box == [.1, .2, .8, .9] and crop.shape[:2] == (70, 84)
    with pytest.raises(ValueError, match='too small'):
        descriptions.selected_crop(photo, [{'confidence': .9, 'boundingBox': [0, 0, .01, .01]}])


def test_disabled_dependency_and_missing_artifact_are_safe(monkeypatch, tmp_path):
    photo = np.zeros((50, 50, 3), dtype=np.uint8)
    monkeypatch.setattr(descriptions, 'load_model', lambda *args: pytest.fail('Do not load a disabled model'))
    assert descriptions.describe(photo, [])['status'] == 'disabled'
    monkeypatch.setenv('ITEM_DESCRIPTION_ENABLED', 'true')
    monkeypatch.setattr(descriptions.importlib.util, 'find_spec', lambda _: None)
    assert descriptions.readiness()['reason'] == 'dependency_missing'
    monkeypatch.setattr(descriptions.importlib.util, 'find_spec', lambda _: object())
    monkeypatch.setenv('ITEM_DESCRIPTION_MODEL_DIR', str(tmp_path))
    assert descriptions.readiness()['reason'] == 'artifact_unavailable'


def test_prepared_bundle_requires_all_file_hashes_and_native_contract(monkeypatch, tmp_path):
    files = {}
    for name in descriptions.FILES:
        path = tmp_path / name
        path.write_text(name)
        files[name] = hashlib.sha256(path.read_bytes()).hexdigest()
    metadata = dict(contract=descriptions.CONTRACT, source=descriptions.SOURCE,
        repository=descriptions.MODEL_ID, revision=descriptions.REVISION, files=files,
        version=hashlib.sha256(json.dumps(files, sort_keys=True).encode()).hexdigest())
    (tmp_path / 'description-metadata.json').write_text(json.dumps(metadata))
    monkeypatch.setenv('ITEM_DESCRIPTION_ENABLED', 'true')
    monkeypatch.setenv('ITEM_DESCRIPTION_MODEL_DIR', str(tmp_path))
    assert descriptions.readiness()['status'] == 'prepared'
    before = descriptions.runtime_signature()
    (tmp_path / 'model.safetensors').write_bytes(b'changed')
    assert descriptions.readiness()['status'] == 'unavailable'
    assert descriptions.runtime_signature() != before


def test_bounded_offline_inference_cache_and_no_invented_confidence(monkeypatch):
    calls = []
    class Processor:
        def __call__(self, **kwargs):
            assert kwargs['text'] == descriptions.TASK
            assert max(kwargs['images'].size) <= 768
            return {'input_ids': torch.zeros(1, 2, dtype=torch.long)}
        def batch_decode(self, *args, **kwargs):
            return ['controlled fixture']
        def post_process_generation(self, *args, **kwargs):
            return {descriptions.TASK: 'Black headphones with round earcups and a curved headband.'}
    class Model:
        def generate(self, **kwargs):
            assert kwargs['do_sample'] is False and kwargs['num_beams'] == 1
            assert kwargs['max_new_tokens'] <= 96 and kwargs['max_time'] <= 6
            calls.append(kwargs)
            return torch.zeros(1, 2, dtype=torch.long)
    monkeypatch.setattr(descriptions, 'readiness', lambda: {'status': 'prepared', 'modelVersion': 'fixture'})
    monkeypatch.setattr(descriptions, 'load_model', lambda *args: (Processor(), Model()))
    photo = np.zeros((100, 120, 3), dtype=np.uint8)
    result = descriptions.describe(photo, [], deadline=time.monotonic() + 10)
    assert result['status'] == 'ready' and result['source'] == 'local_pretrained_caption'
    assert result['authenticityVerified'] is False and result['colours'] == ['black']
    assert 'confidence' not in result
    assert descriptions.describe(photo, [])['cacheHit'] and len(calls) == 1
    for i in range(30):
        descriptions.describe(np.full_like(photo, i + 1), [])
    assert len(descriptions.CACHE) == 24


def test_busy_budget_and_failure_do_not_disclose_internal_errors(monkeypatch):
    photo = np.zeros((100, 100, 3), dtype=np.uint8)
    monkeypatch.setattr(descriptions, 'readiness', lambda: {'status': 'prepared', 'modelVersion': 'fixture'})
    monkeypatch.setattr(descriptions, 'load_model', lambda *args: (_ for _ in ()).throw(RuntimeError('PRIVATE/path/token')))
    assert descriptions.describe(photo, [], deadline=time.monotonic() - 1)['reason'] == 'description_budget_reached'
    with descriptions.INFERENCE_LOCK:
        assert descriptions.describe(photo, [])['reason'] == 'description_busy'
    result = descriptions.describe(photo, [])
    assert result['reason'] == 'description_unavailable' and 'PRIVATE' not in json.dumps(result)
    assert not descriptions.INFERENCE_LOCK.locked()


def test_description_does_not_change_local_matching_or_gemini_eligibility():
    row = {'imageIndex': 0, 'detections': [{'label': 'headphones', 'confidence': .9}],
        'attributeCnn': {'status': 'ready', 'object': {'label': 'headphones', 'confidence': .9, 'supported': True}}}
    args = ({'headphones'}, {'headphones'}, {'riskClassifierAvailable': True}, {'matchingLabels': ['headphones']})
    before = decide([row], *args)
    row['visibleDescription'] = {'status': 'ready', 'colours': ['blue'], 'caption': 'A camera'}
    assert decide([row], *args) == before


def test_setup_requires_explicit_download_and_preserves_existing_folder(tmp_path):
    from app.training.prepare_item_description import prepare
    with pytest.raises(ValueError, match='allow-download'):
        prepare(tmp_path / 'new')
    with pytest.raises(ValueError, match='never overwritten'):
        prepare(tmp_path, True)
