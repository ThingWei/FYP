"""Optional local caption-derived appearance. Never masquerades as trained CNN evidence."""
from collections import OrderedDict
from functools import lru_cache
import hashlib
import importlib.util
import importlib.metadata
import json
import math
import os
from pathlib import Path
import re
from threading import Lock
import time

ROOT = Path(__file__).resolve().parents[2]
CONTRACT = 'renthub-visible-description-v1'
SOURCE = 'local_pretrained_caption'
TASK = '<MORE_DETAILED_CAPTION>'
MODEL_ID = 'florence-community/Florence-2-base'
REVISION = '00921df66db728a9ceb750f5eca43e5c203a2051'
FILES = ('README.md', 'added_tokens.json', 'config.json', 'generation_config.json',
         'merges.txt', 'model.safetensors', 'preprocessor_config.json', 'processor_config.json',
         'special_tokens_map.json', 'tokenizer.json', 'tokenizer_config.json', 'vocab.json')
INFERENCE_LOCK = Lock()
CACHE_LOCK = Lock()
CACHE = OrderedDict()


def enabled():
    return os.getenv('ITEM_DESCRIPTION_ENABLED', 'false').lower() == 'true'


def directory():
    path = Path(os.getenv('ITEM_DESCRIPTION_MODEL_DIR', 'models/item_description'))
    return (path if path.is_absolute() else ROOT / path).resolve()


@lru_cache(maxsize=32)
def file_digest(path, stamp, size):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def bundle_metadata():
    path = directory()
    metadata = json.loads((path / 'description-metadata.json').read_text(encoding='utf-8'))
    if (not isinstance(metadata, dict) or metadata.get('contract') != CONTRACT or metadata.get('source') != SOURCE
            or metadata.get('repository') != MODEL_ID or metadata.get('revision') != REVISION
            or set(metadata.get('files', {})) != set(FILES)):
        raise ValueError('Incompatible local description bundle')
    for name, expected in metadata['files'].items():
        file = path / name
        stat = file.stat()
        if file_digest(file, stat.st_mtime_ns, stat.st_size) != expected:
            raise ValueError('Local description bundle fingerprint mismatch')
    version = hashlib.sha256(json.dumps(metadata['files'], sort_keys=True).encode()).hexdigest()
    if metadata.get('version') != version:
        raise ValueError('Local description version mismatch')
    return metadata


def readiness():
    if not enabled():
        return {'status': 'disabled', 'contract': CONTRACT}
    try:
        if importlib.util.find_spec('transformers') is None:
            return {'status': 'unavailable', 'reason': 'dependency_missing', 'contract': CONTRACT}
        metadata = bundle_metadata()
        return {'status': 'prepared', 'contract': CONTRACT, 'modelVersion': metadata['version'], 'source': SOURCE}
    except (OSError, ValueError, TypeError, KeyError):
        return {'status': 'unavailable', 'reason': 'artifact_unavailable', 'contract': CONTRACT}


def runtime_signature():
    # Includes switches and actual file contents. Replacing a model invalidates saved evidence.
    try:
        library = importlib.metadata.version('transformers')
    except importlib.metadata.PackageNotFoundError:
        library = 'missing'
    return hashlib.sha256(json.dumps([readiness(), TASK, library, 'conservative-traits-v1'], sort_keys=True).encode()).hexdigest()


@lru_cache(maxsize=1)
def load_model(path, version):
    import torch
    from transformers import AutoProcessor, Florence2ForConditionalGeneration
    processor = AutoProcessor.from_pretrained(path, local_files_only=True, trust_remote_code=False, use_fast=False)
    model = Florence2ForConditionalGeneration.from_pretrained(path, local_files_only=True,
        trust_remote_code=False, use_safetensors=True, dtype=torch.float32,
        attn_implementation='eager').to('cpu').eval()
    model.generation_config.early_stopping = False
    return processor, model


COLOURS = {'black': 'black', 'white': 'white', 'gray': 'grey', 'grey': 'grey',
    'red': 'red', 'orange': 'orange', 'yellow': 'yellow', 'green': 'green', 'blue': 'blue',
    'purple': 'purple', 'pink': 'pink', 'brown': 'brown', 'silver': 'silver', 'gold': 'gold',
    'golden': 'gold', 'transparent': 'transparent', 'beige': 'beige'}
SHAPES = {'rectangular': 'rectangular', 'square': 'square', 'round': 'circular', 'circular': 'circular',
    'oval': 'oval', 'cylindrical': 'cylindrical', 'triangular': 'triangular', 'elongated': 'elongated',
    'curved': 'curved', 'irregular': 'irregular'}
PARTS = {'screen': 'screen', 'display': 'screen', 'buttons': 'buttons', 'button': 'buttons',
    'keyboard': 'keyboard', 'keys': 'keyboard', 'touchpad': 'touchpad', 'camera': 'camera',
    'lens': 'lens', 'earcups': 'earcups', 'ear cups': 'earcups', 'ear pads': 'earcups',
    'ear cushions': 'earcups', 'headband': 'headband', 'cable': 'cable', 'cord': 'cable', 'microphone': 'microphone',
    'sleeves': 'sleeves', 'collar': 'collar', 'zipper': 'zipper', 'pockets': 'pockets',
    'wheels': 'wheels', 'handlebars': 'handlebars', 'pedals': 'pedals', 'saddle': 'saddle',
    'cover': 'cover', 'spine': 'spine', 'pages': 'pages', 'handle': 'handle',
    'strap': 'strap', 'legs': 'legs', 'speaker grille': 'speaker grille'}


