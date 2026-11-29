"""Prepare a private, review-only attribute pack from existing public downloads.

Reads Kaggle electronics VOC XML, Roboflow COCO and Fashion Product Images
Small. Never downloads, edits source files, trains, assigns permissions or
promotes the publisher's splits to independent physical-item evaluation.
"""
import argparse
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
import json
import math
from pathlib import Path
import re
import unicodedata
import xml.etree.ElementTree as ET

from PIL import Image

from .item_attribute_data import LABELS, PRODUCT_TYPES

IMAGE_SUFFIXES = {'.jpg', '.jpeg', '.png', '.webp'}
ELECTRONICS = {
    'mouse': 'mouse', 'keyboard': 'keyboard', 'laptop': 'laptop',
    'monitor': 'monitor', 'smartphone': 'smartphone', 'mobile phone': 'smartphone',
    'headphone': 'headphones', 'headphones': 'headphones', 'earphone': 'headphones',
    'earphones': 'headphones', 'gamepad': 'controller', 'smartwatch': 'smartwatch',
}
# Conservative proposed translations, still requiring image/context review.
# Watches are not smartwatches; generic dresses/jackets do not establish formal/
# winter wear. Product sets and accessories do not become single garments.
FASHION = {name.casefold(): 'garment' for name in (
    'Tshirts', 'Shirts', 'Tops', 'Jeans', 'Shorts', 'Trousers', 'Track Pants',
    'Sweatshirts', 'Sweaters', 'Leggings', 'Tunics', 'Skirts', 'Capris',
    'Lounge Pants', 'Lounge Shorts', 'Jeggings', 'Lounge Tshirts',
)} | {'kurtas': 'kurta', 'sarees': 'sari', 'blazers': 'formal_jacket',
     'suits': 'suit', 'rain jacket': 'rainwear', 'rain trousers': 'rainwear',
     'basketballs': 'sports_ball', 'footballs': 'sports_ball'}
COLOURS = {name: name for name in LABELS['colour']}
# Preserve source text; only straightforward naming variants are proposed.
COLOURS.update({'gray': 'grey', 'navy blue': 'blue'})
SOURCE_URLS = {
    'kaggle_electronics': 'https://www.kaggle.com/datasets/dataclusterlabs/electronics-mouse-keyboard-image-dataset',
    'roboflow_electronics': 'https://universe.roboflow.com/project-nag8n/electronics-devices-dl7zs',
    'kaggle_fashion': 'https://www.kaggle.com/datasets/paramaggarwal/fashion-product-images-small',
}


def normal(value):
    return ' '.join(unicodedata.normalize('NFKC', str(value)).casefold().split())


def inside(root, relative):
    path = (root / relative).resolve()
    if not path.is_relative_to(root):
        raise ValueError('Source paths must stay inside their dataset')
    return path


def fingerprint(path):
    """Read an image completely; detect identical decoded copies as well as bytes."""
    raw = path.read_bytes()
    result = {'path': str(path), 'bytes': len(raw),
              'sha256': hashlib.sha256(raw).hexdigest()}
    try:
        with Image.open(path) as opened:
            image = opened.convert('RGB')
            result.update(width=image.width, height=image.height)
            result['decoded_sha256'] = hashlib.sha256(
                f'{image.width}:{image.height}:RGB:'.encode() + image.tobytes()).hexdigest()
            tiny = list(image.convert('L').resize((9, 8)).getdata())
            bits = [tiny[y * 9 + x + 1] > tiny[y * 9 + x] for y in range(8) for x in range(8)]
            result['dhash'] = f'{sum(int(bit) << i for i, bit in enumerate(bits)):016x}'
    except (OSError, ValueError, Image.DecompressionBombError) as error:
        result['error'] = type(error).__name__
    return result


