"""Offline characteristic review; source hints never become accepted labels."""
import argparse
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import shutil

import cv2

from .item_attribute_data import LABELS, STATES, load_manifest, coverage
from .prepare_downloaded_item_manifest import signature
from ..services.item_attributes import prepare_crop
from ..services.item_attribute_model import PREPROCESSING

CONTRACT = 'renthub-characteristic-review-v2'
REVIEW_LABELS = {
    'colour': ['black', 'white', 'grey', 'red', 'green', 'blue', 'purple', 'pink'],
    'shape': ['rectangular', 'circular', 'elongated', 'irregular'],
    'element': ['screen', 'buttons', 'keyboard', 'touchpad', 'camera', 'sleeves', 'collar', 'earcups'],
}
DEFINITIONS = {
    'colour': 'Prominent item material or housing colours. Ignore people, background, digital screen content and minor logos. Leave ambiguous shades unknown.',
    'shape': 'Visible main-body outline. Multiple shapes may apply. Leave partial or fragmented contours unknown.',
    'element': 'Visible physical parts. Collar means a folded collar; keyboard means physical keys. Hidden parts are unknown, not absent.',
}


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def compact_hash(value):
    return sum(int(v > 0) << i for i, v in enumerate(bytes.fromhex(value)))


class NearHashes:
    """BK tree over the loader's 64-bit dHash; no extra dependency."""
    def __init__(self, values=()):
        self.root = None
        for value in values:
            self.add(value)

    def add(self, value):
        if self.root is None:
            self.root = (value, {})
            return
        node = self.root
        while True:
            distance = (node[0] ^ value).bit_count()
            if not distance:
                return
            if distance not in node[1]:
                node[1][distance] = (value, {})
                return
            node = node[1][distance]

    def contains(self, value, radius=4):
        pending = [self.root] if self.root else []
        while pending:
            item, children = pending.pop()
            distance = (item ^ value).bit_count()
            if distance <= radius:
                return True
            pending.extend(node for edge, node in children.items() if distance - radius <= edge <= distance + radius)
        return False


def approved_sources(path):
    review = json.loads(Path(path).read_text(encoding='utf-8'))
    if not review.get('reviewer') or not review.get('object_labels_reviewed') or not review.get('grouping_reviewed'):
        raise ValueError('Existing object/source/grouping review is required')
    for source in review['sources'].values():
        if source.get('permission_reviewed') is not True or source.get('attribution_reviewed') is not True or not source.get('license'):
            raise ValueError('Pending source permissions/attribution cannot be inferred')
    return review


