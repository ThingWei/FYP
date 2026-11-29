"""Train a real multi-head CNN; candidate export never overwrites deployed models."""
import argparse
import copy
import hashlib
import json
import random
import shutil
import time
from pathlib import Path

import cv2
import numpy as np
import torch
from torch.utils.data import Dataset, DataLoader
from sklearn.metrics import accuracy_score, confusion_matrix, precision_recall_fscore_support

from .item_attribute_data import LABELS, LABEL_VERSION, load_manifest, coverage, evaluation_context
from .train_image_risk import initialization_model, candidate_directory
from ..services.item_attribute_model import AttributeCNN, CONTRACT, PREPROCESSING, masked_loss
from ..services.item_attributes import prepare_crop, tensor_from_crop, load_bundle
from .item_characteristic_policy import (attribute_eligibility, frozen_object_fingerprint,
                                         initialization_lineage, reviewed_test_gate)


def training_device(requested='auto', cpu_threads=4):
    """Bound CPU thread contention in this training process only."""
    if requested not in ('auto', 'cpu', 'cuda') or not 1 <= cpu_threads <= 64:
        raise ValueError('Choose auto/cpu/cuda and 1-64 CPU threads')
    if requested == 'cuda' and not torch.cuda.is_available():
        raise ValueError('CUDA is unavailable; use --device cpu')
    device = torch.device('cuda' if requested == 'auto' and torch.cuda.is_available()
                          else 'cpu' if requested == 'auto' else requested)
    if device.type == 'cpu':
        torch.set_num_threads(cpu_threads)
    # GrabCut and PyTorch otherwise both create large thread pools on Windows.
    # This does not skip or change the shared foreground/crop algorithm.
    cv2.setNumThreads(1)
    return device


def progress(phase, batch, batches, count, samples, started, *, loss=None):
    elapsed = max(0., time.monotonic() - started)
    remaining = elapsed * (samples - count) / count if count else None
    timing = f'{elapsed:.0f}s elapsed'
    if remaining is not None:
        timing += f', about {remaining:.0f}s remaining in this phase'
    value = f'{phase}: batch {batch}/{batches}, {count}/{samples} photos - {timing}'
    if loss is not None:
        value += f', loss {loss:.4f}'
    print(value, flush=True)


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


class FrozenAttributeFeatures(Dataset):
    def __init__(self, features, targets, masks):
        self.features, self.targets, self.masks = features, targets, masks

    def __len__(self):
        return len(self.features)

    def __getitem__(self, index):
        return self.features[index], {h: v[index] for h, v in self.targets.items()}, {h: v[index] for h, v in self.masks.items()}


def frozen_feature_loader(model, loader, device, *, phase, log_every=10):
    """Cache deterministic frozen features separately per cohort, never predictions."""
    ordered = DataLoader(loader.dataset, batch_size=loader.batch_size)
    features, targets, masks = [], {h: [] for h in LABELS}, {h: [] for h in LABELS}
    model.eval()
    count = 0
    started = last_log = time.monotonic()
    print(f'Preparing frozen features - {phase}: {len(ordered.dataset)} photos (one pass)...', flush=True)
    with torch.no_grad():
        for batch, (images, actual, known) in enumerate(ordered, 1):
            pooled = model.pool(model.features(images.to(device))).flatten(1)
            if not torch.isfinite(pooled).all():
                raise ValueError('Non-finite frozen features; candidate not exported')
            features.append(pooled.detach().cpu().clone())
            for head in LABELS:
                targets[head].append(actual[head].clone())
                masks[head].append(known[head].clone())
            count += len(images)
            now = time.monotonic()
            if batch == 1 or batch % log_every == 0 or batch == len(ordered) or now - last_log >= 10:
                progress(f'Frozen features - {phase}', batch, len(ordered), count, len(ordered.dataset), started)
                last_log = now
    data = FrozenAttributeFeatures(torch.cat(features), {h: torch.cat(v) for h, v in targets.items()},
                                   {h: torch.cat(v) for h, v in masks.items()})
    return DataLoader(data, batch_size=loader.batch_size, shuffle=phase == 'train')


def forward_outputs(model, inputs, cached_features=False):
    return {name: head(inputs) for name, head in model.heads.items()} if cached_features else model(inputs)


