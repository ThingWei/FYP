import hashlib
import json

import cv2
import numpy as np
import pytest
import yaml

from app.training.audit_yolo_for_cnn import audit


def dataset(tmp_path):
    for index, split in enumerate(('train', 'val', 'test')):
        images, labels = tmp_path / 'images' / split, tmp_path / 'labels' / split
        images.mkdir(parents=True)
        labels.mkdir(parents=True)
        cv2.imwrite(str(images / f'{split}.png'), np.random.default_rng(index).integers(0, 256, (64, 64, 3), dtype=np.uint8))
        (labels / f'{split}.txt').write_text('0 0.5 0.5 0.8 0.8\n1 0.3 0.3 0.1 0.1\n2 0.5 0.5 0.5 0.5\n' + ('3 0.5 0.5 0.5 0.5\n' if split == 'train' else ''))
    path = tmp_path / 'data.yaml'
    path.write_text(yaml.safe_dump({'path': str(tmp_path), 'train': 'images/train', 'val': 'images/val',
                                    'test': 'images/test', 'names': ['camera', 'cell phone', 'tent', 'hammer']}))
    return path


def test_existing_yolo_is_object_only_and_source_is_unchanged(tmp_path):
    path = dataset(tmp_path)
    before = {p: hashlib.sha256(p.read_bytes()).hexdigest() for p in tmp_path.rglob('*') if p.is_file()}
    report, rows = audit(path)
    assert report['images'] == {'train': 1, 'validation': 1, 'test': 1}
    assert report['missingTestClasses'] == ['hammer']
    assert 'smartphone' in report['typesWithExamplesInAllSplits']
    assert report['trainingReady'] is False
    assert report['contextMappingsForReview']['tent'] == ['event_tent', 'camping_tent']
    for row in rows:
        assert row['colour'] == row['shape'] == row['element'] == {}
        assert row['license_reviewed'] is False and row['physical_item_id'] is None
        if row['source_class'] == 'tent':
            assert row['suggested_object'] is None
    assert before == {p: hashlib.sha256(p.read_bytes()).hexdigest() for p in before}


def test_cross_split_duplicate_and_bad_boxes_are_reported(tmp_path):
    path = dataset(tmp_path)
    (tmp_path / 'images/test/test.png').write_bytes((tmp_path / 'images/train/train.png').read_bytes())
    (tmp_path / 'labels/val/val.txt').write_text('0 nan 0.5 0.5 0.5\n')
    report, rows = audit(path)
    assert report['crossSplitExactDuplicates']
    assert report['invalidFiles'][0]['reason'] == 'invalid_box'
    assert all(row['split'] != 'validation' for row in rows)


def test_audit_rejects_sources_outside_dataset(tmp_path):
    path = dataset(tmp_path)
    config = yaml.safe_load(path.read_text())
    config['test'] = '../elsewhere'
    path.write_text(yaml.safe_dump(config))
    with pytest.raises(ValueError, match='inside'):
        audit(path)