def select_candidates(review_dir, past_manifests, sources, supported_types, targets, seed=42):
    review_dir = Path(review_dir).resolve()
    source_root = review_dir.parent
    raw = [json.loads(line) for line in (review_dir / 'review-before-training.jsonl').read_text().splitlines() if line]
    rows = [r for r in raw if r['suggested_object'] in supported_types]
    paths = sorted({Path(r['source_image']).resolve() for r in rows})
    if any(not p.is_relative_to(source_root) for p in paths):
        raise ValueError('Use existing project-local sources only')
    print(f'Checking {len(paths)} source images and source-group links...', flush=True)
    with ThreadPoolExecutor(max_workers=4) as pool:
        signatures = dict(zip(paths, pool.map(signature, paths)))
    parent = list(range(len(rows)))
    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i
    linked = {}
    for i, row in enumerate(rows):
        sig = signatures[Path(row['source_image']).resolve()]
        if sig['sha256'] != row['source_image_sha256']:
            raise ValueError('Source changed since audit; audit again before review')
        for key in (('group', row['candidate_group_id']), ('image', sig['decoded']), ('dhash', sig['dhash'])):
            if key in linked:
                parent[find(i)] = find(linked[key])
            else:
                linked[key] = i
    members = defaultdict(set)
    for i, row in enumerate(rows):
        members[find(i)].add(row['candidate_group_id'])
    groups = {key: hashlib.sha256('\n'.join(sorted(names)).encode()).hexdigest() for key, names in members.items()}
    prior, previous_hashes = {}, []
    for manifest in past_manifests:
        manifest = Path(manifest)
        for line in manifest.read_text().splitlines():
            if not line:
                continue
            row = json.loads(line)
            sig = signature(manifest.parent / row['path'])
            prior.setdefault(sig['decoded'], set()).add(row['split'])
            previous_hashes.append(compact_hash(sig['dhash']))
    group_past = defaultdict(set)
    for i, row in enumerate(rows):
        sig = signatures[Path(row['source_image']).resolve()]
        group_past[groups[find(i)]].update(prior.get(sig['decoded'], set()))
    excluded = Counter()
    instances, group_hashes = {}, defaultdict(set)
    decisions = sources.get('excluded_instances', [])
    # Known bad images from the previous visual characteristic review.
    bad_images = {'b27d2e0e500c97b7ff1860e8fe90957a3991b322cba0df7e8db77d48c794f2fe',
                  'f6f253493fc5ca7fd0953d4faa7e0e3638a7dc6cdafcde35d2575461314f81ad'}
    for i, row in enumerate(rows):
        sig = signatures[Path(row['source_image']).resolve()]
        group = groups[find(i)]
        group_hashes[group].add(compact_hash(sig['dhash']))
        box = row.get('box') or [0, 0, 1, 1]
        if min((box[2] - box[0]) * sig['width'], (box[3] - box[1]) * sig['height']) < 32:
            excluded['small_crop'] += 1
            continue
        if sig['sha256'] in bad_images or any(e['source_image_sha256'] == sig['sha256'] and
                e['object'] == row['suggested_object'] and (e.get('box') is None or e['box'] == row.get('box')) for e in decisions):
            excluded['previous_visual_exclusion'] += 1
            continue
        key = (sig['decoded'], tuple(round(x, 8) for x in box))
        entry = {**row, 'group': group, 'sig': sig}
        if key in instances and instances[key]['suggested_object'] != row['suggested_object']:
            instances[key]['conflicting'] = True
        else:
            instances.setdefault(key, entry)
    pool = [r for r in instances.values() if not r.get('conflicting')]
    pool.sort(key=lambda r: hashlib.sha256(f"{seed}:{r['group']}:{r['source_image_sha256']}:{r.get('box')}".encode()).hexdigest())
    past_tree = NearHashes(previous_hashes)
    holdout_tree, chosen_groups, selected = NearHashes(), set(), []
    def take(split, amount, predicate, *, fresh):
        count = 0
        for row in pool:
            if count >= amount:
                break
            group = row['group']
            if group in chosen_groups or not predicate(row):
                continue
            if fresh and (group_past[group] or any(past_tree.contains(h) for h in group_hashes[group])):
                continue
            if any(holdout_tree.contains(h) for h in group_hashes[group]):
                continue
            if not fresh and group_past[group] & {'validation', 'test'}:
                continue
            selected.append({**row, 'split': split})
            chosen_groups.add(group)
            if fresh:
                for h in group_hashes[group]:
                    holdout_tree.add(h)
            count += 1
        return count
    for split in ('test', 'validation', 'train'):
        target = targets[split]
        fashion_quota = round(target * (2 / 3 if split == 'test' else .6))
        for colour in REVIEW_LABELS['colour']:
            take(split, fashion_quota // 8, lambda r, c=colour: r['source'] == 'kaggle_fashion' and c in r.get('colour', {}), fresh=split != 'train')
        device_types = ['headphones', 'laptop', 'smartphone', 'monitor'] if split != 'train' else ['headphones', 'keyboard', 'mouse', 'laptop', 'smartphone', 'monitor', 'sports_ball', 'formal_jacket', 'rainwear']
        remaining = target - sum(r['split'] == split for r in selected)
        for kind in device_types:
            take(split, remaining // len(device_types), lambda r, k=kind: r['suggested_object'] == k, fresh=split != 'train')
        remaining = target - sum(r['split'] == split for r in selected)
        take(split, remaining, lambda r: True, fresh=split != 'train')
    return selected, {'excluded': dict(excluded), 'sourceRows': len(rows), 'targets': targets,
        'counts': dict(Counter(r['split'] for r in selected)), 'nearDuplicateDistance': 4,
        'pastManifestSha256': {str(Path(p).name) + ':' + str(i): digest(p) for i, p in enumerate(past_manifests)},
        'freshEvaluationGroups': True, 'physicalItemIndependenceVerified': False}


def build_pack(review_dir, source_review, past_manifests, parent_model, output, targets=None, seed=42):
    output = Path(output).resolve()
    if output.exists():
        raise ValueError('Review pack already exists; choose a fresh directory')
    sources = approved_sources(source_review)
    metadata = json.loads((Path(parent_model) / 'metadata.json').read_text())
    if digest(Path(parent_model) / 'weights.pt') != metadata.get('weightsSha256'):
        raise ValueError('Parent model fingerprint mismatch')
    if metadata.get('initializationCandidate'):
        raise ValueError('Prepare from the base item-type model so lineage is complete')
    targets = targets or {'train': 1000, 'validation': 200, 'test': 120}
    selected, proof = select_candidates(review_dir, past_manifests, sources, metadata['supportedTypes'], targets, seed)
    output.mkdir(parents=True)
    cv2.setNumThreads(1)
    records = []
    for i, row in enumerate(selected):
        stage = 'human' if row['split'] == 'test' else 'agent'
        directory = output / stage
        (directory / 'images').mkdir(parents=True, exist_ok=True)
        rid = f"{row['split']}-{sum(r['split'] == row['split'] for r in records) + 1:04d}"
        source = Path(row['source_image'])
        relative = f'images/{rid}{source.suffix.lower()}'
        shutil.copyfile(source, directory / relative)
        if digest(directory / relative) != row['source_image_sha256']:
            raise ValueError('Copy checksum mismatch')
        image = cv2.imread(str(source))
        crop, foreground = prepare_crop(image, row.get('box'))
        crop_path = f'images/{rid}-crop.png'
        if not cv2.imwrite(str(directory / crop_path), crop):
            raise ValueError('Crop export failed')
        permission = sources['sources'][row['source']]
        records.append({'review_id': rid, 'stage': stage, 'path': relative, 'crop_path': crop_path,
            'source_file_sha256': row['source_image_sha256'], 'crop_sha256': hashlib.sha256(crop.tobytes()).hexdigest(),
            'foreground_established': foreground, 'box': row.get('box'), 'split': row['split'],
            'item_id': f"public-source-group-{row['group']}", 'object': row['suggested_object'],
            'source': row['source'], 'source_url': row['source_url'], 'license': permission['license'],
            'license_reviewed': True, 'source_image_id': row['source_image_id'],
            'source_class': row['source_class'], 'source_colour_hint': row.get('source_colour'),
            'source_publisher_split': row.get('source_split')})
        if i == 0 or (i + 1) % 100 == 0 or i + 1 == len(selected):
            print(f'Preparing actual review crops: {i + 1}/{len(selected)}', flush=True)
    pack = {'contract': CONTRACT, 'preprocessing': PREPROCESSING, 'seed': seed, 'definitions': DEFINITIONS,
            'labels': REVIEW_LABELS, 'object_types': metadata['supportedTypes'], 'selection': proof,
            'sourceReviewSha256': digest(source_review), 'parentModelVersion': metadata['version'],
            'parentWeightsSha256': metadata['weightsSha256'], 'records': records}
    pack['fingerprint'] = hashlib.sha256(json.dumps(pack, sort_keys=True).encode()).hexdigest()
    (output / 'pack.json').write_text(json.dumps(pack, indent=2), encoding='utf-8')
    shutil.copyfile(source_review, output / 'source-review.json')
    attribution = Path(source_review).parent / 'ATTRIBUTION.md'
    if attribution.is_file():
        shutil.copyfile(attribution, output / 'ATTRIBUTION.md')
    template = Path(__file__).with_name('characteristic_review.html').read_text(encoding='utf-8')
    for stage in ('agent', 'human'):
        (output / stage).mkdir(exist_ok=True)
        subset = []
        for record in records:
            if record['stage'] != stage:
                continue
            # Human review has no publisher/model label suggestions.
            keys = ('review_id', 'path', 'crop_path', 'source_file_sha256', 'crop_sha256', 'foreground_established')
            entry = {k: record[k] for k in keys}
            if stage == 'agent':
                entry['hints'] = {'object': record['object'], 'colour': record['source_colour_hint']}
            subset.append(entry)
        payload = {'contract': CONTRACT, 'fingerprint': pack['fingerprint'], 'stage': stage,
                   'labels': REVIEW_LABELS, 'object_types': metadata['supportedTypes'], 'definitions': DEFINITIONS, 'records': subset}
        html = template.replace('__REVIEW_DATA__', json.dumps(payload).replace('<', '\\u003c').replace('&', '\\u0026'))
        (output / stage / 'index.html').write_text(html, encoding='utf-8')
    (output / 'preparation.json').write_text(json.dumps({'contract': CONTRACT, 'status': 'awaiting_agent_and_human_review', **proof}, indent=2))
    print(json.dumps({'output': str(output), 'counts': proof['counts'], 'status': 'review_required'}), flush=True)
    return pack


def checked_review(pack, stage, path):
    review = json.loads(Path(path).read_text(encoding='utf-8-sig'))
    expected = {r['review_id']: r for r in pack['records'] if r['stage'] == stage}
    if (review.get('contract') != CONTRACT or review.get('fingerprint') != pack['fingerprint']
            or review.get('stage') != stage or not str(review.get('reviewer', '')).strip()):
        raise ValueError('Review belongs to another pack/stage or has no reviewer')
    decisions = review.get('records', [])
    if not isinstance(decisions, list) or len(decisions) != len(expected) or len({r.get('review_id') for r in decisions}) != len(expected):
        raise ValueError('Complete every review ID once, including explicit skips')
    result = {}
    for row in decisions:
        original = expected.get(row.get('review_id'))
        if not original or any(row.get(k) != original[k] for k in ('source_file_sha256', 'crop_sha256')):
            raise ValueError('Reviewed image/crop fingerprint mismatch')
        if row.get('decision') not in ('reviewed', 'skip'):
            raise ValueError('Unfinished review decisions cannot be imported')
        if row.get('decision') == 'reviewed':
            if row.get('object') not in pack['object_types']:
                raise ValueError('Choose a reviewed item type or skip')
            for head, labels in REVIEW_LABELS.items():
                states = row.get(head)
                if not isinstance(states, dict) or any(k not in labels or v not in STATES for k, v in states.items()):
                    raise ValueError('Explicit label states required; unselected details stay unknown')
            if not original['foreground_established'] and any(v in ('visible', 'absent') for v in row['colour'].values()):
                raise ValueError('Colour must remain unknown for a failed foreground estimate')
        result[row['review_id']] = row
    return result


def import_reviews(directory, agent_review, human_review, output):
    directory, output = Path(directory).resolve(), Path(output).resolve()
    if output.exists() or output.is_relative_to(directory) or directory.is_relative_to(output):
        raise ValueError('Use a new sibling output directory')
    pack = json.loads((directory / 'pack.json').read_text())
    fingerprint = pack.pop('fingerprint')
    if hashlib.sha256(json.dumps(pack, sort_keys=True).encode()).hexdigest() != fingerprint:
        raise ValueError('Review selection was changed')
    pack['fingerprint'] = fingerprint
    if digest(directory / 'source-review.json') != pack['sourceReviewSha256']:
        raise ValueError('Source permission review changed')
    sources = approved_sources(directory / 'source-review.json')
    decisions = {**checked_review(pack, 'agent', agent_review), **checked_review(pack, 'human', human_review)}
    rows, skipped = [], []
    for original in pack['records']:
        row = decisions[original['review_id']]
        source = directory / original['stage'] / original['path']
        saved_crop = cv2.imread(str(directory / original['stage'] / original['crop_path']))
        crop, foreground = prepare_crop(cv2.imread(str(source)), original.get('box'))
        if (digest(source) != original['source_file_sha256'] or saved_crop is None
                or hashlib.sha256(saved_crop.tobytes()).hexdigest() != original['crop_sha256']
                or hashlib.sha256(crop.tobytes()).hexdigest() != original['crop_sha256']
                or foreground != original['foreground_established']):
            raise ValueError('Reviewed original image or actual model crop changed')
        if row['decision'] == 'skip':
            skipped.append(original['review_id'])
            continue
        permission = sources['sources'][original['source']]
        relative = f"images/{original['review_id']}{source.suffix}"
        rows.append({'path': relative, 'item_id': original['item_id'], 'split': original['split'],
            'object': row['object'], 'box': original.get('box'), **{h: row[h] for h in REVIEW_LABELS},
            'source': original['source'], 'source_url': original['source_url'], 'license': permission['license'],
            'license_reviewed': True, 'attribution_reviewed': True, 'review_status': 'approved',
            'evaluation_scope': 'public_dataset_diagnostic_only',
            'group_basis': 'conservative_source_group_not_proven_physical_item',
            'characteristics_review': {'review_id': original['review_id'], 'reviewer': json.loads(Path(human_review if original['stage'] == 'human' else agent_review).read_text(encoding='utf-8-sig'))['reviewer'],
                'kind': 'human_held_out' if original['stage'] == 'human' else 'agent_visual_review', 'crop_sha256': original['crop_sha256'], 'notes': row.get('notes', '')},
            'source_records': [{k: original[k] for k in ('source', 'source_image_id', 'source_class', 'source_publisher_split')}]})
    if any(not any(r['split'] == s for r in rows) for s in ('train', 'validation', 'test')):
        raise ValueError('A reviewed nonempty cohort is required for every split')
    output.mkdir(parents=True)
    (output / 'images').mkdir()
    for row in rows:
        original = next(r for r in pack['records'] if r['review_id'] == row['characteristics_review']['review_id'])
        shutil.copyfile(directory / original['stage'] / original['path'], output / row['path'])
    manifest = output / 'manifest.jsonl'
    manifest.write_text(''.join(json.dumps(r) + '\n' for r in rows), encoding='utf-8')
    for source, name in ((agent_review, 'agent-review.json'), (human_review, 'human-test-review.json'),
                         (directory / 'source-review.json', 'source-review.json')):
        shutil.copyfile(source, output / name)
    if (directory / 'ATTRIBUTION.md').is_file():
        shutil.copyfile(directory / 'ATTRIBUTION.md', output / 'ATTRIBUTION.md')
    info = {'contract': CONTRACT, 'status': 'review_complete', 'packFingerprint': fingerprint,
            'manifestSha256': digest(manifest), 'humanTestReviewSha256': digest(human_review),
            'agentReviewSha256': digest(agent_review), 'skipped': skipped,
            'targets': pack['selection']['targets'], 'counts': dict(Counter(r['split'] for r in rows)),
            'coverage': coverage(load_manifest(manifest)), 'physicalItemIndependenceVerified': False}
    (output / 'preparation.json').write_text(json.dumps(info, indent=2), encoding='utf-8')
    return info


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest='command', required=True)
    build = sub.add_parser('prepare')
    build.add_argument('--review', type=Path, required=True)
    build.add_argument('--source-review', type=Path, required=True)
    build.add_argument('--past-manifest', type=Path, action='append', required=True)
    build.add_argument('--parent-model', type=Path, required=True)
    build.add_argument('--output', type=Path, required=True)
    merge = sub.add_parser('import')
    for option in ('pack', 'agent-review', 'human-review', 'output'):
        merge.add_argument('--' + option, type=Path, required=True)
    args = parser.parse_args()
    if args.command == 'prepare':
        build_pack(args.review, args.source_review, args.past_manifest, args.parent_model, args.output)
    else:
        cv2.setNumThreads(1)
        print(json.dumps(import_reviews(args.pack, args.agent_review, args.human_review, args.output), indent=2))


if __name__ == '__main__':
    main()
