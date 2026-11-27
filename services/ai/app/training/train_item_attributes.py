"""Train a real multi-head CNN; candidate export never overwrites deployed models."""
import argparse
import copy
import hashlib
import json
import random
from pathlib import Path

import cv2
import numpy as np
import torch
from torch.utils.data import Dataset, DataLoader
from sklearn.metrics import accuracy_score, confusion_matrix, precision_recall_fscore_support

from .item_attribute_data import LABELS, LABEL_VERSION, load_manifest, coverage
from .train_image_risk import initialization_model, candidate_directory
from ..services.item_attribute_model import AttributeCNN, CONTRACT, PREPROCESSING, masked_loss
from ..services.item_attributes import prepare_crop, tensor_from_crop


class AttributeImages(Dataset):
    def __init__(self, rows):
        self.rows = rows

    def __len__(self):
        return len(self.rows)

    def __getitem__(self, index):
        row = self.rows[index]
        crop, foreground = prepare_crop(cv2.imread(str(row['path'])), row.get('box'))
        targets = {'object': torch.tensor(LABELS['object'].index(row['object']))}
        masks = {'object': torch.tensor(True)}
        for head in ('colour', 'shape', 'element'):
            states = row.get(head, {})
            targets[head] = torch.tensor([float(states.get(k) == 'visible') for k in LABELS[head]])
            masks[head] = torch.tensor([states.get(k) in ('visible', 'absent') and (head != 'colour' or foreground)
                                        for k in LABELS[head]])
        return tensor_from_crop(crop), targets, masks


def evaluate(model, loader, device, threshold=.70):
    model.eval()
    actual, predicted, scores, known = ({h: [] for h in LABELS} for _ in range(4))
    loss_sum, correct, count = 0., 0, 0
    with torch.inference_mode():
        for images, targets, masks in loader:
            images = images.to(device)
            targets = {h: v.to(device) for h, v in targets.items()}
            masks = {h: v.to(device) for h, v in masks.items()}
            outputs = model(images)
            loss_sum += float(masked_loss(outputs, targets, masks)) * len(images)
            guess = outputs['object'].argmax(1)
            correct += int((guess == targets['object']).sum())
            count += len(images)
            for head, logits in outputs.items():
                probability = logits.softmax(1) if head == 'object' else logits.sigmoid()
                scores[head].extend(probability.cpu().tolist())
                predicted[head].extend((guess if head == 'object' else probability >= threshold).cpu().tolist())
                actual[head].extend(targets[head].cpu().tolist())
                known[head].extend(masks[head].cpu().tolist())
    metrics = {'loss': loss_sum / max(1, count), 'accuracy': correct / max(1, count), 'samples': count}
    p, r, f, n = precision_recall_fscore_support(actual['object'], predicted['object'],
                                               labels=list(range(len(LABELS['object']))), zero_division=0)
    present = n > 0
    metrics['object'] = {'samples': count, 'accuracy': float(accuracy_score(actual['object'], predicted['object'])),
                         'precision': float(p[present].mean()), 'recall': float(r[present].mean()), 'f1': float(f[present].mean()),
                         'confusionMatrix': confusion_matrix(actual['object'], predicted['object'], labels=list(range(len(p)))).tolist(),
                         'perClass': {name: {'precision': float(p[i]), 'recall': float(r[i]), 'f1': float(f[i]), 'samples': int(n[i])}
                                      for i, name in enumerate(LABELS['object'])}}
    for head in ('colour', 'shape', 'element'):
        rows = {}
        for i, label in enumerate(LABELS[head]):
            pairs = [(a[i], b[i]) for a, b, mask in zip(actual[head], predicted[head], known[head]) if mask[i]]
            if not pairs:
                rows[label] = {'samples': 0, 'precision': None, 'recall': None, 'f1': None}
                continue
            truth, pred = zip(*pairs)
            precision, recall, f1, _ = precision_recall_fscore_support(truth, pred, average='binary', zero_division=0)
            rows[label] = {'samples': len(pairs), 'positiveSamples': int(sum(truth)), 'precision': float(precision),
                            'recall': float(recall), 'f1': float(f1)}
        evaluated = [v for v in rows.values() if v.get('positiveSamples', 0)]
        metrics[head] = {'perAttribute': rows, **{key: float(np.mean([r[key] for r in evaluated])) if evaluated else None
                                                for key in ('precision', 'recall', 'f1')}}
    # Validation scores support threshold sweeps; test scores are never used for tuning.
    return metrics, {'actual': actual, 'probabilities': scores, 'known': known}


