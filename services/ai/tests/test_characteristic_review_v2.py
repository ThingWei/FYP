import hashlib
import json
from pathlib import Path

import cv2
import numpy as np
import pytest
import torch

from app.training import characteristic_review_pack as pack
from app.training.item_characteristic_policy import (
    attribute_eligibility, frozen_object_fingerprint, initialization_lineage, reviewed_test_gate)
from app.training.item_attribute_data import LABELS


def fixture_pack(tmp_path, monkeypatch):
    root = tmp_path / 'dataset'
    review = root / 'review'
    review.mkdir(parents=True)
    rows = []
    for i in range(24):
        path = root / f'{i}.png'
        cv2.imwrite(str(path), np.random.default_rng(i + 42).integers(0, 256, (40, 48, 3), dtype=np.uint8))
        rows.append(dict(source='fixture', source_url='https://example.invalid', source_image=str(path),
            source_class='camera', source_colour='PUBLISHER_HINT_ONLY', source_image_id=str(i), source_split=None,
            suggested_object='camera', box=None, colour={}, candidate_group_id=f'group-{i}', source_image_sha256=pack.digest(path)))
    (review / 'review-before-training.jsonl').write_text(''.join(json.dumps(r) + '\n' for r in rows))
    permission = root / 'source-review.json'
    permission.write_text(json.dumps(dict(reviewer='fixture reviewer', object_labels_reviewed=True, grouping_reviewed=True,
        sources={'fixture': dict(permission_reviewed=True, attribution_reviewed=True, license='generated fixture')})))
    parent = root / 'parent'
    parent.mkdir()
    (parent / 'weights.pt').write_bytes(b'generated fixture not a real model')
    (parent / 'metadata.json').write_text(json.dumps(dict(supportedTypes=['camera'], version='fixture', weightsSha256=pack.digest(parent / 'weights.pt'))))
    monkeypatch.setattr(pack, 'prepare_crop', lambda image, box: (image.copy(), True))
    output = tmp_path / 'pack'
    result = pack.build_pack(review, permission, [], parent, output, targets={'train': 6, 'validation': 3, 'test': 3})
    return output, result, rows, permission


def export_review(directory, result, stage):
    records = [dict(review_id=r['review_id'], source_file_sha256=r['source_file_sha256'], crop_sha256=r['crop_sha256'],
        object=r['object'], decision='reviewed', colour={'black': 'visible', 'white': 'unknown'},
        shape={'rectangular': 'visible'}, element={'screen': 'unknown'}, notes='execution fixture')
        for r in result['records'] if r['stage'] == stage]
    file = directory.parent / f'{stage}.json'
    file.write_text(json.dumps(dict(contract=pack.CONTRACT, fingerprint=result['fingerprint'], stage=stage,
                                   reviewer='human fixture' if stage == 'human' else 'agent fixture', records=records)))
    return file


def test_pack_is_blind_portable_and_pending_until_both_reviews(tmp_path, monkeypatch):
    directory, result, sources, _ = fixture_pack(tmp_path, monkeypatch)
    assert result['selection']['counts'] == {'test': 3, 'validation': 3, 'train': 6}
    assert len({r['item_id'] for r in result['records']}) == 12
    html = (directory / 'human/index.html').read_text(encoding='utf-8')
    payload = json.loads(html.split('const data = ', 1)[1].split(';\n', 1)[0])
    assert len(payload['records']) == 3 and all('hints' not in r for r in payload['records'])
    assert 'PUBLISHER_HINT_ONLY' not in html
    assert 'connect-src \'none\'' in html
    assert 'PUBLISHER_HINT_ONLY' in (directory / 'agent/index.html').read_text(encoding='utf-8')
    assert all(pack.digest(r['source_image']) == r['source_image_sha256'] for r in sources)
    agent, human = export_review(directory, result, 'agent'), export_review(directory, result, 'human')
    bad = json.loads(human.read_text()); bad['records'][0]['decision'] = 'pending'; human.write_text(json.dumps(bad))
    with pytest.raises(ValueError, match='Unfinished'):
        pack.import_reviews(directory, agent, human, tmp_path / 'not-ready')
    assert not (tmp_path / 'not-ready').exists()
    human = export_review(directory, result, 'human')
    target = tmp_path / 'ready'
    report = pack.import_reviews(directory, agent, human, target)
    assert report['status'] == 'review_complete'
    reviewed_test_gate(target / 'manifest.jsonl')
    data = [json.loads(line) for line in (target / 'manifest.jsonl').read_text().splitlines()]
    assert all(r['colour']['white'] == 'unknown' and r['element']['screen'] == 'unknown' for r in data)
    assert all(r['evaluation_scope'] == 'public_dataset_diagnostic_only' for r in data)
    (target / 'human-test-review.json').write_text('{}')
    with pytest.raises(ValueError, match='missing or changed'):
        reviewed_test_gate(target / 'manifest.jsonl')


