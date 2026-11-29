"""Real tiny public-format fixtures: no live data, models or provider calls."""
import hashlib
import json
from pathlib import Path

import numpy as np
from PIL import Image
import pytest

from app.training.audit_downloaded_item_datasets import audit, crop, prepare
from app.training.item_attribute_data import load_manifest


def photo(path, seed=0):
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(np.random.default_rng(seed).integers(0, 256, (60, 80, 3), dtype=np.uint8)).save(path)


def sources(tmp_path):
    voc, fashion, coco = [tmp_path / name for name in ('voc', 'fashion', 'coco')]
    photo(voc / 'samples_for_clients/mouse.jpg')
    (voc / 'annotations').mkdir()
    (voc / 'annotations/mouse.xml').write_text(
        '<annotation><filename>mouse.jpg</filename><size><width>80</width><height>60</height></size>'
        '<object><name>mouse</name><bndbox><xmin>10</xmin><ymin>5</ymin><xmax>70</xmax>'
        '<ymax>55</ymax></bndbox></object></annotation>')
    photo(fashion / 'images/100.jpg', seed=1)
    (fashion / 'myntradataset/images').mkdir(parents=True)
    (fashion / 'myntradataset/images/100.jpg').write_bytes((fashion / 'images/100.jpg').read_bytes())
    # Same photo with different metadata IDs must still be grouped for review.
    (fashion / 'images/101.jpg').write_bytes((fashion / 'images/100.jpg').read_bytes())
    photo(fashion / 'images/102.jpg', seed=2)
    photo(fashion / 'images/103.jpg', seed=3)
    (fashion / 'styles.csv').write_text(
        'id,articleType,baseColour,productDisplayName\n'
        '100,Shirts,Navy Blue,Blue shirt\n'
        '101,Kurtas,Multi,Another product\n'
        '102,Watches,Black,Watch\n'
        '103,Sarees,Blue,Unquoted, comma\n'
        '999,Shirts,Black,Missing photo\n', encoding='utf-8')
    for split, name, seed in [('train', 'device.jpg.rf.aaa.jpg', 4),
                              ('valid', 'device.jpg.rf.bbb.jpg', 5),
                              ('test', 'different.jpg.rf.ccc.jpg', 6)]:
        photo(coco / split / name, seed=seed)
        data = {'images': [{'id': 1, 'file_name': name, 'width': 80, 'height': 60}],
                'categories': [{'id': 1, 'name': 'gamepad'}, {'id': 2, 'name': 'USB'}],
                'annotations': [{'id': 1, 'image_id': 1, 'category_id': 1, 'bbox': [10, 5, 60, 50]},
                                {'id': 2, 'image_id': 1, 'category_id': 2, 'bbox': [2, 2, 10, 10]}],
                'licenses': [{'name': 'CC BY 4.0'}]}
        (coco / split / '_annotations.coco.json').write_text(json.dumps(data))
    return voc, fashion, coco


def hashes(roots):
    return {str(p): hashlib.sha256(p.read_bytes()).hexdigest()
            for root in roots for p in root.rglob('*') if p.is_file()}


def test_source_preservation_mirror_deduplication_unknown_attributes_and_coverage(tmp_path):
    roots = sources(tmp_path)
    before = hashes(roots)
    output = tmp_path / 'private-review'
    report = prepare(*roots, output, workers=1)
    assert hashes(roots) == before
    assert report['trainingReady'] is False
    assert report['physicalItemIndependenceVerified'] is False
    assert report['sources']['kaggle_fashion']['imageFiles'] == 5
    assert report['sources']['kaggle_fashion']['candidateRows'] == 2
    assert report['sources']['kaggle_fashion']['unmappedClasses'] == {'Watches': 1}
    assert report['sources']['kaggle_fashion']['malformedCsvLines'] == [5]
    assert report['sources']['kaggle_fashion']['missingImageIds'] == ['999']
    assert report['sources']['roboflow_electronics']['unmappedClasses'] == {'USB': 3}
    assert sum(len(subs) for subs in report['all22Subcategories'].values()) == 22
    assert report['all22Subcategories']['devices']['gaming']['controller'] == 3
    assert report['all22Subcategories']['books']['fiction']['book'] == 0
    rows = [json.loads(line) for line in (output / 'review-before-training.jsonl').read_text().splitlines()]
    fashion = [r for r in rows if r['source'] == 'kaggle_fashion']
    assert fashion[0]['colour'] == {'blue': 'visible'}
    assert fashion[1]['colour'] == {}  # Multi does not mean "all colours".
    assert all(r['shape'] == r['element'] == {} for r in rows)
    assert all(r['physical_item_id'] is None and r['split'] == 'UNASSIGNED' for r in rows)
    assert all(r['license_reviewed'] is False and r['labels_reviewed'] is False for r in rows)
    assert fashion[0]['candidate_group_id'] == fashion[1]['candidate_group_id']
    with pytest.raises(ValueError):
        load_manifest(output / 'review-before-training.jsonl')


def test_changed_exports_and_cross_dataset_copies_are_not_independent(tmp_path):
    roots = sources(tmp_path)
    shared = roots[0] / 'samples_for_clients/mouse.jpg'
    target = roots[2] / 'test/different.jpg.rf.ccc.jpg'
    target.write_bytes(shared.read_bytes())
    report, rows, _ = audit(*roots, workers=1)
    assert report['crossPublisherSplitReviewGroups']
    assert any(set(group['sourceSplits']) == {'train', 'validation'}
               for group in report['crossPublisherSplitReviewGroups'])
    assert report['crossDatasetReviewGroups']
    assert report['multiObjectOrConflictingGroups']
    coco = [r for r in rows if r['source'] == 'roboflow_electronics']
    grouped = {r['source_split']: r['candidate_group_id'] for r in coco}
    assert grouped['train'] == grouped['validation']


def test_invalid_boxes_dimensions_and_escaped_paths_are_not_imported(tmp_path):
    roots = sources(tmp_path)
    for split, change in [('train', {'file_name': '../../outside.jpg'}),
                          ('valid', {'width': 900})]:
        path = roots[2] / split / '_annotations.coco.json'
        data = json.loads(path.read_text())
        data['images'][0].update(change)
        path.write_text(json.dumps(data))
    path = roots[2] / 'test/_annotations.coco.json'
    data = json.loads(path.read_text())
    data['annotations'][0]['bbox'] = [-1, 0, 50, 50]
    path.write_text(json.dumps(data))
    report, rows, _ = audit(*roots, workers=1)
    assert report['invalidAnnotationsAndImages']
    assert not [r for r in rows if r['source'] == 'roboflow_electronics']
    for bad in ([0, 0, float('nan'), 1], [0, 0, 0, 0], [0, 0, 100, 100]):
        with pytest.raises(ValueError):
            crop(bad, 80, 60, xywh=True)


def test_preview_never_overwrites_or_writes_inside_sources(tmp_path):
    roots = sources(tmp_path)
    before = hashes(roots)
    with pytest.raises(ValueError, match='separate'):
        prepare(*roots, roots[0] / 'output')
    existing = tmp_path / 'existing'
    existing.mkdir()
    (existing / 'keep.txt').write_text('preserve')
    with pytest.raises(ValueError, match='never overwrite'):
        prepare(*roots, existing)
    assert (existing / 'keep.txt').read_text() == 'preserve'
    assert hashes(roots) == before
