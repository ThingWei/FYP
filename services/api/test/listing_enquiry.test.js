import test, { before, beforeEach, after } from 'node:test';
import assert from 'node:assert/strict';
import request from 'supertest';
import { MongoMemoryServer } from 'mongodb-memory-server';
import { app } from '../src/app.js';
import { connectDatabase, disconnectDatabase } from '../src/config/database.js';
import { ListingModel } from '../src/modules/listing/listing.model.js';
import { BookingModel } from '../src/modules/booking/booking.model.js';
import { UserModel } from '../src/modules/user/user.model.js';
import { ThreadModel } from '../src/modules/communication/thread.model.js';
import { MessageModel } from '../src/modules/communication/message.model.js';
import { NotificationModel } from '../src/modules/communication/notification.model.js';
import { ensureThreadIndexes } from '../src/modules/communication/threadIndexes.js';

let mongo;
const headers = (id, role = 'renter') => ({ 'x-user-id': id,
  'x-user-roles': role, 'x-user-name': id });
const renter = headers('renter'), owner = headers('owner', 'owner');
const models = [ListingModel, BookingModel, UserModel, ThreadModel, MessageModel, NotificationModel];
before(async () => {
  mongo = await MongoMemoryServer.create();
  await connectDatabase(mongo.getUri());
  await Promise.all(models.map(model => model.init()));
  await ensureThreadIndexes();
});
beforeEach(async () => {
  await Promise.all(models.map(model => model.deleteMany({})));
  await UserModel.create(['renter', 'other', 'owner', 'stranger', 'admin'].map(id => ({
    authId: id, displayName: id, email: `${id}@example.test`,
    roles: id === 'admin' ? ['admin'] : ['renter', 'owner'],
    activeRole: id === 'admin' ? 'admin' : id === 'owner' ? 'owner' : 'renter',
  })));
  await ListingModel.create(['physical', 'service'].map(listingType => ({
    publicId: `l-${listingType}`, ownerId: 'owner', ownerName: 'Owner',
    title: listingType === 'service' ? 'Photography session' : 'Camera',
    category: listingType === 'service' ? 'Services' : 'Devices', listingType,
    dailyPrice: 100, location: 'Kuala Lumpur', status: 'active',
    ...(listingType === 'service' ? { serviceDetails: {
      packageName: 'Portrait session', durationMinutes: 60, venueMode: 'online',
    } } : { condition: 'Good', fulfilmentMethods: ['pickup'] }),
  })));
});
after(async () => { await disconnectDatabase(); await mongo.stop(); });
const enquire = (id = 'l-physical', identity = renter) =>
  request(app).post(`/api/v1/messages/threads/from-listing/${id}`).set(identity);
const send = (threadId, identity, text, clientMessageId) =>
  request(app).post(`/api/v1/messages/threads/${threadId}/messages`).set(identity)
    .send({ text, ...(clientMessageId && { clientMessageId }) });

test('item and service enquiries are concurrent-safe without creating a booking or sending a message', async () => {
  for (const id of ['l-physical', 'l-service']) {
    const replies = await Promise.all([enquire(id), enquire(id), enquire(id)]);
    for (const reply of replies) assert.equal(reply.status, 200, JSON.stringify(reply.body));
    assert.equal(new Set(replies.map(reply => reply.body.data.id)).size, 1);
    assert.equal(replies[0].body.data.kind, 'listing_enquiry');
    assert.equal(replies[0].body.data.bookingId, undefined);
    assert.equal(replies[0].body.data.otherParticipant.id, 'owner');
  }
  await enquire('l-physical', headers('other')).expect(200);
  assert.equal(await ThreadModel.countDocuments(), 3);
  assert.equal(await BookingModel.countDocuments(), 0);
  assert.equal(await MessageModel.countDocuments(), 0);
  assert.equal(await NotificationModel.countDocuments(), 0);
});