@pytest.mark.parametrize('change', ['stage', 'duplicate', 'source_hash', 'label', 'decision'])
def test_bad_review_exports_are_rejected(tmp_path, monkeypatch, change):
    directory, result, _, _ = fixture_pack(tmp_path, monkeypatch)
    file = export_review(directory, result, 'human')
    value = json.loads(file.read_text())
    if change == 'stage': value['stage'] = 'agent'
    if change == 'duplicate': value['records'][1] = value['records'][0]
    if change == 'source_hash': value['records'][0]['source_file_sha256'] = 'changed'
    if change == 'label': value['records'][0]['shape']['imaginary'] = 'visible'
    if change == 'decision': value['records'][0]['decision'] = 'pending'
    file.write_text(json.dumps(value))
    with pytest.raises(ValueError): pack.checked_review(result, 'human', file)


@pytest.mark.parametrize('change', ['selection', 'permission', 'image', 'crop', 'existing_output'])
def test_review_import_preserves_sources_and_fails_before_writing(tmp_path, monkeypatch, change):
    directory, result, _, _ = fixture_pack(tmp_path, monkeypatch)
    agent, human = export_review(directory, result, 'agent'), export_review(directory, result, 'human')
    target = tmp_path / 'ready'
    if change == 'selection':
        value = json.loads((directory / 'pack.json').read_text())
        value['records'][0]['item_id'] = 'changed'
        (directory / 'pack.json').write_text(json.dumps(value))
    elif change == 'permission':
        (directory / 'source-review.json').write_text('{}')
    elif change in ('image', 'crop'):
        row = result['records'][0]
        path = directory / row['stage'] / row['path' if change == 'image' else 'crop_path']
        cv2.imwrite(str(path), np.zeros((40, 48, 3), dtype=np.uint8))
    else:
        target.mkdir()
        (target / 'keep.txt').write_text('Keep existing data')
    with pytest.raises(ValueError):
        pack.import_reviews(directory, agent, human, target)
    if change == 'existing_output':
        assert (target / 'keep.txt').read_text() == 'Keep existing data'
    else:
        assert not target.exists()


def test_pending_permission_and_failed_foreground_are_not_inferred(tmp_path, monkeypatch):
    directory, result, _, permission = fixture_pack(tmp_path, monkeypatch)
    value = json.loads(permission.read_text())
    value['sources']['fixture']['permission_reviewed'] = False
    permission.write_text(json.dumps(value))
    with pytest.raises(ValueError, match='Pending source'):
        pack.approved_sources(permission)
    human = export_review(directory, result, 'human')
    next(r for r in result['records'] if r['stage'] == 'human')['foreground_established'] = False
    with pytest.raises(ValueError, match='Colour must remain unknown'):
        pack.checked_review(result, 'human', human)


def test_near_hash_filter_and_pending_training_gate(tmp_path):
    tree = pack.NearHashes([0, (1 << 64) - 1])
    assert tree.contains(0b1111) and not tree.contains(0b11111111)
    (tmp_path / 'preparation.json').write_text(json.dumps({'contract': pack.CONTRACT, 'status': 'awaiting_agent_and_human_review'}))
    with pytest.raises(ValueError, match='120-photo'):
        reviewed_test_gate(tmp_path / 'manifest.jsonl')


def test_eligibility_requires_counts_and_both_cohort_metrics():
    splits = {s: [dict(colour={'black': state}) for state in ('visible', 'absent') for _ in range(n)]
              for s, n in [('train', 50), ('validation', 10), ('test', 10)]}
    metrics = {h: {'perAttribute': {k: {'precision': .9, 'recall': .7} for k in LABELS[h]}} for h in ('colour','shape','element')}
    assert attribute_eligibility(splits, metrics, metrics)['eligible']['colour'] == ['black']
    metrics['colour']['perAttribute']['black']['recall'] = .59
    assert attribute_eligibility(splits, metrics, metrics)['eligible']['colour'] == []


