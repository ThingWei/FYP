"""Build a portable, CPU-sized object-only manifest from an existing review pack.

No downloads, training, inferred permissions or inferred attribute labels.
Pending manifests are deliberately rejected by the existing training loader.
"""
import argparse
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import shutil

import cv2
import numpy as np

from .item_attribute_data import LABELS


def signature(path):
    raw = path.read_bytes()
    image = cv2.imdecode(np.frombuffer(raw, np.uint8), cv2.IMREAD_COLOR)
    if image is None:
        raise ValueError(f'Unreadable source image: {path.name}')
    small = cv2.resize(cv2.cvtColor(image, cv2.COLOR_BGR2GRAY), (9, 8))
    return {'sha256': hashlib.sha256(raw).hexdigest(),
            'decoded': hashlib.sha256(image.tobytes()).hexdigest(),
            'dhash': (small[:, 1:] > small[:, :-1]).tobytes().hex(),
            'width': image.shape[1], 'height': image.shape[0]}


def build(review, output, *, max_per_type=300, seed=42, source_review=None):
    review, output = Path(review).resolve(), Path(output).resolve()
    if output.exists():
        raise ValueError('Choose a new output directory; existing datasets are never overwritten')
    if not 1 <= max_per_type <= 100000:
        raise ValueError('max_per_type must be between 1 and 100000')
    candidates = [json.loads(line) for line in (review / 'review-before-training.jsonl').read_text(encoding='utf-8').splitlines() if line.strip()]
    if not candidates:
        raise ValueError('Review pack contains no proposed examples')
    root = review.parent
    paths = sorted({Path(row['source_image']).resolve() for row in candidates})
    if any(not p.is_relative_to(root) for p in paths):
        raise ValueError('Use the project-local review pack; source images must stay inside its dataset')
    if any(output.is_relative_to(p.parent) for p in paths):
        raise ValueError('Output must not be written into a source image directory')
    for row in candidates:
        if row['suggested_object'] not in LABELS['object']:
            raise ValueError('Unsupported proposed object type')
    template = {'reviewer': '', 'reviewed_at': '', 'object_labels_reviewed': False,
                'grouping_reviewed': False, 'excluded_types': [], 'excluded_instances': [],
                'sources': {name: {
                    'permission_reviewed': False, 'attribution_reviewed': False,
                    'license': '', 'notes': '', 'source_url': next(r['source_url'] for r in candidates if r['source'] == name)}
                    for name in sorted({r['source'] for r in candidates})}}
    approvals = json.loads(Path(source_review).read_text(encoding='utf-8')) if source_review else template
    excluded_types = approvals.get('excluded_types', [])
    if not isinstance(excluded_types, list) or any(kind not in LABELS['object'] for kind in excluded_types):
        raise ValueError('Review exclusions must name existing object types')
    instance_exclusions = approvals.get('excluded_instances', [])
    if not isinstance(instance_exclusions, list) or any(
            not isinstance(entry, dict) or not entry.get('source_image_sha256')
            or entry.get('object') not in LABELS['object'] or not entry.get('reason')
            for entry in instance_exclusions):
        raise ValueError('Instance exclusions need an image hash, object type and review reason')
    print(f'Checking {len(paths)} source images with the training loader hash rules', flush=True)
    with ThreadPoolExecutor(max_workers=4) as pool:
        info = dict(zip(paths, pool.map(signature, paths)))
    for row in candidates:
        path = Path(row['source_image']).resolve()
        if info[path]['sha256'] != row['source_image_sha256']:
            raise ValueError('A source image changed after its audit; audit it again')

    parents = list(range(len(candidates)))

    def find(index):
        while parents[index] != index:
            parents[index] = parents[parents[index]]
            index = parents[index]
        return index

    linked = {}
    instances = defaultdict(list)
    for i, row in enumerate(candidates):
        image = info[Path(row['source_image']).resolve()]
        # Preserve all earlier review links, then additionally match exactly
        # the OpenCV hash implementation enforced by load_manifest.
        for key in (('review_group', row['candidate_group_id']),
                    ('decoded', image['decoded']), ('dhash', image['dhash'])):
            if key in linked:
                parents[find(i)] = find(linked[key])
            else:
                linked[key] = i
        box = row.get('box') or [0., 0., 1., 1.]
        if (len(box) != 4 or not all(isinstance(v, (int, float)) and 0 <= v <= 1 for v in box)
                or box[0] >= box[2] or box[1] >= box[3]):
            raise ValueError('Invalid proposed crop; correct the source audit first')
        key = (image['decoded'], tuple(round(v, 8) for v in box))
        instances[key].append(i)

    members = defaultdict(set)
    for i, row in enumerate(candidates):
        members[find(i)].add(row['candidate_group_id'])
    group_names = {key: hashlib.sha256('\n'.join(sorted(values)).encode()).hexdigest()
                   for key, values in members.items()}
    proposed = defaultdict(list)
    excluded = Counter()
    for key, indices in instances.items():
        if len({candidates[i]['suggested_object'] for i in indices}) != 1:
            excluded['same_crop_conflicting_object_labels'] += len(indices)
            continue
        # Do not add duplicate source copies as extra independent examples.
        index = min(indices, key=lambda i: candidates[i]['source_image'])
        row = candidates[index]
        image = info[Path(row['source_image']).resolve()]
        box = row.get('box') or [0., 0., 1., 1.]
        if row['suggested_object'] in excluded_types:
            excluded['type_withheld_after_visual_review'] += len(indices)
            continue
        if any(entry['source_image_sha256'] == image['sha256'] and entry['object'] == row['suggested_object']
               and (entry.get('box') is None or entry['box'] == row.get('box')) for entry in instance_exclusions):
            excluded['instance_withheld_after_visual_review'] += len(indices)
            continue
        if min((box[2] - box[0]) * image['width'], (box[3] - box[1]) * image['height']) < 32:
            excluded['crop_shorter_than_32_pixels'] += len(indices)
            continue
        excluded['duplicate_instance_copies'] += len(indices) - 1
        group = group_names[find(index)]
        rank = hashlib.sha256(f'{seed}:{group}:{key}'.encode()).hexdigest()
        proposed[row['suggested_object']].append((rank, group, row, indices))

    reviewer_present = bool(str(approvals.get('reviewer', '')).strip() and str(approvals.get('reviewed_at', '')).strip())
    output.mkdir(parents=True)
    (output / 'images').mkdir()
    manifest, counters, copied = [], defaultdict(Counter), set()
    for kind, examples in sorted(proposed.items()):
        selected = sorted(examples)[:max_per_type]
        excluded['cpu_subset_cap'] += len(examples) - len(selected)
        for _, group, row, indices in selected:
            source = Path(row['source_image']).resolve()
            image = info[source]
            bucket = int(hashlib.sha256(f'{seed}:split:{group}'.encode()).hexdigest()[:8], 16) % 100
            split = 'train' if bucket < 70 else 'validation' if bucket < 85 else 'test'
            relative = Path('images') / (image['sha256'] + source.suffix.lower())
            destination = output / relative
            if relative not in copied:
                shutil.copyfile(source, destination)
                if hashlib.sha256(destination.read_bytes()).hexdigest() != image['sha256']:
                    raise ValueError('Training image copy verification failed')
                copied.add(relative)
            # Each contributing source needs explicit permission/attribution
            # review; selecting a more convenient duplicate cannot bypass it.
            provenance = [candidates[i] for i in indices]
            decisions = [approvals.get('sources', {}).get(r['source'], {}) for r in provenance]
            permission = reviewer_present and all(d.get('permission_reviewed') is True and str(d.get('license', '')).strip() for d in decisions)
            attribution = reviewer_present and all(d.get('attribution_reviewed') is True for d in decisions)
            labels = reviewer_present and approvals.get('object_labels_reviewed') is True
            grouping = reviewer_present and approvals.get('grouping_reviewed') is True
            approved = bool(permission and attribution and labels and grouping)
            primary = approvals.get('sources', {}).get(row['source'], {})
            manifest.append({
                'path': relative.as_posix(), 'item_id': f'public-source-group-{group}',
                'split': split, 'source': row['source'], 'source_url': row['source_url'],
                'license': primary.get('license') or 'REVIEW_SOURCE_TERMS',
                'license_reviewed': bool(permission), 'attribution_reviewed': bool(attribution),
                'labels_reviewed': bool(labels), 'grouping_reviewed': bool(grouping),
                'review_status': 'approved' if approved else 'pending_review',
                'review_scope': approvals.get('review_scope', 'not_recorded'),
                'evaluation_scope': 'public_dataset_diagnostic_only',
                'object': kind, 'box': row.get('box'), 'colour': {}, 'shape': {}, 'element': {},
                'group_basis': 'conservative_public_source_group_not_proven_physical_item_id',
                'source_records': [{'source': r['source'], 'source_url': r['source_url'],
                                    'source_image_id': r['source_image_id'], 'source_class': r['source_class'],
                                    'publisher_split': r.get('source_split')} for r in provenance],
            })
            counters[kind][split] += 1
    if not manifest:
        raise ValueError('No eligible object examples remain after preparation')
    ready = all(r['review_status'] == 'approved' for r in manifest)
    report = {
        'trainingReady': ready,
        'rows': len(manifest), 'imageFiles': len(copied), 'seed': seed, 'maxPerType': max_per_type,
        'splitPolicy': 'source-group 70/15/15; publisher splits discarded; physical-item independence unverified',
        'heads': {'object': 'source_labels_accepted_for_public_experiment' if ready else 'proposed_labels_pending_review',
                  'colour': 'masked', 'shape': 'masked', 'element': 'masked'},
        'perType': {k: {s: counts[s] for s in ('train', 'validation', 'test')} for k, counts in counters.items()},
        'excluded': dict(excluded), 'evaluationScope': 'public_dataset_diagnostic_only',
        'reviewScope': approvals.get('review_scope', 'not_recorded'),
        'physicalItemIndependenceVerified': False,
        'allImagesIndividuallyReviewed': False,
        'withheldTypes': excluded_types,
        'reviewRequired': None if ready else 'Review source permissions/attribution, object labels and related-image grouping. Do not simply toggle flags.',
    }
    (output / 'manifest.jsonl').write_text(''.join(json.dumps(row) + '\n' for row in manifest), encoding='utf-8')
    (output / 'preparation.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    (output / 'source-review-template.json').write_text(json.dumps(template, indent=2), encoding='utf-8')
    if source_review:
        shutil.copyfile(source_review, output / 'source-review.json')
        attribution = Path(source_review).parent / 'ATTRIBUTION.md'
        if attribution.is_file():
            shutil.copyfile(attribution, output / 'ATTRIBUTION.md')
    readiness = (
        '**Ready for the recorded public-dataset item-type experiment.** '
        'Source permission is based on the recorded caller acknowledgement; technical review covers '
        'mapping checks, automated integrity/group checks and a visual sample. '
        'Not every image has been manually reviewed. Dataset noise may remain. '
        if ready else
        '**Training is blocked until the documented source, attribution, label and grouping reviews are complete.** '
        'The template records those decisions; it does not grant permission. '
        'After actual review, supply the completed source-review JSON to a new preparation run; never edit the manifest flags in bulk. '
    )
    (output / 'README.md').write_text(
        '# CPU item-type dataset\n\n'
        'The photos and manifest are already prepared. You do not need to write JSONL manually.\n\n'
        + readiness + '\n\n'
        'This first experiment trains item type only. Colour/shape/component annotations stay masked. '
        'Seed 42 source groups replace the supplied publisher splits. These groups are conservative review hints, '
        'not proven physical-item identities. Public-data evaluation remains diagnostic. '
        'See preparation.json for small cohorts and classes without examples in every split.\n', encoding='utf-8')
    return report


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--review', type=Path, required=True)
    p.add_argument('--output', type=Path, required=True)
    p.add_argument('--max-per-type', type=int, default=300)
    p.add_argument('--seed', type=int, default=42)
    p.add_argument('--source-review', type=Path)
    args = p.parse_args()
    report = build(args.review, args.output, max_per_type=args.max_per_type, seed=args.seed, source_review=args.source_review)
    print(json.dumps(report, indent=2), flush=True)


if __name__ == '__main__':
    main()