def caption_traits(caption):
    """Extract only explicit words; never infer geometry/parts from a product class."""
    if not isinstance(caption, str):
        return {'colours': [], 'shapes': [], 'elements': [], 'summary': ''}
    text = re.sub(r'<[^>]*>|[\x00-\x1f]', ' ', caption[:2000]).lower()
    # Scene colours and text printed on a screen are not target characteristics.
    clauses = re.split(r'[.!?;]|\b(?:while|behind)\b', text)
    target_clauses = []
    for clause in clauses:
        clause = re.split(r'\b(?:against|in front of|on top of|surrounded by|on a|on the)\b', clause)[0]
        clause = re.split(r'\bwith (?:a|the)\b[^.!?]{0,80}\bbackground\b', clause)[0]
        if not re.search(r'\b(?:background|wallpaper|written|text reads|logo|illustration|design is made|graphic consists)\b', clause):
            target_clauses.append(clause)
    text = '. '.join(target_clauses)
    result = {}
    for head, aliases in (('colours', COLOURS), ('shapes', SHAPES), ('elements', PARTS)):
        found = []
        for phrase, label in aliases.items():
            for match in re.finditer(r'\b' + re.escape(phrase) + r'\b', text):
                prefix = text[max(0, match.start() - 45):match.start()]
                if re.search(r'\b(?:no|not|without|cannot see|hidden|possibly|might|maybe)\b(?:\W+\w+){0,3}\W*$', prefix):
                    continue
                if label not in found:
                    found.append(label)
        result[head] = found[:8]
    appearance = result['colours'] + result['shapes']
    result['summary'] = ' '.join(filter(None, [
        'Appears ' + ' and '.join(appearance) + '.' if appearance else '',
        'Visible parts: ' + ', '.join(result['elements']) + '.' if result['elements'] else '']))[:600]
    return result


def selected_crop(image, detections):
    height, width = image.shape[:2]
    boxes = [row for row in detections if isinstance(row, dict)
             and isinstance(row.get('confidence'), (int, float)) and math.isfinite(row['confidence'])
             and isinstance(row.get('boundingBox'), list) and len(row['boundingBox']) == 4
             and all(isinstance(v, (int, float)) and math.isfinite(v) and 0 <= v <= 1 for v in row['boundingBox'])
             and row['boundingBox'][0] < row['boundingBox'][2] and row['boundingBox'][1] < row['boundingBox'][3]]
    chosen = max(boxes, key=lambda row: row['confidence'], default={})
    box = chosen.get('boundingBox', [0, 0, 1, 1])
    x1, y1, x2, y2 = [round(v * s) for v, s in zip(box, [width, height, width, height])]
    crop = image[y1:y2, x1:x2]
    if crop.size == 0 or min(crop.shape[:2]) < 24:
        raise ValueError('Description crop is too small')
    return crop, box


def describe(image, detections, *, deadline=None):
    started = time.monotonic()
    state = readiness()
    result = {'contract': CONTRACT, 'source': SOURCE, 'status': 'unavailable',
              'authenticityVerified': False, 'colours': [], 'shapes': [], 'elements': [], 'summary': ''}
    if state['status'] != 'prepared':
        return {**result, 'status': state['status'], 'reason': state.get('reason', 'disabled')}
    if deadline is not None and started >= deadline:
        return {**result, 'status': 'not_assessed', 'reason': 'description_budget_reached'}
    try:
        crop, box = selected_crop(image, detections)
        key = hashlib.sha256(crop.tobytes() + str(crop.shape).encode() + state['modelVersion'].encode()).hexdigest()
        with CACHE_LOCK:
            if key in CACHE:
                CACHE.move_to_end(key)
                return {**CACHE[key], 'cacheHit': True, 'cropBox': box}
        if not INFERENCE_LOCK.acquire(blocking=False):
            return {**result, 'status': 'not_assessed', 'reason': 'description_busy'}
        try:
            from PIL import Image
            import torch
            processor, model = load_model(str(directory()), state['modelVersion'])
            if deadline is not None and time.monotonic() >= deadline:
                return {**result, 'status': 'not_assessed', 'reason': 'description_budget_reached'}
            photo = Image.fromarray(crop[:, :, ::-1]).convert('RGB')
            photo.thumbnail((768, 768))
            inputs = processor(text=TASK, images=photo, return_tensors='pt')
            remaining = max(.1, min(6., deadline - time.monotonic())) if deadline is not None else 6.
            with torch.inference_mode():
                output = model.generate(**inputs, max_new_tokens=96, do_sample=False, num_beams=1, max_time=remaining)
            generated = processor.batch_decode(output, skip_special_tokens=False)[0]
            caption = processor.post_process_generation(generated, task=TASK, image_size=photo.size).get(TASK, '')
            if not isinstance(caption, str):
                raise ValueError('Unexpected local description output')
            result.update(caption_traits(caption), status='ready', modelVersion=state['modelVersion'],
                caption=caption[:1200], cropBox=box, confidenceMeaning='generated_description_not_calibrated_probability',
                inferenceMs=round((time.monotonic() - started) * 1000), cacheHit=False)
        finally:
            INFERENCE_LOCK.release()
        with CACHE_LOCK:
            CACHE[key] = result.copy()
            while len(CACHE) > 24:
                CACHE.popitem(last=False)
        return result
    except Exception:
        # Optional descriptions cannot suppress object/risk evidence or leak provider/file errors.
        return {**result, 'reason': 'description_unavailable', 'inferenceMs': round((time.monotonic() - started) * 1000)}
