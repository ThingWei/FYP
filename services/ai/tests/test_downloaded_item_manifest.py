import hashlib
import json
from pathlib import Path

import cv2
import numpy as np
import pytest

from app.training.prepare_downloaded_item_manifest import build
from app.training.item_attribute_data import load_manifest, evaluation_context


def review_pack(tmp_path):
    root = tmp_path / 'downloads'
    review = root / 'review'
    review.mkdir(parents=True)
    images = root / 'source-images'
    images.mkdir()
    rows = []
    for i in range(40):
        path = images / f'{i}.png'
        cv2.imwrite(str(path), np.random.default_rng(i).integers(0, 256, (96, 96, 3), dtype=np.uint8))
        rows.append({'source_image': str(path), 'source_image_sha256': hashlib.sha256(path.read_bytes()).hexdigest(),
                     'source': 'fixture', 'source_url': 'https://example.org/fixture', 'source_class': 'camera',
                     'source_image_id': str(i), 'source_split': 'train', 'suggested_object': 'camera',
                     'candidate_group_id': f'group-{i}', 'box': None,
                     'colour': {'black': 'visible'}, 'shape': {}, 'element': {}})
    # Same source image and crop repeated under a new source identity.
    rows.append(rows[0] | {'source_image_id': 'copy'})
    path = review / 'review-before-training.jsonl'
    path.write_text(''.join(json.dumps(r) + '\n' for r in rows), encoding='utf-8')
    return review, rows


def test_cpu_manifest_is_portable_object_only_and_requires_real_review(tmp_path):
    review, source = review_pack(tmp_path)
    before = {r['source_image']: hashlib.sha256(Path(r['source_image']).read_bytes()).hexdigest() for r in source}
    output = tmp_path / 'cpu-data'
    result = build(review, output, max_per_type=30)
    assert result['rows'] == 30
    assert result['excluded']['duplicate_instance_copies'] == 1
    assert result['trainingReady'] is False
    assert all(result['perType']['camera'].values())
    rows = [json.loads(line) for line in (output / 'manifest.jsonl').read_text().splitlines()]
    assert all(r['colour'] == r['shape'] == r['element'] == {} for r in rows)
    assert all(r['license_reviewed'] is False and r['labels_reviewed'] is False for r in rows)
    assert all((output / r['path']).is_file() and not Path(r['path']).is_absolute() for r in rows)
    assert before == {p: hashlib.sha256(Path(p).read_bytes()).hexdigest() for p in before}
    with pytest.raises(ValueError, match='review pending'):
        load_manifest(output / 'manifest.jsonl')
    # Setting just a permission flag must not bypass the pending review gate.
    (output / 'manifest.jsonl').write_text('\n'.join(json.dumps(r | {'license_reviewed': True}) for r in rows))
    with pytest.raises(ValueError, match='review pending'):
        load_manifest(output / 'manifest.jsonl')


def test_explicit_fixture_reviews_enable_existing_loader_without_split_leakage(tmp_path):
    review, _ = review_pack(tmp_path)
    decision = tmp_path / 'fixture-review.json'
    decision.write_text(json.dumps({'reviewer': 'test fixture', 'reviewed_at': '2026-11-27',
        'object_labels_reviewed': True, 'grouping_reviewed': True,
        'sources': {'fixture': {'permission_reviewed': True, 'attribution_reviewed': True,
                                'license': 'own generated test images'}}}))
    (decision.parent / 'ATTRIBUTION.md').write_text('Generated fixture images; original source preserved.')
    output = tmp_path / 'approved-fixture'
    result = build(review, output, source_review=decision)
    assert result['trainingReady'] is True
    assert result['reviewRequired'] is None
    splits = load_manifest(output / 'manifest.jsonl')
    assert all(splits.values())
    assert sum(len(rows) for rows in splits.values()) == 40
    assert (output / 'source-review.json').is_file()
    assert (output / 'ATTRIBUTION.md').read_text() == 'Generated fixture images; original source preserved.'


