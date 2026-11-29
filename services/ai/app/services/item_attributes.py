"""Local attribute inference and genuine image-derived visual evidence."""
import base64
import hashlib
import json
import os
from functools import lru_cache
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def jpeg(image, maximum=768):
    import cv2
    height, width = image.shape[:2]
    if max(height, width) > maximum:
        image = cv2.resize(image, (round(width * maximum / max(height, width)),
                                   round(height * maximum / max(height, width))))
    ok, data = cv2.imencode('.jpg', image, [cv2.IMWRITE_JPEG_QUALITY, 78])
    if not ok:
        raise ValueError('Could not encode evidence')
    encoded = base64.b64encode(data).decode('ascii')
    if len(encoded) > 180000:
        scale = min(1., 512 / max(image.shape[:2]))
        image = cv2.resize(image, (max(1, round(image.shape[1] * scale)), max(1, round(image.shape[0] * scale))))
        ok, data = cv2.imencode('.jpg', image, [cv2.IMWRITE_JPEG_QUALITY, 60])
        encoded = base64.b64encode(data).decode('ascii') if ok else ''
    if not encoded or len(encoded) > 180000:
        raise ValueError('Evidence image exceeds bounded storage size')
    return encoded


def prepare_crop(image, bounds=None):
    """Common training/inference preprocessing; background removal is approximate."""
    import cv2
    import numpy as np
    height, width = image.shape[:2]
    box = bounds or [0, 0, 1, 1]
    x1, y1, x2, y2 = [max(0, min(size, round(value * size))) for value, size in
                      zip(box, [width, height, width, height])]
    crop = image[y1:y2, x1:x2].copy()
    if crop.size == 0:
        raise ValueError('Empty CNN crop')
    crop = cv2.resize(crop, (224, 224), interpolation=cv2.INTER_AREA)
    foreground = False
    try:
        cv2.setRNGSeed(42)
        mask = np.zeros((224, 224), np.uint8)
        cv2.grabCut(crop, mask, (3, 3, 218, 218), np.zeros((1, 65), np.float64),
                    np.zeros((1, 65), np.float64), 2, cv2.GC_INIT_WITH_RECT)
        visible = (mask == cv2.GC_FGD) | (mask == cv2.GC_PR_FGD)
        foreground = .05 < float(visible.mean()) < .98
        if foreground:
            crop[~visible] = 255
    except cv2.error:
        pass
    return crop, foreground


def tensor_from_crop(crop):
    import torch
    import numpy as np
    rgb = np.ascontiguousarray(crop[:, :, ::-1])
    tensor = torch.from_numpy(rgb).permute(2, 0, 1).float() / 255
    return ((tensor - torch.tensor([.485, .456, .406])[:, None, None]) /
            torch.tensor([.229, .224, .225])[:, None, None])


@lru_cache(maxsize=2)
def load_bundle(directory, stamp):
    import torch
    from .item_attribute_model import AttributeCNN, CONTRACT, PREPROCESSING
    metadata = json.loads((directory / 'metadata.json').read_text(encoding='utf-8'))
    labels = metadata.get('labels', {})
    if (metadata.get('contract') != CONTRACT or metadata.get('architecture') != 'efficientnet_b0'
            or metadata.get('preprocessing') != PREPROCESSING
            or set(labels) != {'object', 'colour', 'shape', 'element'}
        or any(not isinstance(v, list) or not v or len(v) > 200 or len(set(v)) != len(v)
                   or any(not isinstance(s, str) or not s or len(s) > 80 for s in v) for v in labels.values())
            or metadata.get('evaluation', {}).get('status') != 'evaluated'
            or metadata.get('evaluation', {}).get('object', {}).get('samples', 0) < 1):
        raise ValueError('Attribute model has no compatible independent evaluation')
    weights = directory / 'weights.pt'
    if hashlib.sha256(weights.read_bytes()).hexdigest() != metadata.get('weightsSha256'):
        raise ValueError('Attribute weight fingerprint mismatch')
    model = AttributeCNN(labels)
    model.load_state_dict(torch.load(weights, map_location='cpu', weights_only=True))
    model.eval()
    with torch.inference_mode():
        result = model(torch.zeros(1, 3, 224, 224))
    if any(result[k].shape != (1, len(v)) or not torch.isfinite(result[k]).all() for k, v in labels.items()):
        raise ValueError('Invalid attribute model logits')
    return model, metadata


