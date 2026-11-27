"""Independent evaluation, threshold sweeps and actual-vs-predicted examples."""
import argparse
import json
from pathlib import Path

import numpy as np
import torch
from torch.utils.data import DataLoader

from .item_attribute_data import LABELS, load_manifest
from .train_item_attributes import AttributeImages, evaluate
from ..services.item_attributes import load_bundle


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--manifest', type=Path, required=True)
    p.add_argument('--model', type=Path, required=True)
    p.add_argument('--output', type=Path, required=True)
    p.add_argument('--batch-size', type=int, default=16)
    args = p.parse_args()
    if args.output.exists():
        raise ValueError('Never overwrite an evaluation report')
    splits = load_manifest(args.manifest)
    if not splits['validation'] or not splits['test']:
        raise ValueError('Validation and independent test splits are required')
    model, metadata = load_bundle(args.model.resolve(), (args.model / 'metadata.json').stat().st_mtime_ns)
    training_items = set(metadata.get('trainingItemIds', []))
    training_hashes = set(metadata.get('trainingImageHashes', []))
    if any(row['item_id'] in training_items or row['sha256'] in training_hashes for row in splits['test']):
        raise ValueError('Independent test item/image occurred in candidate training data')
    test, predictions = evaluate(model, DataLoader(AttributeImages(splits['test']), batch_size=args.batch_size), torch.device('cpu'))
    validation, validation_predictions = evaluate(model, DataLoader(AttributeImages(splits['validation']), batch_size=args.batch_size), torch.device('cpu'))
    sweeps = []
    for threshold in [.5,.55,.6,.65,.7,.75,.8,.85,.9,.95]:
        probabilities = np.asarray(validation_predictions['probabilities']['object'])
        truth = np.asarray(validation_predictions['actual']['object'])
        accepted = probabilities.max(1) >= threshold
        sweeps.append({'threshold': threshold, 'accepted': int(accepted.sum()), 'total': len(truth),
                        'acceptedAccuracy': float((probabilities.argmax(1)[accepted] == truth[accepted]).mean()) if accepted.any() else None})
        for head in ('colour', 'shape', 'element'):
            probabilities = np.asarray(validation_predictions['probabilities'][head])
            truth = np.asarray(validation_predictions['actual'][head], dtype=bool)
            known = np.asarray(validation_predictions['known'][head], dtype=bool)
            predicted = probabilities >= threshold
            tp = int((predicted & truth & known).sum())
            fp = int((predicted & ~truth & known).sum())
            fn = int((~predicted & truth & known).sum())
            sweeps.append({'head': head, 'threshold': threshold, 'knownAnnotations': int(known.sum()),
                            'precision': tp / (tp + fp) if tp + fp else None,
                            'recall': tp / (tp + fn) if tp + fn else None})
    examples = [{'itemId': row['item_id'], 'actual': row['object'],
                 'predicted': LABELS['object'][int(np.argmax(scores))], 'confidence': float(max(scores)),
                 'actualAttributes': {h: row.get(h, {}) for h in ('colour','shape','element')},
                 'attributeScores': {h: dict(zip(LABELS[h], predictions['probabilities'][h][i])) for h in ('colour','shape','element')}}
                for i, (row, scores) in enumerate(zip(splits['test'], predictions['probabilities']['object']))]
    result = {'modelVersion': metadata['version'], 'independentTest': test, 'validation': validation,
              'validationOnlyThresholdSweep': sweeps, 'examples': examples,
              'limitations': ['Threshold selection uses validation data only.', 'CNN confidence is not model accuracy or authenticity.']}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2), encoding='utf-8')


if __name__ == '__main__':
    main()