def crop(box, width, height, *, xywh=False):
    if len(box) != 4 or not all(math.isfinite(float(v)) for v in box):
        raise ValueError('Invalid box')
    x1, y1, a, b = map(float, box)
    x2, y2 = (x1 + a, y1 + b) if xywh else (a, b)
    if not (0 <= x1 < x2 <= width and 0 <= y1 < y2 <= height):
        raise ValueError('Box outside image')
    return [x1 / width, y1 / height, x2 / width, y2 / height]


def candidate(source, path, source_class, source_id, *, split=None, box=None, colour=''):
    mapping = FASHION if source == 'kaggle_fashion' else ELECTRONICS
    kind = mapping.get(normal(source_class))
    if kind is None:
        return None
    mapped_colour = COLOURS.get(normal(colour)) if colour else None
    return {
        'source': source, 'source_url': SOURCE_URLS[source], 'source_image': str(path),
        'source_class': source_class, 'source_colour': colour or None,
        'source_image_id': source_id, 'source_split': split,
        'suggested_object': kind, 'box': box,
        # Dominant catalogue colour is a candidate positive, not exhaustive
        # photo annotation. Other colours remain unknown, never "absent".
        'colour': {mapped_colour: 'visible'} if mapped_colour else {},
        'shape': {}, 'element': {}, 'physical_item_id': None, 'split': 'UNASSIGNED',
        'license_reviewed': False, 'attribution_reviewed': False,
        'grouping_reviewed': False, 'labels_reviewed': False, 'review_status': 'needs_review',
    }