def test_copies_conflicting_labels_and_related_views_are_not_independent(tmp_path):
    review, rows = review_pack(tmp_path)
    # A different photo known to be related must stay with the original.
    rows[1]['candidate_group_id'] = rows[0]['candidate_group_id']
    # One identical crop with conflicting object labels must be withheld.
    rows.append(rows[2] | {'suggested_object': 'laptop'})
    (review / 'review-before-training.jsonl').write_text('\n'.join(json.dumps(r) for r in rows))
    output = tmp_path / 'grouped'
    result = build(review, output)
    assert result['excluded']['same_crop_conflicting_object_labels'] == 2
    actual = [json.loads(line) for line in (output / 'manifest.jsonl').read_text().splitlines()]
    matched = [r for r in actual if r['source_records'][0]['source_image_id'] in ('0', '1')]
    assert len(matched) == 2
    assert len({r['item_id'] for r in matched}) == len({r['split'] for r in matched}) == 1


def test_preparation_refuses_changed_sources_external_paths_and_overwriting(tmp_path):
    review, rows = review_pack(tmp_path)
    output = tmp_path / 'existing'
    output.mkdir()
    with pytest.raises(ValueError, match='never overwritten'):
        build(review, output)
    rows[0]['source_image_sha256'] = 'wrong'
    (review / 'review-before-training.jsonl').write_text('\n'.join(json.dumps(r) for r in rows))
    with pytest.raises(ValueError, match='changed after'):
        build(review, tmp_path / 'changed')
    rows[0]['source_image'] = str(tmp_path / 'outside.png')
    (review / 'review-before-training.jsonl').write_text('\n'.join(json.dumps(r) for r in rows))
    with pytest.raises(ValueError, match='stay inside'):
        build(review, tmp_path / 'outside')


def test_review_exclusions_are_applied_before_sampling_and_remain_diagnostic(tmp_path):
    review, rows = review_pack(tmp_path)
    rows[1]['suggested_object'] = 'smartwatch'
    (review / 'review-before-training.jsonl').write_text('\n'.join(json.dumps(r) for r in rows))
    decision = tmp_path / 'review.json'
    decision.write_text(json.dumps({'reviewer': 'fixture', 'reviewed_at': '2026-11-28',
        'object_labels_reviewed': True, 'grouping_reviewed': True,
        'review_scope': 'mapping checks and sampled images; not every image manually reviewed',
        'excluded_types': ['smartwatch'],
        'excluded_instances': [{'source_image_sha256': rows[2]['source_image_sha256'],
                                'object': 'camera', 'reason': 'reviewed incorrect crop'}],
        'sources': {'fixture': {'permission_reviewed': True, 'attribution_reviewed': True,
                                'license': 'generated fixture images'}}}))
    output = tmp_path / 'filtered'
    report = build(review, output, source_review=decision)
    assert report['trainingReady'] is True
    assert report['allImagesIndividuallyReviewed'] is False
    assert report['heads']['object'] == 'source_labels_accepted_for_public_experiment'
    assert report['excluded']['type_withheld_after_visual_review'] == 1
    assert report['excluded']['instance_withheld_after_visual_review'] == 1
    splits = load_manifest(output / 'manifest.jsonl')
    assert not any(r['object'] == 'smartwatch' for cohort in splits.values() for r in cohort)
    context = evaluation_context(splits)
    assert context['kind'] == 'public_dataset_diagnostic'
    assert context['physicalItemIndependenceVerified'] is False
    assert context['realRentalPhotoEvaluation'] == 'not_evaluated'
    assert (output / 'README.md').read_text().startswith('# CPU item-type dataset')
    assert 'Ready for the recorded' in (output / 'README.md').read_text()


def test_legacy_manifest_evaluation_context_is_not_relabelled(tmp_path):
    context = evaluation_context({'train': [], 'validation': [], 'test': [{'source': 'local_reviewed'}]})
    assert context['kind'] == 'held_out_manifest'
    assert context['scope'] == 'public_and_local'
    assert context['physicalItemIndependenceVerified'] is None