def availability():
    path = Path(os.getenv('ITEM_ATTRIBUTE_MODEL_DIR', 'models/item_attributes'))
    path = path if path.is_absolute() else ROOT / path
    try:
        stamp = ((path / 'metadata.json').stat().st_mtime_ns, (path / 'weights.pt').stat().st_mtime_ns)
        model, metadata = load_bundle(path, stamp)
        return model, metadata, {'status': 'ready', 'modelVersion': metadata['version'],
                                 'supportedTypes': metadata.get('supportedTypes', []),
                                 'supportedAttributes': metadata.get('supportedAttributes', {}),
                                 'evaluation': metadata['evaluation']}
    except Exception:
        return None, {}, {'status': 'not_trained' if not path.exists() else 'unavailable',
                           'reason': 'Attribute model not trained' if not path.exists() else 'Attribute artifact failed compatibility or evaluation checks'}


def infer(image, detections, model, metadata, status, threshold=.70):
    import cv2
    import numpy as np
    import torch
    # Select by detector score only. Do not choose a crop to force the selected category.
    detection = max((d for d in detections if d.get('boundingBox')), key=lambda d: d['confidence'], default=None)
    bounds = detection['boundingBox'] if detection else None
    crop, foreground = prepare_crop(image, bounds)
    result = {**status, 'inputCropJpeg': jpeg(crop), 'cropBox': bounds or [0, 0, 1, 1],
              'cropSource': detection['source'] if detection else 'full_image',
              'foregroundStatus': 'estimated' if foreground else 'not_established',
              'gradCamStatus': 'unavailable', 'colours': [], 'shapes': [], 'elements': [],
              'attributeChecks': {h: 'unavailable' for h in ('colour', 'shape', 'element')}}
    if model is None:
        return result
    tensor = tensor_from_crop(crop).unsqueeze(0)
    with torch.inference_mode():
        logits = model(tensor)
        if any(not torch.isfinite(value).all() for value in logits.values()):
            raise ValueError('Non-finite attribute prediction')
        probabilities = {k: (v.softmax(1) if k == 'object' else v.sigmoid())[0].tolist() for k, v in logits.items()}
    labels = metadata['labels']
    index = int(np.argmax(probabilities['object']))
    result['object'] = {'label': labels['object'][index], 'confidence': round(probabilities['object'][index], 4)}
    result['object']['supported'] = labels['object'][index] in metadata.get('supportedTypes', [])
    mapping = {'colour': 'colours', 'shape': 'shapes', 'element': 'elements'}
    for head, key in mapping.items():
        supported = set(metadata.get('supportedAttributes', {}).get(head, []))
        if not supported:
            result['attributeChecks'][head] = 'not_trained'
            continue
        # Never report scene/background colours when foreground extraction failed.
        if head == 'colour' and not foreground:
            result['attributeChecks'][head] = 'foreground_unavailable'
            continue
        result[key] = [{'label': label, 'confidence': round(score, 4), 'state': 'visible'}
                       for label, score in zip(labels[head], probabilities[head])
                       if score >= threshold and label in supported]
        result['attributeChecks'][head] = 'identified' if result[key] else 'not_identified'
    # Real class-specific Grad-CAM plus one attribute map; bounded CPU/storage use.
    from .item_attribute_model import grad_cam
    targets = [('object', index)]
    for head, key in mapping.items():
        if result[key]:
            targets.append((head, labels[head].index(result[key][0]['label'])))
            break
    maps = []
    try:
        for head, selected in targets:
            heat = grad_cam(model, tensor, head, selected)
            if heat is not None:
                overlay = cv2.addWeighted(crop, .55, cv2.applyColorMap((heat * 255).astype(np.uint8), cv2.COLORMAP_JET), .45, 0)
                maps.append({'head': head, 'label': labels[head][selected], 'imageJpeg': jpeg(overlay)})
        result['gradCamStatus'] = 'ready' if maps else 'no_positive_activation'
    except (RuntimeError, ValueError):
        result['gradCamStatus'] = 'unsupported'
    result['gradCam'] = maps
    return result


def annotate(image, detections):
    import cv2
    canvas = image.copy()
    height, width = canvas.shape[:2]
    for row in detections:
        box = row.get('boundingBox')
        if not box:
            continue
        x1, y1, x2, y2 = [round(v * s) for v, s in zip(box, [width, height, width, height])]
        cv2.rectangle(canvas, (x1, y1), (x2, y2), (235, 99, 37), max(1, round(width / 400)))
        cv2.putText(canvas, f"{row['label']} {row['confidence']:.2f}", (x1, max(18, y1)),
                    cv2.FONT_HERSHEY_SIMPLEX, max(.45, width / 1400), (235, 99, 37), 2)
    return jpeg(canvas)
