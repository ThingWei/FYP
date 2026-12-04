import test, { before, after, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import request from 'supertest';
import { MongoMemoryServer } from 'mongodb-memory-server';
import { app } from '../src/app.js';
import { env } from '../src/config/env.js';
import { connectDatabase, disconnectDatabase } from '../src/config/database.js';
import { storageAdapter } from '../src/integrations/storageAdapter.js';
import { uploadService } from '../src/modules/upload/upload.service.js';
import { UploadAssetModel, UPLOAD_PURPOSES } from '../src/modules/upload/upload.model.js';
import { RentalModel } from '../src/modules/rental/rental.model.js';

let mongo;
const defaults = { mode: env.storageMode, auth: env.authMode };
const headers = id => ({ 'x-user-id': id, 'x-user-roles': id === 'storage-admin' ? 'admin' : 'renter,owner' });
const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=', 'base64');
before(async () => {
  env.storageMode = 'local'; env.authMode = 'mock';
  mongo = await MongoMemoryServer.create(); await connectDatabase(mongo.getUri());
});
afterEach(async () => {
  env.storageMode = 'local'; env.authMode = 'mock';
  for (const asset of await UploadAssetModel.find({ storageProvider: 'local' })) await storageAdapter.delete(asset.storagePath, 'local');
  await UploadAssetModel.deleteMany({}); await RentalModel.deleteMany({});
});
after(async () => { await disconnectDatabase(); await mongo.stop(); env.storageMode = defaults.mode; env.authMode = defaults.auth; });

test('every photo purpose uses stable references and owner/admin protected byte retrieval', async () => {
  for (const purpose of UPLOAD_PURPOSES) {
    const response = await request(app).post('/api/v1/uploads').set(headers('storage-owner'))
      .field('purpose', purpose).attach('file', png, 'local.png').expect(201);
    const asset = response.body.data;
    assert.equal(asset.storageProvider, 'local');
    assert.match(asset.reference, /^upload:\/\/UPL-/);
    assert.match(asset.contentUrl, /^\/api\/v1\/uploads\//);
    assert.equal(asset.storagePath, undefined);
    assert.ok(!JSON.stringify(asset).includes('C:\\'));
    for (const actor of ['storage-owner', 'storage-admin']) {
      const bytes = await request(app).get(`/api/v1/uploads/${asset.id}/content`).set(headers(actor)).expect(200);
      assert.deepEqual(bytes.body, png);
      assert.equal(bytes.headers['cache-control'], 'private, no-store');
    }
    if (!['avatar', 'listing_image'].includes(purpose)) {
      await request(app).get(asset.contentUrl).set(headers('storage-outsider')).expect(403);
      await request(app).get(`/api/v1/uploads/public/${asset.id}/content`).expect(404);
    }
  }
});

test('both legacy public paths and normal content paths require authentication for local photos', async () => {
  const { body } = await request(app).post('/api/v1/uploads').set(headers('storage-owner'))
    .field('purpose', 'listing_image').attach('file', png, 'local.png').expect(201);
  env.authMode = 'local';
  await request(app).get(body.data.contentUrl).expect(401);
  await request(app).get(`/api/v1/uploads/${body.data.id}/content`).expect(401);
});

test('provider switching preserves local bytes and cloud metadata without any paused cloud request', async () => {
  const { body } = await request(app).post('/api/v1/uploads').set(headers('storage-owner'))
    .field('purpose', 'listing_image').attach('file', png, 'local.png').expect(201);
  const local = await UploadAssetModel.findOne({ publicId: body.data.id });
  env.storageMode = 'supabase';
  assert.deepEqual(await uploadService.read(local), png);
  env.storageMode = 'local';
  const cloud = await UploadAssetModel.create({ publicId: 'UPL-CLOUDSTORAGEFIXTURE', uploadedBy: 'storage-owner',
    purpose: 'listing_image', visibility: 'public', originalName: 'old.png', contentType: 'image/png',
    size: png.length, storageProvider: 'supabase', storagePath: 'public/old-supabase-file.png', sha256: 'a'.repeat(64) });
  const before = cloud.toObject();
  let fetches = 0; const fetch = globalThis.fetch;
  globalThis.fetch = async () => { fetches++; throw new Error('Cloud must not be contacted'); };
  try {
    const response = await request(app).get(`/api/v1/uploads/public/${cloud.publicId}/content`).expect(503);
    assert.equal(response.body.error.code, 'REMOTE_STORAGE_PAUSED');
    await assert.rejects(storageAdapter.delete(cloud.storagePath, 'supabase'), e => e.code === 'REMOTE_STORAGE_PAUSED');
    assert.equal(fetches, 0);
  } finally { globalThis.fetch = fetch; }
  assert.deepEqual((await UploadAssetModel.findOne({ publicId: cloud.publicId })).toObject(), before);
});

test('AI/OCR consumers receive owned local bytes and cannot use another account or wrong purpose', async () => {
  const { body } = await request(app).post('/api/v1/uploads').set(headers('storage-owner'))
    .field('purpose', 'verification_document').attach('file', png, 'identity-fixture.png').expect(201);
  const actor = { authId: 'storage-owner' }, refs = [body.data.reference];
  const result = await uploadService.readOwnedReferences(actor, refs, ['verification_document']);
  assert.equal(result[0].content_base64, png.toString('base64'));
  await assert.rejects(uploadService.readOwnedReferences({ authId: 'other' }, refs, ['verification_document']));
  await assert.rejects(uploadService.readOwnedReferences(actor, refs, ['listing_image']));
});

test('restoring Supabase serves cloud references through the retained cloud adapter', async () => {
  const previous = { url: env.supabaseUrl, key: env.supabaseSecretKey, bucket: env.supabaseStorageBucket };
  env.storageMode = 'supabase'; env.supabaseUrl = 'https://storage-fixture.supabase.co';
  env.supabaseSecretKey = 'fixture-server-key'; env.supabaseStorageBucket = 'fixture';
  const original = globalThis.fetch; let requests = 0;
  globalThis.fetch = async () => { requests++; return new Response(png, { status: 200, headers: { 'content-type': 'image/png' } }); };
  try {
    assert.deepEqual(await storageAdapter.download('public/retained.png', 'supabase'), png);
    assert.equal(requests, 1);
  } finally {
    globalThis.fetch = original; env.storageMode = 'local';
    env.supabaseUrl = previous.url; env.supabaseSecretKey = previous.key; env.supabaseStorageBucket = previous.bucket;
  }
});

test('handover and return evidence stays available to the actual counterparty only', async () => {
  const { body } = await request(app).post('/api/v1/uploads').set(headers('storage-owner'))
    .field('purpose', 'handover_evidence').attach('file', png, 'condition.png').expect(201);
  await RentalModel.collection.insertOne({ publicId: 'r-storage-fixture', ownerId: 'storage-owner',
    renterId: 'storage-renter', handover: { evidence: [body.data.reference] } });
  await request(app).get(body.data.contentUrl).set(headers('storage-renter')).expect(200);
  await request(app).get(body.data.contentUrl).set(headers('storage-outsider')).expect(403);
  await request(app).delete(`/api/v1/uploads/${body.data.id}`).set(headers('storage-owner')).expect(409);
});

test('local reads reject path traversal and missing files without exposing disk locations', async () => {
  await assert.rejects(storageAdapter.download('../outside.png', 'local'), /Invalid storage path/);
  await assert.rejects(storageAdapter.download('private/does-not-exist.png', 'local'), error => error.code === 'FILE_UNAVAILABLE');
  await assert.rejects(storageAdapter.download('public/unknown.png', null), error => error.code === 'STORAGE_UNAVAILABLE');
  const health = await request(app).get('/api/v1/health').expect(200);
  assert.equal(health.body.data.storage.remoteReadsEnabled, false);
  assert.equal(health.body.data.storage.provider, 'local');
  assert.equal(Object.hasOwn(await storageAdapter.verify({ writeProbe: true }), 'directory'), false);
});
