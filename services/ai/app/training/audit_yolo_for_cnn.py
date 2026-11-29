"""Inspect an existing item YOLO dataset and prepare a review-only CNN crop pack.

No downloads, training, source edits, invented attributes or permission declarations.
"""
import argparse
import hashlib
import json
import math
from pathlib import Path

import cv2
import yaml

# These are object-label translations, not labels inferred from listing choices.
DIRECT_TYPES = {
    'camera': 'camera', 'headphones': 'headphones', 'laptop': 'laptop',
    'cell phone': 'smartphone', 'microphone': 'microphone', 'drill': 'drill',
    'hammer': 'hammer', 'screwdriver': 'screwdriver', 'wrench': 'wrench',
    'car': 'car', 'motorcycle': 'motorcycle', 'bicycle': 'bicycle', 'book': 'book',
}
CONTEXT_TYPES = {'chair': ['event_chair'], 'table': ['event_table'],
                 'tent': ['event_tent', 'camping_tent']}
SPLITS = {'train': 'train', 'val': 'validation', 'test': 'test'}


def audit(dataset_yaml):
    dataset_yaml = Path(dataset_yaml).resolve()
    configuration = yaml.safe_load(dataset_yaml.read_text(encoding='utf-8'))
    root = Path(configuration.get('path', dataset_yaml.parent))
    root = (dataset_yaml.parent / root).resolve() if not root.is_absolute() else root.resolve()
    names = configuration.get('names')
    if isinstance(names, dict):
        names = [names[i] for i in range(len(names))]
    if not isinstance(names, list) or not names or len(set(names)) != len(names):
        raise ValueError('A valid YOLO object vocabulary is required')
    report = {
        'purpose': 'cnn_object_recognition_reuse_audit', 'sourceClasses': names,
        'trainingReady': False, 'images': {}, 'perClass': {}, 'invalidFiles': [],
        'crossSplitExactDuplicates': [], 'crossSplitSimilarImageCandidates': [],
        'availableAnnotations': ['object_class', 'object_box'],
        'missingAnnotations': ['colour', 'shape', 'visible_parts', 'condition', 'photo_risk', 'authenticity'],
        'directObjectMappings': {k: v for k, v in DIRECT_TYPES.items() if k in names},
        'contextMappingsForReview': {k: v for k, v in CONTEXT_TYPES.items() if k in names},
        'unsupportedSourceClasses': [k for k in names if k not in DIRECT_TYPES and k not in CONTEXT_TYPES],
        'sourceItemGroupingVerified': False,
    }
    counts = {name: {s: {'images': 0, 'boxes': 0, 'smallCropsUnder32px': 0} for s in SPLITS.values()} for name in names}
    decoded, source_ids, similar = {}, {}, {}
    digest = hashlib.sha256(dataset_yaml.read_bytes())
    rows = []
    for source_split, split in SPLITS.items():
        folder = Path(configuration.get(source_split, f'images/{source_split}'))
        folder = (root / folder).resolve() if not folder.is_absolute() else folder.resolve()
        if not folder.is_relative_to(root):
            raise ValueError('Image splits must stay inside the existing dataset')
        image_paths = sorted(p for p in folder.rglob('*') if p.suffix.lower() in {'.jpg', '.jpeg', '.png', '.webp'})
        report['images'][split] = len(image_paths)
        for path in image_paths:
            if not path.resolve().is_relative_to(root):
                raise ValueError('Source images must stay inside the dataset')
            relative = path.relative_to(root).as_posix()
            source_bytes = path.read_bytes()
            digest.update(relative.encode() + hashlib.sha256(source_bytes).digest())
            image = cv2.imread(str(path))
            if image is None:
                report['invalidFiles'].append({'path': relative, 'reason': 'unreadable_image'})
                continue
            height, width = image.shape[:2]
            image_hash = hashlib.sha256(image.tobytes()).hexdigest()
            group = source_ids.get(path.stem)
            if group and group[0] != split:
                report['crossSplitExactDuplicates'].append({'first': group[1], 'second': relative, 'kind': 'source_image_id'})
            source_ids[path.stem] = (split, relative)
            previous = decoded.get(image_hash)
            if previous and previous[0] != split:
                report['crossSplitExactDuplicates'].append({'first': previous[1], 'second': relative, 'kind': 'decoded_image'})
            decoded[image_hash] = (split, relative)
            small = cv2.resize(cv2.cvtColor(image, cv2.COLOR_BGR2GRAY), (9, 8))
            signature = (small[:, 1:] > small[:, :-1]).tobytes()
            previous = similar.get(signature)
            if previous and previous[0] != split:
                report['crossSplitSimilarImageCandidates'].append({'first': previous[1], 'second': relative})
            similar[signature] = (split, relative)
            label = root / 'labels' / source_split / path.relative_to(folder).with_suffix('.txt')
            if not label.resolve().is_relative_to(root):
                raise ValueError('Labels must stay inside the dataset')
            if not label.is_file():
                report['invalidFiles'].append({'path': relative, 'reason': 'missing_labels'})
                continue
            label_bytes = label.read_bytes()
            digest.update(label.relative_to(root).as_posix().encode() + label_bytes)
            seen = set()
            for line, text in enumerate(label_bytes.decode('utf-8').splitlines(), 1):
                if not text.strip():
                    continue
                try:
                    values = [float(v) for v in text.split()]
                    if len(values) != 5 or not all(math.isfinite(v) for v in values):
                        raise ValueError()
                    category, x, y, w, h = values
                    if not category.is_integer() or not 0 <= category < len(names) or not all(0 <= v <= 1 for v in (x, y, w, h)) or w <= 0 or h <= 0:
                        raise ValueError()
                    name = names[int(category)]
                    box = [max(0, x - w / 2), max(0, y - h / 2), min(1, x + w / 2), min(1, y + h / 2)]
                    if box[0] >= box[2] or box[1] >= box[3]:
                        raise ValueError()
                except (ValueError, UnicodeError):
                    report['invalidFiles'].append({'path': label.relative_to(root).as_posix(), 'line': line, 'reason': 'invalid_box'})
                    continue
                count = counts[name][split]
                count['boxes'] += 1
                count['smallCropsUnder32px'] += int(min((box[2] - box[0]) * width, (box[3] - box[1]) * height) < 32)
                seen.add(name)
                rows.append({
                    'source_image': relative, 'source_image_sha256': image_hash, 'source_class': name,
                    'source_image_group': f'openimages-image-{path.stem}', 'physical_item_id': None,
                    'split': split, 'suggested_object': DIRECT_TYPES.get(name),
                    'mapping_candidates': CONTEXT_TYPES.get(name, []), 'box': box,
                    'colour': {}, 'shape': {}, 'element': {},
                    'license_reviewed': False, 'attribution_reviewed': False, 'grouping_reviewed': False,
                    'review_status': 'needs_review',
                })
            for name in seen:
                counts[name][split]['images'] += 1
    report['perClass'] = counts
    report['candidateObjectCrops'] = len(rows)
    report['missingTestClasses'] = [name for name in names if not counts[name]['test']['images']]
    report['sparseEvaluationClasses'] = [name for name in names if min(counts[name][s]['images'] for s in ('validation', 'test')) < 10]
    report['typesWithExamplesInAllSplits'] = [DIRECT_TYPES[name] for name in names if name in DIRECT_TYPES and all(counts[name][s]['images'] for s in SPLITS.values())]
    report['sourceFingerprint'] = digest.hexdigest()
    for filename, key in [('preparation_result.json', 'existingPreparation'), ('provenance.json', 'existingProvenance')]:
        if (root / filename).is_file():
            value = json.loads((root / filename).read_text(encoding='utf-8'))
            report[key] = {k: value[k] for k in ('sourcePermissionAcknowledgedByCaller', 'imageLicencesIndividuallyVerified',
                'itemLevelIndependenceVerified', 'individualPhotographerAttributionCollected') if k in value}
    report['conclusion'] = 'Potential object-classification data after review; not an attribute or authenticity training dataset.'
    report['blockingReview'] = [
        'Verify physical-item/source grouping and suspected cross-split duplicates.',
        'Review image licence/attribution records; existing acknowledgement is retained, not expanded.',
        'Review generic chair/table/tent mappings and add missing/sparse independent test examples.',
        'Add human colour/shape/part annotations before training those heads; leave unknown attributes masked.',
    ]
    return report, rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--dataset', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    if args.output.exists():
        raise ValueError('Choose a new output directory; audits never overwrite earlier work')
    if args.output.resolve().is_relative_to(args.dataset.resolve().parent):
        raise ValueError('Keep review output separate from the original YOLO dataset')
    report, rows = audit(args.dataset)
    args.output.mkdir(parents=True, exist_ok=False)
    (args.output / 'suitability.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    (args.output / 'object-crop-review.jsonl').write_text(''.join(json.dumps(row) + '\n' for row in rows), encoding='utf-8')
    (args.output / 'README.txt').write_text(
        'Review only: source_image paths refer to the unchanged original YOLO dataset.\n'
        'This is not a training manifest. Review licences, attribution, grouping, crops and mappings first.\n'
        'Do not convert unknown colour/shape/part labels into absent labels.\n'
        'The existing train_item_attributes manifest format applies after review.\n', encoding='utf-8')
    print(json.dumps({k: report[k] for k in ('images', 'candidateObjectCrops', 'missingTestClasses', 'sparseEvaluationClasses', 'trainingReady', 'conclusion')}, indent=2))


if __name__ == '__main__':
    main()
