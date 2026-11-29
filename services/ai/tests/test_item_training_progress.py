"""Training execution/visibility fixtures; not model-performance evidence."""
import json
import sys
from types import SimpleNamespace

import cv2
import numpy as np
import pytest
import torch

from app.training import train_item_attributes as training


@pytest.fixture(autouse=True)
def restore_threads():
    before = torch.get_num_threads(), cv2.getNumThreads()
    yield
    torch.set_num_threads(before[0])
    cv2.setNumThreads(before[1])


def test_cpu_thread_configuration_and_unavailable_cuda(monkeypatch):
    assert training.training_device('cpu', 2).type == 'cpu'
    assert torch.get_num_threads() == 2
    assert cv2.getNumThreads() == 1
    for invalid in (0, 65):
        with pytest.raises(ValueError, match='threads'):
            training.training_device('cpu', invalid)
    monkeypatch.setattr(torch.cuda, 'is_available', lambda: False)
    with pytest.raises(ValueError, match='unavailable'):
        training.training_device('cuda', 4)


def test_interrupt_has_startup_guidance_and_never_touches_candidate(tmp_path, monkeypatch, capsys):
    candidate = tmp_path / 'candidate'

    def interrupted(_):
        # A message must already be visible before manifest scanning/preprocessing.
        seen = capsys.readouterr().out
        assert 'Starting item CNN training on cpu' in seen
        assert 'Checking manifest' in seen
        raise KeyboardInterrupt

    monkeypatch.setattr(training, 'load_manifest', interrupted)
    monkeypatch.setattr(sys, 'argv', ['training', '--manifest', str(tmp_path / 'fixture.jsonl'),
        '--output', str(candidate), '--device', 'cpu', '--acknowledge-source-permission'])
    with pytest.raises(SystemExit) as stopped:
        training.main()
    assert stopped.value.code == 130
    assert 'Training interrupted' in capsys.readouterr().out
    assert not candidate.exists()


class TinyAttributeFixture(torch.nn.Module):
    def __init__(self, labels, backbone=None):
        super().__init__()
        self.features = torch.nn.Sequential(torch.nn.Conv2d(3, 4, 1), torch.nn.ReLU())
        self.heads = torch.nn.ModuleDict({name: torch.nn.Linear(4, len(values)) for name, values in labels.items()})

    def forward(self, images):
        pooled = self.features(images).mean((2, 3))
        return {name: head(pooled) for name, head in self.heads.items()}


def test_progress_spans_batches_validation_export_and_preserves_inputs(tmp_path, monkeypatch, capsys):
    rows = []
    for i, split in enumerate(('train', 'train', 'validation', 'test')):
        path = tmp_path / f'{i}.png'
        cv2.imwrite(str(path), np.random.default_rng(i).integers(0, 256, (64, 64, 3), dtype=np.uint8))
        rows.append({'path': path.name, 'split': split, 'object': 'camera', 'item_id': f'fixture-{i}',
                     'license_reviewed': True, 'license': 'generated fixture', 'source': 'generated_fixture',
                     'evaluation_scope': 'public_dataset_diagnostic_only', 'colour': {}, 'shape': {}, 'element': {}})
    manifest = tmp_path / 'fixture.jsonl'
    manifest.write_text('\n'.join(json.dumps(row) for row in rows))
    original = {p: p.read_bytes() for p in tmp_path.iterdir() if p.is_file()}
    monkeypatch.setattr(training, 'AttributeCNN', TinyAttributeFixture)
    monkeypatch.setattr(training, 'initialization_model', lambda _: None)
    # Generated execution fixtures use simple local crops. The real shared
    # GrabCut path is exercised in the separate full-EfficientNet CLI smoke run.
    monkeypatch.setattr(training, 'prepare_crop', lambda image, box: (cv2.resize(image, (224, 224)), False))
    args = SimpleNamespace(manifest=manifest, output=tmp_path / 'fixture-candidate', epochs=1,
        batch_size=1, learning_rate=.001, seed=42, fine_tune=False, allow_download=False,
        acknowledge_source_permission=True, device='cpu', cpu_threads=2, log_every=10)
    training.train(args)
    output = capsys.readouterr().out
    assert output.index('Checking manifest') < output.index('Dataset ready') < output.index('Loading EfficientNet')
    assert 'Epoch 1/1 - training: batch 1/2' in output
    assert 'Epoch 1/1 - training: batch 2/2' in output
    assert 'Epoch 1/1 - validation: starting' in output
    assert 'Final test evaluation: batch 1/1' in output
    assert 'Exporting the candidate model' in output
    assert 'deployed models unchanged' in output
    assert all(p.read_bytes() == raw for p, raw in original.items())
    metadata = json.loads((args.output / 'metadata.json').read_text())
    assert metadata['trainingConfiguration']['cpuThreads'] == 2
    assert metadata['trainingConfiguration']['imageProcessingThreads'] == 1
    assert metadata['evaluation']['kind'] == 'public_dataset_diagnostic'
    assert (args.output / 'model.ts').is_file()


def test_progress_reports_elapsed_and_measured_phase_estimate(monkeypatch, capsys):
    monkeypatch.setattr(training.time, 'monotonic', lambda: 20.)
    training.progress('Fixture', 1, 10, 2, 20, 10., loss=.5)
    text = capsys.readouterr().out
    assert 'batch 1/10, 2/20 photos' in text
    assert '10s elapsed, about 90s remaining in this phase' in text
    assert 'loss 0.5000' in text
