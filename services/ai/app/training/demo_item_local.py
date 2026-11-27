"""Offline FYP demonstration. This module has no Gemini/provider execution path."""
import argparse
import base64
import csv
import json
from pathlib import Path

from ..schemas import VerificationRequest
from ..services.image_intelligence import ImageIntelligenceService
from ..services.item_verification import models_status
from ..services.item_attributes import availability


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--images', nargs='+', type=Path)
    p.add_argument('--category', default='Devices')
    p.add_argument('--subcategory', default='Cameras')
    p.add_argument('--product-type', default='camera')
    p.add_argument('--output', type=Path, required=True)
    p.add_argument('--inventory-only', action='store_true')
    args = p.parse_args()
    if args.output.exists():
        raise ValueError('Use a fresh demonstration output directory')
    args.output.mkdir(parents=True)
    _, _, status = models_status()
    _, _, attributes = availability()
    report = {'geminiEnabledForDemo': False, 'actualGeminiCalls': 0, 'models': status,
              'attributeModel': attributes, 'evaluationStatus': 'not_run_no_images'}
    if not args.inventory_only:
        if not args.images or not 3 <= len(args.images) <= 10:
            p.error('Supply 3-10 images, or --inventory-only')
        request = VerificationRequest(expected_type='physical', expected_category=args.category,
            expected_subcategory=args.subcategory, expected_product_type=args.product_type,
            images=[{'content_base64': base64.b64encode(path.read_bytes()).decode('ascii'),
                     'content_type': 'image/png' if path.suffix.lower() == '.png' else 'image/jpeg'} for path in args.images])
        result = ImageIntelligenceService().verify_item(request).model_dump()
        fields = result.get('extracted_fields', {})
        for row in fields.get('images', []):
            index = row['imageIndex']
            visuals = [('yolo', row.pop('annotatedImageJpeg', None)),
                       ('cnn-input', row.get('attributeCnn', {}).pop('inputCropJpeg', None))]
            for cam in row.get('attributeCnn', {}).get('gradCam', []):
                visuals.append((f"gradcam-{cam['head']}", cam.pop('imageJpeg', None)))
            for label, encoded in visuals:
                if encoded:
                    (args.output / f'photo-{index + 1}-{label}.jpg').write_bytes(base64.b64decode(encoded))
        report.update({'evaluationStatus': 'inference_only_not_accuracy', 'assessment': result,
                       'locallyAssessedImages': len(fields.get('images', [])),
                       'fallbackEligibility': fields.get('localDecision', {}),
                       'fallbackInferenceMs': None, 'localInferenceMs': fields.get('localInferenceMs')})
    # Existing genuine training metrics, clearly separated from independent local-photo evaluation.
    root = Path(__file__).resolve().parents[2]
    metrics = root / 'training_runs/renthub_items/results.csv'
    if metrics.is_file():
        with metrics.open(encoding='utf-8') as file:
            rows = list(csv.DictReader(file))
        report['existingYoloTrainingMetrics'] = {k.strip(): v.strip() for k, v in rows[-1].items()} if rows else None
        report['yoloMetricScope'] = 'existing_training_run_validation_not_new_independent_test'
    (args.output / 'report.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    print(f'Local-only evidence written to {args.output}. No Gemini request was made.')


if __name__ == '__main__':
    main()
