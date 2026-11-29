"""Characteristic annotation gates and frozen-cache equivalence; no accuracy claims."""
import hashlib
import json
from types import SimpleNamespace

import cv2
import numpy as np
import pytest
import torch
from torch.utils.data import DataLoader, Dataset

from app.training import prepare_item_characteristics as preparation
from app.training import train_item_attributes as training
from app.training.item_attribute_data import LABELS, coverage
from app.services.item_attribute_model import PREPROCESSING, masked_loss


def annotated_fixture(tmp_path, monkeypatch):
    base = tmp_path / 'source'
    base.mkdir()
    rows, records = [], []
    monkeypatch.setattr(preparation, 'prepare_crop', lambda image, box: (image.copy(), True))
    for i, split in enumerate(('train', 'validation', 'test')):
        image = np.random.default_rng(i).integers(0, 256, (32, 32, 3), dtype=np.uint8)
        path = base / f'{i}.png'
        cv2.imwrite(str(path), image)
        row = dict(path=path.name, item_id=f'item-{i}', split=split, object='camera',
                   license_reviewed=True, license='generated execution fixture', source='fixture',
                   review_status='approved', evaluation_scope='public_dataset_diagnostic_only',
                   colour={}, shape={}, element={})
        rows.append(row)
        records.append(dict(path=path.name, item_id=row['item_id'], split=split, object='camera',
            review_id=str(i), source_file_sha256=hashlib.sha256(path.read_bytes()).hexdigest(),
            crop_sha256=hashlib.sha256(image.tobytes()).hexdigest(), foreground_established=True,
            decision='annotate', colour={'black': 'visible'}, shape={}, element={'screen': 'unknown'}))
    manifest = base / 'manifest.jsonl'
    manifest.write_text(''.join(json.dumps(row) + '\n' for row in rows))
    review = dict(source_manifest_sha256=hashlib.sha256(manifest.read_bytes()).hexdigest(),
        preprocessing=PREPROCESSING, source_permission_acknowledged=True,
        reviewer='test fixture reviewer', method='generated fixture only', definitions={'colour': 'fixture'}, records=records)
    annotations = tmp_path / 'review.json'
    annotations.write_text(json.dumps(review))
    return manifest, annotations, review, rows


def test_explicit_annotations_preserve_unknowns_originals_and_splits(tmp_path, monkeypatch):
    manifest, annotations, review, original = annotated_fixture(tmp_path, monkeypatch)
    before = {p: p.read_bytes() for p in manifest.parent.iterdir()}
    output = tmp_path / 'candidate-data'
    report = preparation.prepare(manifest, annotations, output)
    rows = [json.loads(text) for text in (output / 'manifest.jsonl').read_text().splitlines()]
    assert [(r['item_id'], r['split'], r['object']) for r in rows] == [(r['item_id'], r['split'], r['object']) for r in original]
    assert all(r['element'] == {'screen': 'unknown'} and r['shape'] == {} for r in rows)
    assert report['annotatedRows'] == 3 and report['realRentalPhotoEvaluation'] == 'not_evaluated'
    # Positive-only labels cannot establish discrimination.
    assert report['coverage']['supportedAttributes']['colour'] == []
    assert all(p.read_bytes() == raw for p, raw in before.items())
    with pytest.raises(ValueError, match='already exists'):
        preparation.prepare(manifest, annotations, output)


@pytest.mark.parametrize('problem', ['permission', 'manifest', 'source', 'crop', 'split', 'vocabulary', 'duplicate', 'foreground'])
def test_review_rejects_unreviewed_or_changed_inputs_before_copying(tmp_path, monkeypatch, problem):
    manifest, annotations, review, _ = annotated_fixture(tmp_path, monkeypatch)
    entry = review['records'][0]
    if problem == 'permission': review['source_permission_acknowledged'] = False
    if problem == 'manifest': review['source_manifest_sha256'] = 'changed'
    if problem == 'source': entry['source_file_sha256'] = 'changed'
    if problem == 'crop': entry['crop_sha256'] = 'changed'
    if problem == 'split': entry['split'] = 'test'
    if problem == 'vocabulary': entry['element']['imaginary_part'] = 'visible'
    if problem == 'duplicate': review['records'].append(entry.copy())
    if problem == 'foreground':
        entry['foreground_established'] = False
        monkeypatch.setattr(preparation, 'prepare_crop', lambda image, box: (image.copy(), False))
    annotations.write_text(json.dumps(review))
    output = tmp_path / 'new'
    with pytest.raises(ValueError):
        preparation.prepare(manifest, annotations, output)
    assert not output.exists()


