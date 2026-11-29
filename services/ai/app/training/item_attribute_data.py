"""Auditable JSONL annotations and item-disjoint splits for attribute recognition."""
import hashlib
import json
from pathlib import Path

from ..services.item_domains import PRODUCT_TYPES

CATALOGUE = sorted({kind for subcats in PRODUCT_TYPES.values() for types in subcats.values() for kind in types})
LABELS = {
    'object': CATALOGUE,
    'colour': ['black', 'white', 'grey', 'red', 'orange', 'yellow', 'green', 'blue', 'purple', 'pink', 'brown', 'silver', 'gold', 'transparent'],
    # Multi-label visible geometry: a cylindrical item may also have circular ends.
    'shape': ['rectangular', 'square', 'circular', 'oval', 'cylindrical', 'triangular', 'elongated', 'irregular'],
    'element': ['screen', 'camera', 'buttons', 'charging_port', 'keyboard', 'touchpad', 'ports',
                'wheels', 'handlebars', 'saddle', 'pedals', 'frame', 'lens', 'camera_body', 'display',
                'controls', 'cover', 'spine', 'pages', 'sleeves', 'collar', 'pockets', 'handle',
                'legs', 'seat', 'tabletop', 'zipper', 'strap', 'power_cable', 'blade', 'drill_chuck',
                'racket_head', 'strings', 'tent_poles', 'canopy', 'speaker_grille', 'earcups'],
}
LABEL_VERSION = 'renthub-attribute-labels-v1'
SPLITS = ('train', 'validation', 'test')
STATES = {'visible', 'absent', 'unknown', 'obscured'}


def load_manifest(path):
    """Reject leakage before training, including reused source images and crops."""
    import cv2
    path = Path(path).resolve()
    splits = {s: [] for s in SPLITS}
    items, hashes, perceptual = {}, {}, {}
    for line, text in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
        if not text.strip():
            continue
        row = json.loads(text)
        if 'review_status' in row and row['review_status'] != 'approved':
            raise ValueError(f'Dataset review pending at line {line}; review permissions, attribution, labels and grouping before training')
        split = row.get('split')
        if split not in splits or row.get('object') not in CATALOGUE or not row.get('item_id'):
            raise ValueError(f'Invalid object, item_id or split at line {line}')
        if row.get('license_reviewed') is not True or not row.get('license') or not row.get('source'):
            raise ValueError(f'Unreviewed source/licence at line {line}')
        image_path = (path.parent / row['path']).resolve()
        if not image_path.is_relative_to(path.parent):
            raise ValueError('Image paths must stay inside the manifest directory')
        image = cv2.imread(str(image_path))
        if image is None:
            raise ValueError(f'Unreadable image at line {line}')
        digest = hashlib.sha256(image.tobytes()).hexdigest()
        small = cv2.resize(cv2.cvtColor(image, cv2.COLOR_BGR2GRAY), (9, 8))
        bits = (small[:, 1:] > small[:, :-1]).flatten()
        dhash = sum(int(v) << i for i, v in enumerate(bits))
        for mapping, key in ((items, row['item_id']), (hashes, digest), (perceptual, dhash)):
            if key in mapping and mapping[key] != split:
                raise ValueError(f'Item/source-image/perceptual duplicate crosses splits at line {line}')
            mapping[key] = split
        for head in ('colour', 'shape', 'element'):
            annotations = row.get(head, {})
            if not isinstance(annotations, dict) or any(k not in LABELS[head] or v not in STATES for k, v in annotations.items()):
                raise ValueError(f'Invalid {head} annotation at line {line}')
        bounds = row.get('box')
        if bounds is not None and (len(bounds) != 4 or not all(isinstance(v, (int, float)) and 0 <= v <= 1 for v in bounds)
                                   or bounds[0] >= bounds[2] or bounds[1] >= bounds[3]):
            raise ValueError(f'Invalid normalized crop at line {line}')
        row['path'] = image_path
        row['sha256'] = digest
        splits[split].append(row)
    return splits


def coverage(splits):
    types = {kind: {s: sum(r['object'] == kind for r in rows) for s, rows in splits.items()} for kind in CATALOGUE}
    attributes = {head: {label: {s: sum(r.get(head, {}).get(label) == 'visible' for r in rows)
                                      for s, rows in splits.items()} for label in LABELS[head]}
                  for head in ('colour', 'shape', 'element')}
    negatives = {head: {label: {s: sum(r.get(head, {}).get(label) == 'absent' for r in rows)
                                     for s, rows in splits.items()} for label in LABELS[head]}
                 for head in ('colour', 'shape', 'element')}
    return {'labelVersion': LABEL_VERSION, 'targetTypes': len(CATALOGUE), 'perType': types,
            'supportedTypes': [kind for kind, counts in types.items() if all(counts.values())],
            'perAttributePositiveSamples': attributes,
            'perAttributeNegativeSamples': negatives,
            'attributeSupportRule': 'Reviewed positive and negative examples in train, validation and test; not an accuracy guarantee',
            'supportedAttributes': {h: [k for k, counts in labels.items() if all(counts.values()) and all(negatives[h][k].values())]
                                    for h, labels in attributes.items()},
            'localIndependentTestItems': len({r['item_id'] for r in splits['test'] if r['source'] == 'local_reviewed'})}


def evaluation_context(splits):
    """Keep a source-group experiment distinct from independent real-photo tests."""
    rows = [row for cohort in splits.values() for row in cohort]
    diagnostic = any(r.get('evaluation_scope') == 'public_dataset_diagnostic_only' for r in rows)
    local_test = any(r.get('source') == 'local_reviewed' for r in splits.get('test', []))
    return {
        'scope': 'public_and_local' if local_test else 'public_only',
        'kind': 'public_dataset_diagnostic' if diagnostic else 'held_out_manifest',
        'physicalItemIndependenceVerified': False if diagnostic else None,
        'realRentalPhotoEvaluation': 'local_manifest_cohort' if local_test else 'not_evaluated',
        'reviewScopes': sorted({r['review_scope'] for r in rows if isinstance(r.get('review_scope'), str)}),
    }