test('enquiries retain listing context, share one inbox conversation, support replies and notification navigation', async () => {
  const physical = (await enquire().expect(200)).body.data;
  const service = (await enquire('l-service').expect(200)).body.data;
  const sent = await send(physical.id, renter, 'Is this available?', 'enquiry:camera').expect(201);
  assert.deepEqual(sent.body.data.listingContext,
    { listingId: 'l-physical', title: 'Camera', listingType: 'physical' });
  await send(service.id, renter, 'Can you do graduation photos?', 'enquiry:service').expect(201);
  const retried = await send(physical.id, renter, 'Is this available?', 'enquiry:camera').expect(201);
  assert.equal(retried.body.data.id, sent.body.data.id);
  await send(service.id, renter, 'Is this available?', 'enquiry:camera').expect(409);
  await send(service.id, owner, 'Yes, please tell me the date.', 'enquiry:reply').expect(201);
  for (const identity of [owner, renter]) {
    const inbox = await request(app).get('/api/v1/messages/threads').set(identity).expect(200);
    assert.equal(inbox.body.data.length, 1);
    assert.equal(inbox.body.data[0].bookingCount, 0);
    assert.equal(inbox.body.data[0].threadIds.length, 2);
    const history = await request(app).get(`/api/v1/messages/threads/${physical.id}/messages`)
      .set(identity).expect(200);
    assert.equal(history.body.data.length, 3);
    assert.ok(history.body.data.some(row => row.listingContext.title === 'Photography session'));
  }
  const detail = await request(app).get(`/api/v1/messages/threads/${service.id}`).set(owner).expect(200);
  assert.equal(detail.body.data.otherParticipant.id, 'renter');
  const note = await NotificationModel.findOne({ userId: 'owner', entityId: physical.id });
  const target = await request(app).get(`/api/v1/messages/notifications/${note.publicId}/target`).set(owner).expect(200);
  assert.deepEqual(target.body.data, { kind: 'chat', threadId: physical.id });
  await request(app).post(`/api/v1/messages/threads/${physical.id}/read`).set(owner).expect(200);
  assert.equal(await MessageModel.countDocuments({ recipientId: 'owner', readAt: null }), 0);
  assert.equal(await BookingModel.countDocuments(), 0);
});

test('listing entry rejects self-chat, forged fields, invalid IDs, unavailable listings and non-renters', async () => {
  await enquire('l-physical', headers('admin', 'admin')).expect(403);
  await enquire('l-physical', owner).expect(400);
  await enquire('invalid').expect(422);
  await enquire('l-missing').expect(404);
  await enquire().send({ ownerId: 'stranger', listingTitle: 'Forged' }).expect(422);
  for (const status of ['draft', 'pending_review', 'inactive']) {
    await ListingModel.updateOne({ publicId: 'l-physical' }, { $set: { status } });
    await enquire().expect(404);
  }
  await ListingModel.updateOne({ publicId: 'l-physical' }, { $set: { status: 'active', deletedAt: new Date() } });
  await enquire().expect(404);
  assert.equal(await ThreadModel.countDocuments(), 0);
});

test('blocked or restricted accounts cannot open or send enquiries, and outsiders cannot read them', async () => {
  for (const [blocker, blocked] of [['renter', 'owner'], ['owner', 'renter']]) {
    await UserModel.updateOne({ authId: blocker }, { $set: { blockedUserIds: [blocked] } });
    const denied = await enquire().expect(403);
    assert.equal(denied.body.error.code, 'COMMUNICATION_BLOCKED');
    await UserModel.updateOne({ authId: blocker }, { $set: { blockedUserIds: [] } });
  }
  await UserModel.updateOne({ authId: 'owner' }, { $set: { accountStatus: 'suspended' } });
  await enquire().expect(409);
  await UserModel.updateOne({ authId: 'owner' }, { $set: { accountStatus: 'active' } });
  const thread = (await enquire().expect(200)).body.data;
  const stranger = headers('stranger');
  await request(app).get(`/api/v1/messages/threads/${thread.id}`).set(stranger).expect(404);
  await request(app).get(`/api/v1/messages/threads/${thread.id}/messages`).set(stranger).expect(404);
  await send(thread.id, stranger, 'Intrusion').expect(404);
  await UserModel.updateOne({ authId: 'owner' }, { $set: { blockedUserIds: ['renter'] } });
  await send(thread.id, renter, 'Blocked message').expect(403);
  assert.equal(await MessageModel.countDocuments(), 0);
});

test('legacy index upgrade is repeatable and preserves booking uniqueness, records and unrelated indexes', async () => {
  const legacy = await ThreadModel.create({ publicId: 'THR-LEGACY', bookingId: 'RH-BKG-2026-LEGACY',
    listingId: 'l-physical', listingTitle: 'Camera', listingType: 'physical',
    renterId: 'renter', ownerId: 'owner', participantIds: ['renter', 'owner'] });
  await ThreadModel.collection.createIndex({ bookingId: 1 }, { unique: true, name: 'bookingId_1' });
  await ThreadModel.collection.createIndex({ listingTitle: 1 }, { name: 'keep_listing_title' });
  await ensureThreadIndexes();
  await ensureThreadIndexes();
  const indexes = await ThreadModel.collection.indexes();
  assert.ok(!indexes.some(index => index.name === 'bookingId_1'));
  assert.ok(indexes.some(index => index.name === 'keep_listing_title'));
  assert.equal((await ThreadModel.findById(legacy._id)).bookingId, 'RH-BKG-2026-LEGACY');
  await assert.rejects(ThreadModel.create({ ...legacy.toObject(), _id: undefined, publicId: 'THR-DUPLICATE' }),
    error => error.code === 11000);
  await enquire().expect(200);
  await enquire('l-service').expect(200);
  const inbox = await request(app).get('/api/v1/messages/threads').set(renter).expect(200);
  assert.equal(inbox.body.data.length, 1);
  assert.equal(inbox.body.data[0].bookingCount, 1);
  assert.equal(inbox.body.data[0].threadIds.length, 3);
});
