"""Apply explicit, crop-reviewed attributes without changing source labels or splits."""
import argparse
import hashlib
import json
import shutil
from pathlib import Path

from .item_attribute_data import LABELS, STATES, coverage, load_manifest
from ..services.item_attribute_model import PREPROCESSING
from ..services.item_attributes import prepare_crop


def row_key(row):
    return json.dumps([row['path'], row.get('box'), row['object']], separators=(',', ':'))


def prepare(manifest, annotations, output):
    import cv2
    cv2.setNumThreads(1)
    manifest, annotations, output = (Path(p).resolve() for p in (manifest, annotations, output))
    if output.exists():
        raise ValueError('Output already exists; never overwrite a dataset')
    if output.is_relative_to(manifest.parent) or manifest.parent.is_relative_to(output):
        raise ValueError('Use a separate sibling dataset directory')
    load_manifest(manifest)  # Permission, vocabulary, images and split-leakage checks.
    raw = manifest.read_bytes()
    rows = [json.loads(line) for line in raw.decode('utf-8').splitlines() if line.strip()]
    review = json.loads(annotations.read_text(encoding='utf-8'))
    if (review.get('source_manifest_sha256') != hashlib.sha256(raw).hexdigest()
            or review.get('preprocessing') != PREPROCESSING
            or review.get('source_permission_acknowledged') is not True
            or not review.get('reviewer') or not review.get('method') or not review.get('definitions')):
        raise ValueError('Explicit source permission, reviewer, method, definitions and matching manifest required')
    by_key = {row_key(row): row for row in rows}
    changes, excluded_paths = {}, set()
    for entry in review.get('records', []):
        key = row_key(entry)
        if key in changes or key not in by_key:
            raise ValueError('Duplicate or unmatched review record')
        row = by_key[key]
        if entry.get('split') != row['split'] or entry.get('item_id') != row['item_id']:
            raise ValueError('Review cannot change split or item grouping')
        image_path = (manifest.parent / row['path']).resolve()
        if hashlib.sha256(image_path.read_bytes()).hexdigest() != entry.get('source_file_sha256'):
            raise ValueError('Reviewed source image fingerprint changed')
        crop, foreground = prepare_crop(cv2.imread(str(image_path)), row.get('box'))
        if (entry.get('crop_sha256') != hashlib.sha256(crop.tobytes()).hexdigest()
                or entry.get('foreground_established') is not foreground):
            raise ValueError('Reviewed preprocessing crop changed')
        if entry.get('decision') == 'exclude_source_image':
            if not entry.get('note'):
                raise ValueError('Exclusion requires a review reason')
            excluded_paths.add(row['path'])
        elif entry.get('decision') == 'annotate':
            for head in ('colour', 'shape', 'element'):
                states = entry.get(head)
                if not isinstance(states, dict) or any(k not in LABELS[head] or v not in STATES for k, v in states.items()):
                    raise ValueError('Use explicit vocabulary states; missing attributes remain unknown')
            if not foreground and any(v in ('visible', 'absent') for v in entry['colour'].values()):
                raise ValueError('Colour must remain unknown when foreground is not established')
        else:
            raise ValueError('Explicit annotation or source-image exclusion decision required')
        changes[key] = entry
    if not changes:
        raise ValueError('No reviewed characteristics supplied')
    output.mkdir(parents=True)
    final, copied = [], set()
    for row in rows:
        if row['path'] in excluded_paths:
            continue
        entry = changes.get(row_key(row))
        if entry:
            for head in ('colour', 'shape', 'element'):
                row[head] = entry[head]
            row['characteristics_review'] = {'review_id': entry['review_id'], 'reviewer': review['reviewer'],
                'method': review['method'], 'crop_sha256': entry['crop_sha256'], 'note': entry.get('note', '')}
        if row['path'] not in copied:
            destination = output / row['path']
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(manifest.parent / row['path'], destination)
            copied.add(row['path'])
        final.append(row)
    target = output / 'manifest.jsonl'
    target.write_text(''.join(json.dumps(row) + '\n' for row in final), encoding='utf-8')
    for name in ('source-review.json', 'ATTRIBUTION.md'):
        if (manifest.parent / name).is_file():
            shutil.copyfile(manifest.parent / name, output / name)
    shutil.copyfile(annotations, output / 'characteristics-review.json')
    report = {'sourceManifestSha256': review['source_manifest_sha256'],
        'annotationSha256': hashlib.sha256(annotations.read_bytes()).hexdigest(),
        'manifestSha256': hashlib.sha256(target.read_bytes()).hexdigest(),
        'reviewedCrops': len(changes), 'excludedSourceImages': sorted(excluded_paths),
        'annotatedRows': sum('characteristics_review' in row for row in final),
        'rows': len(final), 'images': len(copied), 'splitsPreserved': True,
        'evaluationScope': 'public_dataset_diagnostic_only', 'realRentalPhotoEvaluation': 'not_evaluated',
        'coverage': coverage(load_manifest(target))}
    (output / 'preparation.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--manifest', type=Path, required=True)
    parser.add_argument('--annotations', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    report = prepare(args.manifest, args.annotations, args.output)
    print(json.dumps({k: v for k, v in report.items() if k != 'coverage'}, indent=2), flush=True)


if __name__ == '__main__':
    main()