def audit(electronics, fashion, coco, *, workers=4):
    roots = {'kaggle_electronics': Path(electronics).resolve(),
             'kaggle_fashion': Path(fashion).resolve(),
             'roboflow_electronics': Path(coco).resolve()}
    if any(not root.is_dir() for root in roots.values()):
        raise ValueError('All three source folders must exist')
    if len(set(roots.values())) != 3:
        raise ValueError('Use three separate source folders')
    image_index, summaries, errors, rows, source_files = {}, {}, [], [], {}
    for name, root in roots.items():
        paths = sorted(inside(root, p.relative_to(root)) for p in root.rglob('*')
                       if p.is_file() and p.suffix.lower() in IMAGE_SUFFIXES)
        if not paths:
            raise ValueError(f'No images found in {name}')
        print(f'Inspecting {name}: {len(paths)} image files', flush=True)
        with ThreadPoolExecutor(max_workers=workers) as pool:
            info = list(pool.map(fingerprint, paths))
        image_index.update({r['path']: r | {'dataset': name} for r in info})
        summaries[name] = {'imageFiles': len(paths), 'bytes': sum(r['bytes'] for r in info),
                           'readableImages': sum('error' not in r for r in info),
                           'uniqueDecodedImages': len({r['decoded_sha256'] for r in info if 'error' not in r}),
                           'dimensions': dict(Counter(f"{r['width']}x{r['height']}" for r in info if 'error' not in r)),
                           'sourceClasses': Counter(), 'unmappedClasses': Counter()}
        errors.extend({'source': name, 'path': r['path'], 'reason': r['error']} for r in info if 'error' in r)

    def record_annotation(path):
        raw = path.read_bytes()
        source_files[str(path)] = hashlib.sha256(raw).hexdigest()
        return raw

    def add(source, image, label, source_id, split=None, box=None, colour=''):
        summary = summaries[source]
        summary['sourceClasses'][label] += 1
        row = candidate(source, image, label, source_id, split=split, box=box, colour=colour)
        if row is None:
            summary['unmappedClasses'][label] += 1
        else:
            rows.append(row)

    source = 'kaggle_electronics'
    root = roots[source]
    image_names = defaultdict(list)
    for path, image in image_index.items():
        if image['dataset'] == source:
            image_names[Path(path).name].append(Path(path))
    annotations = sorted(root.rglob('*.xml'))
    if not annotations:
        raise ValueError('Kaggle electronics VOC XML annotations were not found')
    for path in annotations:
        raw = record_annotation(path)
        if b'<!DOCTYPE' in raw.upper() or b'<!ENTITY' in raw.upper():
            errors.append({'path': str(path), 'reason': 'xml_declaration_not_allowed'})
            continue
        try:
            annotation = ET.fromstring(raw)
            matches = image_names[annotation.findtext('filename', '')]
            if len(matches) != 1:
                raise ValueError('missing_or_ambiguous_image')
            image = matches[0]
            info = image_index[str(image)]
            if 'error' in info:
                continue
            width, height = info['width'], info['height']
            if (float(annotation.findtext('size/width', '0')), float(annotation.findtext('size/height', '0'))) != (width, height):
                raise ValueError('annotation_image_size_mismatch')
            for item in annotation.findall('object'):
                box = crop([float(item.findtext(f'bndbox/{key}', 'nan'))
                            for key in ('xmin', 'ymin', 'xmax', 'ymax')], width, height)
                add(source, image, item.findtext('name', ''), image.name, box=box)
        except (ValueError, ET.ParseError, KeyError) as error:
            errors.append({'path': str(path), 'reason': str(error)})

    source = 'roboflow_electronics'
    root = roots[source]
    coco_files = sorted(root.glob('*/_annotations.coco.json'))
    if not coco_files:
        raise ValueError('Roboflow COCO annotations were not found')
    split_counts, declared_licences = {}, []
    for path in coco_files:
        data = json.loads(record_annotation(path))
        declared_licences.extend(data.get('licenses', []))
        categories = {v['id']: v['name'] for v in data['categories']}
        images = {v['id']: v for v in data['images']}
        if len(categories) != len(data['categories']) or len(images) != len(data['images']):
            raise ValueError('Duplicate COCO category/image IDs')
        source_split = {'valid': 'validation', 'val': 'validation'}.get(path.parent.name, path.parent.name)
        split_counts[source_split] = len(images)
        for item in data['annotations']:
            try:
                entry = images[item['image_id']]
                label = categories[item['category_id']]
                image = inside(root, path.parent.relative_to(root) / entry['file_name'])
                info = image_index.get(str(image))
                if not info or 'error' in info:
                    raise ValueError('missing_or_unreadable_image')
                width, height = info['width'], info['height']
                if (entry['width'], entry['height']) != (width, height):
                    raise ValueError('annotation_image_size_mismatch')
                box = crop(item['bbox'], width, height, xywh=True)
                # Different Roboflow exports of the same source filename are
                # linked conservatively; this is not a verified physical ID.
                source_id = re.split(r'\.rf\.', Path(entry['file_name']).name, maxsplit=1)[0]
                add(source, image, label, source_id, source_split, box)
            except (ValueError, KeyError, TypeError) as error:
                errors.append({'path': str(path), 'annotation': item.get('id'), 'reason': str(error)})
    summaries[source].update(sourceSplits=split_counts, publisherLicences=declared_licences)

    source = 'kaggle_fashion'
    root = roots[source]
    metadata = root / 'styles.csv'
    raw = record_annotation(metadata)
    # Record duplicate CSVs too, without importing the mirror as extra evidence.
    for other in root.rglob('styles.csv'):
        if other != metadata:
            record_annotation(other)
    by_id, malformed, missing_images, conflicting_images = {}, [], [], []
    image_options = defaultdict(list)
    for path, info in image_index.items():
        if info['dataset'] == source:
            image_options[Path(path).stem].append(Path(path))
    for line, entry in enumerate(csv.DictReader(raw.decode('utf-8-sig').splitlines()), 2):
        # The public CSV contains some unquoted commas. Do not silently shift
        # columns or infer repaired labels from a product's free-text title.
        if None in entry or any(v is None for v in entry.values()) or not entry.get('id', '').isdigit():
            malformed.append(line)
            continue
        source_id = entry['id']
        if source_id in by_id:
            malformed.append(line)
            continue
        by_id[source_id] = entry
        options = image_options[source_id]
        readable = [p for p in options if 'error' not in image_index[str(p)]]
        if not readable:
            missing_images.append(source_id)
            continue
        if len({image_index[str(p)]['decoded_sha256'] for p in readable}) > 1:
            conflicting_images.append(source_id)
            continue
        preferred = root / 'images' / f'{source_id}.jpg'
        image = preferred if preferred in readable else sorted(readable)[0]
        add(source, image, entry['articleType'], source_id, colour=entry['baseColour'])
    summaries[source].update(metadataRows=len(by_id), malformedCsvLines=malformed,
                             missingImageIds=missing_images, conflictingImageIds=conflicting_images,
                             sourceColours=dict(Counter(e['baseColour'] for e in by_id.values())))

    # Group every candidate by source identity, decoded copies and identical
    # perceptual signatures. Hash similarity is a review signal, not proof that
    # different photographs depict independent physical items.
    parents = list(range(len(rows)))

    def find(i):
        while parents[i] != i:
            parents[i] = parents[parents[i]]
            i = parents[i]
        return i

    lookup = {}
    for index, row in enumerate(rows):
        info = image_index[row['source_image']]
        for key in (('source', row['source'], row['source_image_id']),
                    ('decoded', info['decoded_sha256']), ('dhash', info['dhash'])):
            if key in lookup:
                parents[find(index)] = find(lookup[key])
            else:
                lookup[key] = index
        row['source_image_sha256'] = info['sha256']
        row['source_decoded_sha256'] = info['decoded_sha256']
        row['image_size'] = [info['width'], info['height']]

    groups = defaultdict(list)
    for i, row in enumerate(rows):
        groups[find(i)].append(row)
    cross_split, cross_source, conflicting = [], [], []
    for members in groups.values():
        group_key = hashlib.sha256('\n'.join(sorted({r['source_image'] for r in members})).encode()).hexdigest()[:20]
        for row in members:
            row['candidate_group_id'] = f'review-{group_key}'
        summary = {'group': f'review-{group_key}', 'images': len({r['source_image'] for r in members}),
                   'sourceSplits': sorted({r['source_split'] for r in members if r['source_split']}),
                   'sources': sorted({r['source'] for r in members}),
                   'types': sorted({r['suggested_object'] for r in members}),
                   'examples': sorted({r['source_image'] for r in members})[:4]}
        if len(summary['sourceSplits']) > 1:
            cross_split.append(summary)
        if len(summary['sources']) > 1:
            cross_source.append(summary)
        # Multiple legitimate objects can appear in a scene. This still needs
        # review and must not be resolved by arbitrarily selecting one label.
        if len(summary['types']) > 1:
            conflicting.append(summary)

    type_counts = Counter(r['suggested_object'] for r in rows)
    attribute_counts = Counter(label for row in rows for label in row['colour'])
    coverage = {category: {subcategory: {kind: type_counts[kind] for kind in types}
                          for subcategory, types in subcategories.items()}
                for category, subcategories in PRODUCT_TYPES.items()}
    unique_images = defaultdict(set)
    for row in rows:
        unique_images[row['source']].add(row['source_image'])
    for name, summary in summaries.items():
        source_rows = [r for r in rows if r['source'] == name]
        summary['candidateRows'] = len(source_rows)
        summary['candidateImages'] = len(unique_images[name])
        crop_sizes = [min((r['box'][2] - r['box'][0]) * r['image_size'][0],
                          (r['box'][3] - r['box'][1]) * r['image_size'][1])
                      if r['box'] else min(r['image_size']) for r in source_rows]
        summary['candidateCropsUnder32px'] = sum(size < 32 for size in crop_sizes)
        summary['candidateCropsUnder64px'] = sum(size < 64 for size in crop_sizes)
        summary['objectMappingProposals'] = dict(FASHION if name == 'kaggle_fashion' else ELECTRONICS)
    source_fingerprint = hashlib.sha256()
    for path, info in sorted(image_index.items()):
        source_fingerprint.update(f"{path}\0{info['sha256']}\n".encode())
    for path, sha in sorted(source_files.items()):
        source_fingerprint.update(f'{path}\0{sha}\n'.encode())
    report = {
        'purpose': 'public_downloads_attribute_review', 'trainingReady': False,
        'sourceFingerprint': source_fingerprint.hexdigest(), 'sources': summaries,
        'candidateRows': len(rows), 'candidateTypes': dict(sorted(type_counts.items())),
        'candidatePositiveColours': dict(sorted(attribute_counts.items())),
        'shapeAnnotations': 0, 'elementAnnotations': 0,
        'all22Subcategories': coverage, 'invalidAnnotationsAndImages': errors,
        'crossPublisherSplitReviewGroups': cross_split,
        'crossDatasetReviewGroups': cross_source, 'multiObjectOrConflictingGroups': conflicting,
        'physicalItemIndependenceVerified': False,
        'blockingReview': [
            'Review source permissions, image ownership/attribution and record the decision.',
            'Review proposed object and dominant-colour labels against the photographs.',
            'Resolve duplicate/related-image groups and assign physical-item-disjoint splits.',
            'Check small images and small crops; do not invent missing pixels or attributes.',
            'Collect independent rental-item photos for real-world evaluation.',
            'Shape and component heads have no labels; leave these heads unsupported.',
        ],
    }
    return report, rows, {'images': image_index, 'annotationSha256': source_files}


