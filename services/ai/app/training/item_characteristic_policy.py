"""Research-candidate eligibility, lineage and immutable item-type checks."""
import hashlib
import json
from pathlib import Path

from .item_attribute_data import LABELS

HEADS = ('colour', 'shape', 'element')
GATES = {'threshold': .70, 'trainingPositive': 50, 'trainingNegative': 50,
         'evaluationPositive': 10, 'evaluationNegative': 10, 'precision': .85, 'recall': .60}


def frozen_object_fingerprint(model):
    digest = hashlib.sha256()
    for key, value in sorted(model.state_dict().items()):
        if key.startswith(('features.', 'heads.object.')):
            tensor = value.detach().cpu().contiguous()
            digest.update(f'{key}:{tensor.dtype}:{tuple(tensor.shape)}:'.encode())
            digest.update(tensor.numpy().tobytes())
    return digest.hexdigest()


def initialization_lineage(metadata):
    if metadata.get('initializationCandidate') and not metadata.get('initializationChain'):
        raise ValueError('Initialization ancestor lineage incomplete; use the base item-type candidate')
    return [*metadata.get('initializationChain', []), {
        'version': metadata['version'], 'weightsSha256': metadata['weightsSha256'],
        'datasetFingerprint': metadata.get('datasetFingerprint'),
    }]


def reviewed_test_gate(manifest):
    """An expanded review pack cannot train/evaluate before the human export."""
    manifest = Path(manifest)
    preparation = manifest.parent / 'preparation.json'
    if not preparation.is_file():
        return
    info = json.loads(preparation.read_text(encoding='utf-8'))
    if info.get('contract') != 'renthub-characteristic-review-v2':
        return
    if (info.get('status') != 'review_complete'
            or not info.get('humanTestReviewSha256') or not info.get('agentReviewSha256')
            or info.get('manifestSha256') != hashlib.sha256(manifest.read_bytes()).hexdigest()):
        raise ValueError('Complete and import the 120-photo human review before final training/evaluation')
    human = manifest.parent / 'human-test-review.json'
    agent = manifest.parent / 'agent-review.json'
    for file, key in ((human, 'humanTestReviewSha256'), (agent, 'agentReviewSha256')):
        if not file.is_file() or hashlib.sha256(file.read_bytes()).hexdigest() != info[key]:
            raise ValueError('Reviewed annotation evidence is missing or changed')


def attribute_eligibility(splits, validation, test):
    result = {'policy': GATES, 'status': 'diagnostic_only', 'eligible': {}, 'perAttribute': {}}
    for head in HEADS:
        eligible, rows = [], {}
        for label in LABELS[head]:
            counts = {s: {state: sum(r.get(head, {}).get(label) == state for r in data)
                           for state in ('visible', 'absent')} for s, data in splits.items()}
            reasons = []
            if counts['train']['visible'] < GATES['trainingPositive'] or counts['train']['absent'] < GATES['trainingNegative']:
                reasons.append('insufficient_training_labels')
            for cohort, metrics in (('validation', validation), ('test', test)):
                row = metrics[head]['perAttribute'].get(label, {})
                if (counts[cohort]['visible'] < GATES['evaluationPositive']
                        or counts[cohort]['absent'] < GATES['evaluationNegative']):
                    reasons.append(f'insufficient_{cohort}_labels')
                if row.get('precision') is None or row['precision'] < GATES['precision']:
                    reasons.append(f'{cohort}_precision_below_gate')
                if row.get('recall') is None or row['recall'] < GATES['recall']:
                    reasons.append(f'{cohort}_recall_below_gate')
            if not reasons:
                eligible.append(label)
            rows[label] = {'counts': counts, 'eligibleForDeploymentReview': not reasons, 'reasons': reasons}
        result['eligible'][head], result['perAttribute'][head] = eligible, rows
    return result