def test_lineage_rejects_old_incomplete_ancestors_and_fingerprint_ignores_attribute_heads():
    metadata = dict(version='base', weightsSha256='sha', trainingItemIds=['one'])
    assert initialization_lineage(metadata)[0]['version'] == 'base'
    with pytest.raises(ValueError, match='incomplete'):
        initialization_lineage({**metadata, 'initializationCandidate': {'version': 'unknown'}})
    class Fixture(torch.nn.Module):
        def __init__(self):
            super().__init__()
            self.features = torch.nn.Linear(3, 4)
            self.heads = torch.nn.ModuleDict({'object': torch.nn.Linear(4, 2), 'colour': torch.nn.Linear(4, 2)})
    model = Fixture()
    before = frozen_object_fingerprint(model)
    with torch.no_grad(): model.heads['colour'].weight.add_(1)
    assert frozen_object_fingerprint(model) == before
    with torch.no_grad(): model.heads['object'].weight.add_(1)
    assert frozen_object_fingerprint(model) != before


def test_frozen_training_export_keeps_original_item_logits_and_ancestor_ids(tmp_path, monkeypatch):
    from types import SimpleNamespace
    from app.training import train_item_attributes as training
    from app.services.item_attribute_model import masked_loss
    class Fixture(torch.nn.Module):
        def __init__(self):
            super().__init__()
            self.features = torch.nn.Sequential(torch.nn.Conv2d(3, 4, 1), torch.nn.ReLU())
            self.pool = torch.nn.AdaptiveAvgPool2d(1)
            self.heads = torch.nn.ModuleDict({h: torch.nn.Linear(4, len(labels)) for h, labels in LABELS.items()})
        def forward(self, images):
            value = self.pool(self.features(images)).flatten(1)
            return {h: layer(value) for h, layer in self.heads.items()}
    rows = []
    for i, split in enumerate(('train', 'validation', 'test')):
        path = tmp_path / f'{i}.png'
        cv2.imwrite(str(path), np.random.default_rng(i + 100).integers(0, 256, (32, 40, 3), dtype=np.uint8))
        rows.append(dict(path=path.name, item_id=f'new-{i}', split=split, object='camera', source='fixture',
                         license='generated fixture', license_reviewed=True, colour={'black': 'visible'}))
    manifest = tmp_path / 'manifest.jsonl'
    manifest.write_text(''.join(json.dumps(r) + '\n' for r in rows))
    parent = tmp_path / 'parent'
    parent.mkdir(); (parent / 'metadata.json').write_text('{}')
    model = Fixture().eval()
    before = {k: v.clone() for k, v in model.state_dict().items()}
    metadata = dict(labels=LABELS, version='fixture', weightsSha256='fixture-sha', supportedTypes=['camera'],
                    trainingItemIds=['historical-item'], trainingImageHashes=['historical-image'],
                    evaluation={'object': {'samples': 10}})
    monkeypatch.setattr(training, 'load_bundle', lambda *args: (model, metadata))
    monkeypatch.setattr(training, 'prepare_crop', lambda image, box: (cv2.resize(image, (224,224)), True))
    args = SimpleNamespace(manifest=manifest, output=tmp_path / 'candidate', initialize_from=parent,
        freeze_object_head=True, cache_frozen_features=True, epochs=1, batch_size=2, fine_tune=False,
        learning_rate=.01, seed=42, device='cpu', cpu_threads=2, log_every=10, acknowledge_source_permission=True)
    training.train(args)
    exported = torch.load(args.output / 'weights.pt', weights_only=True)
    assert all(torch.equal(value, exported[k]) for k, value in before.items() if k.startswith(('features.', 'heads.object.')))
    assert not torch.equal(before['heads.colour.weight'], exported['heads.colour.weight'])
    saved = json.loads((args.output / 'metadata.json').read_text())
    assert saved['frozenObjectHead'] and 'historical-item' in saved['trainingItemIds']
    assert saved['initializationChain'][0]['version'] == 'fixture'
    assert saved['supportedAttributes'] == {'colour': [], 'shape': [], 'element': []}
    assert saved['supportedTypes'] == ['camera']
    assert all(torch.equal(before[k], v) for k, v in model.state_dict().items())
