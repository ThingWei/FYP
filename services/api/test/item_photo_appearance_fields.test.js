import test from 'node:test';
import assert from 'node:assert/strict';
import { itemPhotoReviewFields } from '../src/modules/admin/itemPhotoReviewFields.js';

test('caption descriptions stay separate from CNN predictions and exclude private/raw output', () => {
  const source = { models: { visibleDescription: { status: 'prepared', modelVersion: 'local-v1' } },
    images: [{ imageIndex: 0, attributeCnn: { status: 'ready', colours: [] }, visibleDescription: {
      status: 'ready', contract: 'renthub-visible-description-v1', source: 'local_pretrained_caption',
      modelVersion: 'local-v1', authenticityVerified: false, summary: 'Appears black.',
      colours: ['black', { token: 'PRIVATE' }, 'bad\nlabel'], shapes: ['circular'], elements: ['earcups'],
      caption: 'PRIVATE raw caption', privatePath: 'PRIVATE', providerToken: 'PRIVATE', confidence: .99 } }] };
  const before = structuredClone(source);
  const result = itemPhotoReviewFields(source);
  assert.deepEqual(result.images[0].visibleDescription.colours, ['black']);
  assert.equal(result.images[0].visibleDescription.source, 'local_pretrained_caption');
  assert.equal(result.models.visibleDescription.status, 'prepared');
  assert.deepEqual(result.images[0].attributeCnn.colours, []);
  assert.ok(!JSON.stringify(result).includes('PRIVATE'));
  assert.ok(!Object.hasOwn(result.images[0].visibleDescription, 'confidence'));
  assert.deepEqual(source, before);
});

test('one bounded headline survives; competing or private summary fields do not', () => {
  const result = itemPhotoReviewFields({ localDecision: { views: [
    { imageIndex: 0, itemSummary: { status: 'possible', label: 'headphones', providerToken: 'PRIVATE' } },
    { imageIndex: 1, itemSummary: { status: 'needs_review', label: 'banana', rawIc: 'PRIVATE' } },
    { imageIndex: 2, itemSummary: { status: 'internal_stack_trace', label: 'PRIVATE' } },
  ] } });
  assert.deepEqual(result.localDecision.views[0].itemSummary, { status: 'possible', label: 'headphones' });
  assert.deepEqual(result.localDecision.views[1].itemSummary, { status: 'needs_review' });
  assert.equal(result.localDecision.views[2].itemSummary, undefined);
  assert.ok(!JSON.stringify(result).includes('PRIVATE'));
});

test('approved appearance statuses and support survive the admin privacy projection', () => {
  const support = { colour: [], shape: ['rectangular'], element: ['screen'] };
  const checks = { colour: 'not_trained', shape: 'identified', element: 'not_identified' };
  const source = { attributeModel: { status: 'ready', supportedAttributes: support }, images: [{ imageIndex: 0,
    attributeCnn: { status: 'ready', attributeChecks: checks, supportedAttributes: support,
      shapes: [{ label: 'rectangular', confidence: .9, state: 'visible' }] } }] };
  const before = structuredClone(source);
  const result = itemPhotoReviewFields(source);
  assert.deepEqual(result.images[0].attributeCnn.attributeChecks, checks);
  assert.deepEqual(result.images[0].attributeCnn.supportedAttributes, support);
  assert.deepEqual(result.attributeModel.supportedAttributes, support);
  assert.equal(result.images[0].attributeCnn.shapes[0].label, 'rectangular');
  assert.deepEqual(source, before, 'reading evidence must not mutate stored data');
});

test('status fields cannot disclose arbitrary provider, identity or server metadata', () => {
  const result = itemPhotoReviewFields({ rawIc: 'private', extractedIdentity: 'private',
    attributeModel: { supportedAttributes: { colour: ['black'], secret: ['private'] }, token: 'private' },
    images: [{ attributeCnn: { attributeChecks: { colour: 'provider stack trace', shape: 'foreground_unavailable',
      element: 'unavailable', rawIc: 'private', server: 'private' },
      supportedAttributes: { colour: ['black', 'bad\nlabel', { secret: 'private' }], secret: ['private'] },
      privatePath: 'private', credentials: 'private' } }] });
  assert.deepEqual(result.images[0].attributeCnn.attributeChecks, { shape: 'foreground_unavailable', element: 'unavailable' });
  assert.deepEqual(result.images[0].attributeCnn.supportedAttributes, { colour: ['black'] });
  assert.deepEqual(result.attributeModel.supportedAttributes, { colour: ['black'] });
  assert.equal(JSON.stringify(result).includes('private'), false);
});

test('old saved photo results remain compatible without new fields', () => {
  const result = itemPhotoReviewFields({ images: [{ attributeCnn: { status: 'ready',
    colours: [{ label: 'black', confidence: .8, state: 'visible' }] } }] });
  assert.equal(result.images[0].attributeCnn.colours[0].label, 'black');
  assert.equal(Object.hasOwn(result.images[0].attributeCnn, 'attributeChecks'), false);
});

test('per-head support metadata is bounded and rejects non-array values', () => {
  const result = itemPhotoReviewFields({ images: [{ attributeCnn: { attributeChecks: [],
    supportedAttributes: { colour: Array(150).fill('black'), shape: 'rectangular', element: [{ internal: true }] } } }] });
  assert.deepEqual(result.images[0].attributeCnn.attributeChecks, {});
  assert.equal(result.images[0].attributeCnn.supportedAttributes.colour.length, 100);
  assert.equal(Object.hasOwn(result.images[0].attributeCnn.supportedAttributes, 'shape'), false);
  assert.deepEqual(result.images[0].attributeCnn.supportedAttributes.element, []);
});
