"""Explicit missing-description states; fixtures are not performance evidence."""
import numpy as np
import pytest
import torch

from app.services import item_attributes as attributes
from app.services import item_attribute_model


class LogitFixture(torch.nn.Module):
    def __init__(self, attribute_logit=4.):
        super().__init__()
        self.value = attribute_logit

    def forward(self, inputs):
        return {'object': torch.tensor([[4., -4.]]),
                **{h: torch.tensor([[self.value, -4.]]) for h in ('colour', 'shape', 'element')}}


@pytest.fixture
def appearance(monkeypatch):
    metadata = {'labels': {'object': ['headphones', 'mouse'], 'colour': ['black', 'white'],
                          'shape': ['circular', 'rectangular'], 'element': ['earcups', 'buttons']},
                'supportedTypes': ['headphones'],
                'supportedAttributes': {'colour': ['black'], 'shape': ['circular'], 'element': ['earcups']}}
    monkeypatch.setattr(attributes, 'prepare_crop', lambda image, bounds: (image, True))
    monkeypatch.setattr(attributes, 'tensor_from_crop', lambda crop: torch.zeros(3, 224, 224))
    monkeypatch.setattr(item_attribute_model, 'grad_cam', lambda *args: None)
    return np.full((224, 224, 3), 30, dtype=np.uint8), metadata


def test_confident_actual_predictions_have_identified_states(appearance):
    image, metadata = appearance
    result = attributes.infer(image, [], LogitFixture(), metadata, {'status': 'ready'})
    assert result['attributeChecks'] == dict(colour='identified', shape='identified', element='identified')
    assert result['colours'][0]['label'] == 'black'
    assert result['shapes'][0]['label'] == 'circular'
    assert result['elements'][0]['label'] == 'earcups'


def test_trained_head_without_accepted_prediction_is_explicit(appearance):
    image, metadata = appearance
    result = attributes.infer(image, [], LogitFixture(0.), metadata, {'status': 'ready'})
    assert result['attributeChecks'] == dict(colour='not_identified', shape='not_identified', element='not_identified')
    assert result['colours'] == result['shapes'] == result['elements'] == []


def test_object_only_model_does_not_silently_suggest_attributes(appearance):
    image, metadata = appearance
    metadata['supportedAttributes'] = {}
    result = attributes.infer(image, [], LogitFixture(), metadata, {'status': 'ready'})
    assert result['attributeChecks'] == dict(colour='not_trained', shape='not_trained', element='not_trained')
    assert result['colours'] == result['shapes'] == result['elements'] == []


def test_foreground_failure_explains_missing_colour_without_hiding_other_heads(appearance, monkeypatch):
    image, metadata = appearance
    monkeypatch.setattr(attributes, 'prepare_crop', lambda image, bounds: (image, False))
    result = attributes.infer(image, [], LogitFixture(), metadata, {'status': 'ready'})
    assert result['attributeChecks']['colour'] == 'foreground_unavailable'
    assert result['colours'] == []
    assert result['attributeChecks']['shape'] == 'identified'


def test_unavailable_model_is_distinct_from_unidentified_attributes(appearance):
    image, _ = appearance
    result = attributes.infer(image, [], None, {}, {'status': 'not_trained'})
    assert result['attributeChecks'] == dict(colour='unavailable', shape='unavailable', element='unavailable')
    assert 'object' not in result


def test_availability_includes_supported_head_metadata(tmp_path, monkeypatch):
    (tmp_path / 'metadata.json').write_text('{}')
    (tmp_path / 'weights.pt').write_bytes(b'fixture')
    monkeypatch.setenv('ITEM_ATTRIBUTE_MODEL_DIR', str(tmp_path))
    monkeypatch.setattr(attributes, 'load_bundle', lambda *args: (LogitFixture(), {
        'version': 'fixture', 'evaluation': {}, 'supportedAttributes': {'shape': ['circular']}}))
    assert attributes.availability()[2]['supportedAttributes'] == {'shape': ['circular']}
