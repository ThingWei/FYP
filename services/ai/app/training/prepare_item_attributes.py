"""Create annotation templates; import reviewed VAW instances without downloading images."""
import argparse
import json
from pathlib import Path

from .item_attribute_data import LABELS, LABEL_VERSION, load_manifest, coverage


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--manifest', type=Path)
    parser.add_argument('--vaw', type=Path, help='Existing VAW annotation JSON')
    parser.add_argument('--images', type=Path, help='Existing Visual Genome image directory')
    parser.add_argument('--mapping', type=Path, help='Human-reviewed VAW object-name to catalogue mapping')
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=False)
    (args.output / 'labels.json').write_text(json.dumps({'version': LABEL_VERSION, 'labels': LABELS}, indent=2), encoding='utf-8')
    template = {'path': 'images/your-photo.jpg', 'item_id': 'unique-physical-item-id', 'split': 'train',
                'source': 'local_reviewed', 'source_url': '', 'license': 'owner_permission', 'license_reviewed': False,
                'object': 'smartphone', 'box': [0, 0, 1, 1],
                'colour': {'black': 'visible'}, 'shape': {'rectangular': 'visible'},
                'element': {'screen': 'visible', 'charging_port': 'obscured'}}
    (args.output / 'annotation-template.json').write_text(json.dumps(template, indent=2), encoding='utf-8')
    if args.manifest:
        (args.output / 'coverage.json').write_text(json.dumps(coverage(load_manifest(args.manifest)), indent=2), encoding='utf-8')
    if args.vaw:
        if not args.mapping or not args.images:
            parser.error('--vaw requires --mapping and --images')
        import shutil
        from PIL import Image
        mapping = json.loads(args.mapping.read_text(encoding='utf-8'))
        image_dir = args.images.resolve()
        (args.output / 'images').mkdir()
        rows = []
        for entry in json.loads(args.vaw.read_text(encoding='utf-8')):
            kind = mapping.get(entry['object_name'])
            if kind not in LABELS['object']:
                continue
            source = (image_dir / f"{int(entry['image_id'])}.jpg").resolve()
            if not source.is_relative_to(image_dir) or not source.is_file():
                continue
            with Image.open(source) as image:
                width, height = image.size
            x, y, w, h = entry['instance_bbox']
            box = [max(0, x / width), max(0, y / height), min(1, (x + w) / width), min(1, (y + h) / height)]
            if box[0] >= box[2] or box[1] >= box[3]:
                continue
            destination = args.output / 'images' / source.name
            if not destination.exists():
                shutil.copyfile(source, destination)
            row = {'path': f'images/{source.name}', 'item_id': f"vg-image-{entry['image_id']}",
                   'split': 'UNASSIGNED', 'source': 'vaw', 'source_url': f"https://visualgenome.org/", 'license': 'REVIEW_SOURCE_TERMS',
                   'license_reviewed': False, 'object': kind, 'box': box, 'colour': {}, 'shape': {}, 'element': {}}
            for head in ('colour', 'shape'):
                for state, field in [('visible', 'positive_attributes'), ('absent', 'negative_attributes')]:
                    for label in entry.get(field, []):
                        if label in LABELS[head]:
                            row[head][label] = state
            rows.append(row)
        (args.output / 'review-before-training.jsonl').write_text(''.join(json.dumps(row) + '\n' for row in rows), encoding='utf-8')


if __name__ == '__main__':
    main()
