"""Explicit one-time download of pinned public weights; inference stays offline."""
import argparse
import hashlib
import json
from pathlib import Path
import urllib.request
from concurrent.futures import ThreadPoolExecutor

from ..services.item_description import MODEL_ID, REVISION, FILES, CONTRACT, SOURCE


def prepare(output, allow_download=False):
    if not allow_download:
        raise ValueError('Use --allow-download for the one-time public model download')
    output = Path(output).resolve()
    if output.exists():
        raise ValueError('Use a new directory; existing model bundles are never overwritten')
    output.mkdir(parents=True)
    def fetch(name):
        request = urllib.request.Request(f'https://huggingface.co/{MODEL_ID}/resolve/{REVISION}/{name}',
            headers={'User-Agent': 'RentHub-local-description-setup/1.0'})
        digest = hashlib.sha256()
        with urllib.request.urlopen(request, timeout=90) as response, (output / name).open('xb') as file:
            while chunk := response.read(1024 * 1024):
                file.write(chunk)
                digest.update(chunk)
        print(f'Prepared {name}', flush=True)
        return name, digest.hexdigest()
    with ThreadPoolExecutor(max_workers=4) as pool:
        files = dict(pool.map(fetch, FILES))
    config = json.loads((output / 'config.json').read_text())
    if config.get('model_type') != 'florence2' or config.get('auto_map'):
        raise ValueError('Native model configuration required; remote Python code is not permitted')
    metadata = {'contract': CONTRACT, 'source': SOURCE, 'repository': MODEL_ID, 'revision': REVISION,
        'originalRepository': 'microsoft/Florence-2-base', 'license': 'MIT (publisher declaration)',
        'modelCard': 'README.md', 'files': files,
        'version': hashlib.sha256(json.dumps(files, sort_keys=True).encode()).hexdigest(),
        'purpose': 'Caption-derived visible characteristics; separate from the project-trained attribute CNN',
        'realRentalPhotoEvaluation': 'not_evaluated', 'authenticityVerified': False}
    (output / 'description-metadata.json').write_text(json.dumps(metadata, indent=2), encoding='utf-8')
    return metadata


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=Path('models/item_description'))
    parser.add_argument('--allow-download', action='store_true')
    args = parser.parse_args()
    metadata = prepare(args.output, args.allow_download)
    print(json.dumps({'status': 'prepared', 'version': metadata['version'], 'output': str(args.output)}))