def test_support_requires_reviewed_negatives_and_positives_in_every_split():
    splits = {split: [dict(object='camera', item_id=f'{split}-1', source='fixture', colour={'black': 'visible'}),
                      dict(object='camera', item_id=f'{split}-2', source='fixture', colour={'black': 'absent'})]
              for split in ('train', 'validation', 'test')}
    assert coverage(splits)['supportedAttributes']['colour'] == ['black']
    splits['test'][1]['colour']['black'] = 'unknown'
    assert coverage(splits)['supportedAttributes']['colour'] == []


class FeatureFixture(torch.nn.Module):
    def __init__(self):
        super().__init__()
        self.features = torch.nn.Sequential(torch.nn.Conv2d(3, 4, 1), torch.nn.BatchNorm2d(4), torch.nn.ReLU())
        self.pool = torch.nn.AdaptiveAvgPool2d(1)
        self.heads = torch.nn.ModuleDict({head: torch.nn.Linear(4, len(labels)) for head, labels in LABELS.items()})

    def forward(self, images):
        pooled = self.pool(self.features(images)).flatten(1)
        return {head: layer(pooled) for head, layer in self.heads.items()}


class ImageFixture(Dataset):
    def __init__(self):
        self.images = torch.rand(4, 3, 8, 8, generator=torch.Generator().manual_seed(42))

    def __len__(self): return len(self.images)

    def __getitem__(self, index):
        targets = {head: torch.zeros(len(labels)) for head, labels in LABELS.items()}
        targets['object'] = torch.tensor(index)
        masks = {head: torch.ones(len(labels), dtype=torch.bool) for head, labels in LABELS.items()}
        masks['object'] = torch.tensor(True)
        masks['colour'][0] = False
        return self.images[index], targets, masks


def test_feature_cache_preserves_inputs_masks_predictions_gradients_and_frozen_backbone():
    model = FeatureFixture().eval()
    for parameter in model.features.parameters(): parameter.requires_grad = False
    before = {key: value.clone() for key, value in model.state_dict().items()}
    loader = DataLoader(ImageFixture(), batch_size=2)
    cached = training.frozen_feature_loader(model, loader, torch.device('cpu'), phase='validation')
    for (images, truth, mask), (features, cached_truth, cached_mask) in zip(loader, cached):
        eager, fast = model(images), training.forward_outputs(model, features, True)
        for head in LABELS:
            torch.testing.assert_close(eager[head], fast[head])
            assert torch.equal(truth[head], cached_truth[head]) and torch.equal(mask[head], cached_mask[head])
        model.zero_grad()
        masked_loss(eager, truth, mask).backward()
        gradients = {name: p.grad.clone() for name, p in model.heads.named_parameters()}
        model.zero_grad()
        masked_loss(fast, truth, mask).backward()
        for name, p in model.heads.named_parameters(): torch.testing.assert_close(p.grad, gradients[name])
        assert all(p.grad is None for p in model.features.parameters())
    assert all(torch.equal(before[key], value) for key, value in model.state_dict().items())
    metrics, predictions = training.evaluate(model, loader, torch.device('cpu'))
    cached_metrics, cached_predictions = training.evaluate(model, cached, torch.device('cpu'), cached_features=True)
    assert metrics == cached_metrics and predictions == cached_predictions


def test_cache_cannot_fine_tune_backbone(tmp_path):
    args = SimpleNamespace(acknowledge_source_permission=True, epochs=8, batch_size=16,
                           cache_frozen_features=True, fine_tune=True)
    with pytest.raises(ValueError, match='fine-tuning'):
        training.train(args)


def test_warm_start_blocks_prior_training_overlap_before_training(tmp_path, monkeypatch):
    source = tmp_path / 'initialization'
    source.mkdir()
    (source / 'metadata.json').write_text('{}')
    splits = {s: [dict(object='camera', item_id=s, sha256=s, source='fixture')]
              for s in ('train', 'validation', 'test')}
    monkeypatch.setattr(training, 'load_manifest', lambda _: splits)
    monkeypatch.setattr(training, 'training_device', lambda *args: torch.device('cpu'))
    monkeypatch.setattr(training, 'load_bundle', lambda *args: (FeatureFixture(), dict(labels=LABELS,
        trainingItemIds=['test'], trainingImageHashes=['prior-training-image'])))
    args = SimpleNamespace(acknowledge_source_permission=True, epochs=1, batch_size=2, fine_tune=False,
        output=tmp_path / 'new', manifest=tmp_path / 'manifest', initialize_from=source, seed=42)
    with pytest.raises(ValueError, match='overlaps'):
        training.train(args)
    assert not args.output.exists()