def evaluate(model, loader, device, threshold=.70, *, phase=None, log_every=10, cached_features=False):
    model.eval()
    actual, predicted, scores, known = ({h: [] for h in LABELS} for _ in range(4))
    loss_sum, correct, count = 0., 0, 0
    started = last_log = time.monotonic()
    if phase:
        print(f'{phase}: starting {len(loader.dataset)} photos...', flush=True)
    with torch.inference_mode():
        for batch, (images, targets, masks) in enumerate(loader, 1):
            images = images.to(device)
            targets = {h: v.to(device) for h, v in targets.items()}
            masks = {h: v.to(device) for h, v in masks.items()}
            outputs = forward_outputs(model, images, cached_features)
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
            now = time.monotonic()
            if phase and (batch == 1 or batch % log_every == 0 or batch == len(loader) or now - last_log >= 10):
                progress(phase, batch, len(loader), count, len(loader.dataset), started, loss=loss_sum / count)
                last_log = now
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
            rows[label] = {'samples': len(pairs), 'positiveSamples': int(sum(truth)),
                            'negativeSamples': len(pairs) - int(sum(truth)),
                            'confusionMatrix': confusion_matrix(truth, pred, labels=[0, 1]).tolist(), 'precision': float(precision),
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
    cached = getattr(args, 'cache_frozen_features', False)
    freeze_object = getattr(args, 'freeze_object_head', False)
    if freeze_object and (args.fine_tune or not getattr(args, 'initialize_from', None)):
        raise ValueError('Frozen item-type training requires --initialize-from and a frozen backbone')
    if cached and args.fine_tune:
        raise ValueError('Frozen-feature caching cannot be used while fine-tuning the backbone')
    log_every = getattr(args, 'log_every', 10)
    if not 1 <= log_every <= 100000:
        raise ValueError('log_every must be between 1 and 100000')
    device = training_device(getattr(args, 'device', 'auto'), getattr(args, 'cpu_threads', 4))
    print(f'Starting item CNN training on {device}. Epochs: {args.epochs}; batch size: {args.batch_size}.', flush=True)
    if device.type == 'cpu':
        print(f'CPU threads: {torch.get_num_threads()}; image-processing threads: {cv2.getNumThreads()}.', flush=True)
    output = candidate_directory(args.output)
    reviewed_test_gate(args.manifest)
    print('Checking manifest, review decisions, image hashes and split separation...', flush=True)
    splits = load_manifest(args.manifest)
    if any(not rows for rows in splits.values()):
        raise ValueError('Real item-disjoint train, validation and test images are required')
    report = coverage(splits)
    if not report['supportedTypes']:
        raise ValueError('At least one representative object type needs all three splits')
    print('Dataset ready: ' + ', '.join(f'{name}={len(rows)}' for name, rows in splits.items()), flush=True)
    random.seed(args.seed)
    np.random.seed(args.seed)
    torch.manual_seed(args.seed)
    torch.backends.cudnn.deterministic = True
    torch.backends.cudnn.benchmark = False
    initialize_from = getattr(args, 'initialize_from', None)
    initialization_record = None
    previous_metadata, chain = {}, []
    if initialize_from:
        directory = Path(initialize_from).resolve()
        print('Loading evaluated candidate initialization...', flush=True)
        previous, previous_metadata = load_bundle(directory, (directory / 'metadata.json').stat().st_mtime_ns)
        if previous_metadata['labels'] != LABELS:
            raise ValueError('Initialization candidate label order does not match the current heads')
        if not previous_metadata.get('trainingItemIds') or not previous_metadata.get('trainingImageHashes'):
            raise ValueError('Initialization candidate needs a training manifest for overlap checks')
        previous_items = set(previous_metadata['trainingItemIds'])
        previous_hashes = set(previous_metadata['trainingImageHashes'])
        if any(r['item_id'] in previous_items or r['sha256'] in previous_hashes
               for phase in ('validation', 'test') for r in splits[phase]):
            raise ValueError('Initialization training data overlaps current validation/test')
        model = copy.deepcopy(previous).to(device)
        if freeze_object:
            chain = initialization_lineage(previous_metadata)
        initialization_record = {'version': previous_metadata['version'], 'weightsSha256': previous_metadata['weightsSha256']}
    else:
        print('Loading EfficientNet initialization (local cache unless download explicitly allowed)...', flush=True)
        backbone = initialization_model(args.allow_download)
        model = AttributeCNN(LABELS, backbone).to(device)
    for parameter in model.features.parameters():
        parameter.requires_grad = args.fine_tune
    if freeze_object:
        for parameter in model.heads['object'].parameters():
            parameter.requires_grad = False
    frozen_before = frozen_object_fingerprint(model) if freeze_object else None
    loaders = {s: DataLoader(AttributeImages(rows), batch_size=args.batch_size, shuffle=s == 'train') for s, rows in splits.items()}
    image_loaders = loaders.copy()
    if cached:
        for phase in ('train', 'validation'):
            loaders[phase] = frozen_feature_loader(model, image_loaders[phase], device, phase=phase, log_every=log_every)
    optimizer = torch.optim.AdamW((p for p in model.parameters() if p.requires_grad), lr=args.learning_rate)
    history, best, best_loss = [], None, float('inf')
    for epoch in range(args.epochs):
        model.train()
        if not args.fine_tune:
            model.features.eval()
        total, correct, count = 0., 0, 0
        phase = f'Epoch {epoch + 1}/{args.epochs} - training'
        print(f'{phase}: starting. Preparing the first photo batch may take a moment...', flush=True)
        started = last_log = time.monotonic()
        for batch, (images, targets, masks) in enumerate(loaders['train'], 1):
            images = images.to(device)
            targets = {h: v.to(device) for h, v in targets.items()}
            masks = {h: v.to(device) for h, v in masks.items()}
            optimizer.zero_grad()
            predictions = forward_outputs(model, images, cached)
            loss = masked_loss(predictions, targets, masks)
            if not torch.isfinite(loss):
                raise ValueError('Non-finite training loss; candidate not exported')
            loss.backward()
            optimizer.step()
            total += float(loss.detach()) * len(images)
            correct += int((predictions['object'].argmax(1) == targets['object']).sum())
            count += len(images)
            now = time.monotonic()
            if batch == 1 or batch % log_every == 0 or batch == len(loaders['train']) or now - last_log >= 10:
                progress(phase, batch, len(loaders['train']), count, len(loaders['train'].dataset), started, loss=total / count)
                last_log = now
        validation, _ = evaluate(model, loaders['validation'], device,
                                 phase=f'Epoch {epoch + 1}/{args.epochs} - validation', log_every=log_every, cached_features=cached)
        row = {'epoch': epoch + 1, 'trainLoss': total / count, 'trainAccuracy': correct / count,
               'validationLoss': validation['loss'], 'validationAccuracy': validation['accuracy']}
        print(json.dumps(row), flush=True)
        history.append(row)
        if validation['loss'] < best_loss:
            best_loss, best = validation['loss'], copy.deepcopy(model.state_dict())
    model.load_state_dict(best)
    if freeze_object and frozen_before != frozen_object_fingerprint(model):
        raise ValueError('Frozen encoder/item-type state changed; refusing candidate export')
    if cached:
        loaders['test'] = frozen_feature_loader(model, image_loaders['test'], device, phase='test', log_every=log_every)
    evaluation, test_predictions = evaluate(model, loaders['test'], device, phase='Final test evaluation', log_every=log_every, cached_features=cached)
    validation, validation_predictions = evaluate(model, loaders['validation'], device, phase='Final validation evaluation', log_every=log_every, cached_features=cached)
    eligibility = attribute_eligibility(splits, validation, evaluation) if freeze_object else None
    # Final support requires the source object/attribute to occur in training AND evaluation.
    print(f'Saving the new candidate to {output}...', flush=True)
    output.mkdir(parents=True)
    model = model.cpu().eval()
    torch.save(model.state_dict(), output / 'weights.pt')
    weight_hash = hashlib.sha256((output / 'weights.pt').read_bytes()).hexdigest()
    fingerprint = hashlib.sha256(args.manifest.read_bytes() + ''.join(r['sha256'] for s in splits.values() for r in s).encode()).hexdigest()
    metadata = {'contract': CONTRACT, 'architecture': 'efficientnet_b0', 'preprocessing': PREPROCESSING,
                'version': f'attribute-cnn-{weight_hash[:12]}', 'labelVersion': LABEL_VERSION,
                'labels': LABELS,
                'supportedTypes': previous_metadata['supportedTypes'] if freeze_object else report['supportedTypes'],
                'supportedAttributes': eligibility['eligible'] if eligibility else report['supportedAttributes'],
                'weightsSha256': weight_hash,
                'evaluation': {'status': 'evaluated', **evaluation_context(splits), **evaluation},
                'datasetFingerprint': fingerprint, 'seed': args.seed, 'threshold': .70,
                'trainingItemIds': sorted({r['item_id'] for r in splits['train']} | set(previous_metadata.get('trainingItemIds', []))),
                'trainingImageHashes': sorted({r['sha256'] for r in splits['train']} | set(previous_metadata.get('trainingImageHashes', []))),
                'initialization': 'candidate_transfer' if initialize_from else 'imagenet_transfer',
                'initializationCandidate': initialization_record, 'fineTunedBackbone': args.fine_tune,
                'cachedFrozenFeatures': cached}
    if freeze_object:
        metadata.update(frozenObjectHead=True, frozenObjectFingerprint=frozen_before,
                        initializationChain=chain,
                        objectSupportSource={'version': previous_metadata['version'], 'encoderAndObjectUnchanged': True,
                                             'evaluation': previous_metadata['evaluation']['object']})
    metadata['trainingConfiguration'] = {'epochs': args.epochs, 'batchSize': args.batch_size,
        'learningRate': args.learning_rate, 'seed': args.seed, 'device': str(device),
        'cpuThreads': torch.get_num_threads(), 'imageProcessingThreads': cv2.getNumThreads()}
    (output / 'metadata.json').write_text(json.dumps(metadata, indent=2), encoding='utf-8')
    shutil.copyfile(args.manifest, output / 'dataset-manifest.jsonl')
    for name in ('source-review.json', 'ATTRIBUTION.md', 'preparation.json', 'characteristics-review.json', 'agent-review.json', 'human-test-review.json'):
        source = args.manifest.parent / name
        if source.is_file():
            shutil.copyfile(source, output / name)
    for filename, value in [('coverage', report), ('history', history), ('validation', validation),
                            ('validation-predictions', validation_predictions), ('test-predictions', test_predictions)]:
        (output / f'{filename}.json').write_text(json.dumps(value, indent=2), encoding='utf-8')
    if eligibility:
        (output / 'deployment-review.json').write_text(json.dumps({**eligibility, 'automaticDeployment': False}, indent=2), encoding='utf-8')
    # Tensor-only traced artifact for other runtimes; Grad-CAM uses the validated state dictionary.
    print('Exporting the candidate model; keep this terminal open...', flush=True)
    torch.jit.trace(model, torch.zeros(1, 3, 224, 224), strict=False).save(str(output / 'model.ts'))
    print(f'Candidate exported to {output}; deployed models unchanged.', flush=True)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--manifest', type=Path, required=True)
    p.add_argument('--output', type=Path, required=True)
    p.add_argument('--epochs', type=int, default=8)
    p.add_argument('--batch-size', type=int, default=16)
    p.add_argument('--learning-rate', type=float, default=.001)
    p.add_argument('--seed', type=int, default=42)
    p.add_argument('--device', choices=('auto', 'cpu', 'cuda'), default='auto')
    p.add_argument('--cpu-threads', type=int, default=4)
    p.add_argument('--log-every', type=int, default=10, help='Log at least every N batches; also log first/last batches and after 10 seconds')
    p.add_argument('--fine-tune', action='store_true')
    p.add_argument('--initialize-from', type=Path, help='Validated candidate with identical head labels; never modified')
    p.add_argument('--cache-frozen-features', action='store_true', help='One deterministic image pass per cohort; train heads using cached features')
    p.add_argument('--freeze-object-head', action='store_true', help='Train appearance only; preserve encoder and original item-type predictions')
    p.add_argument('--allow-download', action='store_true')
    p.add_argument('--acknowledge-source-permission', action='store_true')
    try:
        train(p.parse_args())
    except KeyboardInterrupt:
        print('\nTraining interrupted. This run did not finish. Deployed models were not changed. '
              'If a partial candidate folder exists, use a fresh output name when restarting.', flush=True)
        raise SystemExit(130)


if __name__ == '__main__':
    main()