def train(args):
    if not args.acknowledge_source_permission:
        raise ValueError('Review source/image permissions before training')
    if not 1 <= args.epochs <= 1000 or not 1 <= args.batch_size <= 256:
        raise ValueError('Invalid epochs or batch size')
    output = candidate_directory(args.output)
    splits = load_manifest(args.manifest)
    if any(not rows for rows in splits.values()):
        raise ValueError('Real item-disjoint train, validation and test images are required')
    report = coverage(splits)
    if not report['supportedTypes']:
        raise ValueError('At least one representative object type needs all three splits')
    random.seed(args.seed)
    np.random.seed(args.seed)
    torch.manual_seed(args.seed)
    torch.backends.cudnn.deterministic = True
    torch.backends.cudnn.benchmark = False
    device = torch.device('cuda' if torch.cuda.is_available() else 'cpu')
    backbone = initialization_model(args.allow_download)
    model = AttributeCNN(LABELS, backbone).to(device)
    for parameter in model.features.parameters():
        parameter.requires_grad = args.fine_tune
    loaders = {s: DataLoader(AttributeImages(rows), batch_size=args.batch_size, shuffle=s == 'train') for s, rows in splits.items()}
    optimizer = torch.optim.AdamW((p for p in model.parameters() if p.requires_grad), lr=args.learning_rate)
    history, best, best_loss = [], None, float('inf')
    for epoch in range(args.epochs):
        model.train()
        if not args.fine_tune:
            model.features.eval()
        total, correct, count = 0., 0, 0
        for images, targets, masks in loaders['train']:
            images = images.to(device)
            targets = {h: v.to(device) for h, v in targets.items()}
            masks = {h: v.to(device) for h, v in masks.items()}
            optimizer.zero_grad()
            predictions = model(images)
            loss = masked_loss(predictions, targets, masks)
            if not torch.isfinite(loss):
                raise ValueError('Non-finite training loss; candidate not exported')
            loss.backward()
            optimizer.step()
            total += float(loss.detach()) * len(images)
            correct += int((predictions['object'].argmax(1) == targets['object']).sum())
            count += len(images)
        validation, _ = evaluate(model, loaders['validation'], device)
        row = {'epoch': epoch + 1, 'trainLoss': total / count, 'trainAccuracy': correct / count,
               'validationLoss': validation['loss'], 'validationAccuracy': validation['accuracy']}
        print(json.dumps(row), flush=True)
        history.append(row)
        if validation['loss'] < best_loss:
            best_loss, best = validation['loss'], copy.deepcopy(model.state_dict())
    model.load_state_dict(best)
    evaluation, test_predictions = evaluate(model, loaders['test'], device)
    validation, validation_predictions = evaluate(model, loaders['validation'], device)
    # Final support requires the source object/attribute to occur in training AND evaluation.
    output.mkdir(parents=True)
    model = model.cpu().eval()
    torch.save(model.state_dict(), output / 'weights.pt')
    weight_hash = hashlib.sha256((output / 'weights.pt').read_bytes()).hexdigest()
    fingerprint = hashlib.sha256(args.manifest.read_bytes() + ''.join(r['sha256'] for s in splits.values() for r in s).encode()).hexdigest()
    metadata = {'contract': CONTRACT, 'architecture': 'efficientnet_b0', 'preprocessing': PREPROCESSING,
                'version': f'attribute-cnn-{weight_hash[:12]}', 'labelVersion': LABEL_VERSION,
                'labels': LABELS, 'supportedTypes': report['supportedTypes'], 'supportedAttributes': report['supportedAttributes'],
                'weightsSha256': weight_hash,
                'evaluation': {'status': 'evaluated', 'scope': 'public_and_local' if report['localIndependentTestItems'] else 'public_only', **evaluation},
                'datasetFingerprint': fingerprint, 'seed': args.seed, 'threshold': .70,
                'trainingItemIds': sorted({r['item_id'] for r in splits['train']}),
                'trainingImageHashes': sorted({r['sha256'] for r in splits['train']}),
                'initialization': 'imagenet_transfer', 'fineTunedBackbone': args.fine_tune}
    (output / 'metadata.json').write_text(json.dumps(metadata, indent=2), encoding='utf-8')
    for filename, value in [('coverage', report), ('history', history), ('validation', validation),
                            ('validation-predictions', validation_predictions), ('test-predictions', test_predictions)]:
        (output / f'{filename}.json').write_text(json.dumps(value, indent=2), encoding='utf-8')
    # Tensor-only traced artifact for other runtimes; Grad-CAM uses the validated state dictionary.
    torch.jit.trace(model, torch.zeros(1, 3, 224, 224), strict=False).save(str(output / 'model.ts'))
    print(f'Candidate exported to {output}; deployed models unchanged.', flush=True)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--manifest', type=Path, required=True)
    p.add_argument('--output', type=Path, required=True)
    p.add_argument('--epochs', type=int, default=15)
    p.add_argument('--batch-size', type=int, default=16)
    p.add_argument('--learning-rate', type=float, default=.001)
    p.add_argument('--seed', type=int, default=42)
    p.add_argument('--fine-tune', action='store_true')
    p.add_argument('--allow-download', action='store_true')
    p.add_argument('--acknowledge-source-permission', action='store_true')
    train(p.parse_args())


if __name__ == '__main__':
    main()