def prepare(electronics, fashion, coco, output, *, workers=4):
    output = Path(output).resolve()
    roots = [Path(p).resolve() for p in (electronics, fashion, coco)]
    if output.exists():
        raise ValueError('Choose a new output directory; never overwrite earlier work')
    if any(output.is_relative_to(root) or root.is_relative_to(output) for root in roots):
        raise ValueError('Review output must be separate from source folders')
    if not 1 <= workers <= 8:
        raise ValueError('Use 1 to 8 workers')
    report, rows, inventory = audit(electronics, fashion, coco, workers=workers)
    output.mkdir(parents=True, exist_ok=False)
    for name, value in [('suitability.json', report), ('source-inventory.json', inventory), ('labels.json', LABELS)]:
        (output / name).write_text(json.dumps(value, indent=2), encoding='utf-8')
    (output / 'review-before-training.jsonl').write_text(
        ''.join(json.dumps(row) + '\n' for row in rows), encoding='utf-8')
    (output / 'README.md').write_text(
        '# Downloaded dataset review\n\n'
        '**Review only; not a training manifest. No model was trained or deployed.**\n\n'
        'Original photos/labels are unchanged and are referenced by private local paths. '
        'Mirror image folders are audited but do not produce duplicate fashion examples.\n\n'
        'Review `suitability.json` for counts, small images, missing data and split overlaps. '
        '`review-before-training.jsonl` contains proposed labels, original boxes/colour text, '
        'publisher splits and review groups. Source metadata is not a verified photo label. '
        'Missing attributes remain unknown. No negative colour/shape/part labels are invented.\n\n'
        'Before training: review licence/attribution, image labels and physical-item grouping; '
        'assign independent train/validation/test groups; copy only approved images into a new '
        'private dataset using the existing item_attribute_data manifest contract. '
        'Do not simply set review flags to true. The group IDs are conservative review hints, '
        'not proof of physical-item independence.\n\n'
        'No shape or component head is supported by these downloads yet. '
        'Public dataset tests cannot establish real rental-photo accuracy or authenticity.\n', encoding='utf-8')
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--electronics-voc', type=Path, required=True)
    parser.add_argument('--fashion', type=Path, required=True)
    parser.add_argument('--electronics-coco', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--workers', type=int, default=4)
    args = parser.parse_args()
    report = prepare(args.electronics_voc, args.fashion, args.electronics_coco, args.output, workers=args.workers)
    print(json.dumps({key: report[key] for key in ('candidateRows', 'candidateTypes', 'trainingReady')}, indent=2), flush=True)


if __name__ == '__main__':
    main()
