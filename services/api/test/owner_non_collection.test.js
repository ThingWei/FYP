import test, { before, after, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import request from 'supertest';
import { MongoMemoryServer } from 'mongodb-memory-server';
import { connectDatabase, disconnectDatabase } from '../src/config/database.js';
import { app } from '../src/app.js';
import { BookingModel } from '../src/modules/booking/booking.model.js';
import { RentalModel } from '../src/modules/rental/rental.model.js';
import { UserModel } from '../src/modules/user/user.model.js';
import { PaymentModel } from '../src/modules/payment/payment.model.js';
import { DisputeModel } from '../src/modules/dispute/dispute.model.js';
import { NotificationModel } from '../src/modules/communication/notification.model.js';
import { LifecycleOperationModel } from '../src/operations/lifecycleJournal.js';
import { rentalService } from '../src/modules/rental/rental.service.js';
import { expireUncollectedRentals } from '../src/modules/rental/uncollectedExpiry.js';
import { blockchainAdapter } from '../src/integrations/blockchainAdapter.js';
import { disputeService } from '../src/modules/dispute/dispute.service.js';

let mongo, sequence = 0;
const owner = { authId: 'owner', roles: ['owner'] }, renter = { authId: 'renter', roles: ['renter'] };
const ownerHeaders = { 'x-user-id': 'owner', 'x-user-roles': 'owner' };
before(async () => { mongo = await MongoMemoryServer.create(); await connectDatabase(mongo.getUri()); });
after(async () => { await disconnectDatabase(); await mongo.stop(); });
beforeEach(async () => {
  await Promise.all([BookingModel, RentalModel, UserModel, PaymentModel, DisputeModel, NotificationModel, LifecycleOperationModel].map(model => model.deleteMany({})));
  await UserModel.create(['owner','renter','stranger'].map(authId => ({ authId, displayName: authId,
    email: `${authId}@example.test`, roles: ['owner','renter'],
    activeRole: authId === 'renter' ? 'renter' : 'owner', accountStatus: 'active' })));
});
async function fixture() {
  const id = `NC${++sequence}`;
  const booking = await BookingModel.create({ publicId: `RH-BKG-2026-${id}`, listingId: `item-${id}`,
    listingTitle: 'Camera', listingType: 'physical', renterId: 'renter', renterName: 'Renter', ownerId: 'owner',
    startDate: new Date('2026-11-09'), endDate: new Date('2026-11-12'), fulfilmentMethod: 'pickup',
    status: 'approved', paymentStatus: 'authorized', pricing: { baseAmount: 100, securityDeposit: 50, total: 150 } });
  const rental = await RentalModel.create({ publicId: `RH-RNT-2026-${id}`, bookingId: booking.publicId,
    listingId: booking.listingId, listingType: 'physical', category: 'Devices', renterId: 'renter', ownerId: 'owner',
    startDate: booking.startDate, endDate: booking.endDate, status: 'scheduled',
    handover: { version: 2, handoverId: randomUUID(), receiptStatus: 'pending', condition: 'Good',
      notes: 'Existing mark', evidence: ['upload://saved-photo'], recordedAt: new Date('2026-11-09T02:00:00Z') } });
  const payment = await PaymentModel.create({ publicId: `TXN-${id}`, bookingId: booking.publicId,
    payerId: 'renter', payeeId: 'owner', type: 'authorization', status: 'authorized', amount: 150,
    method: 'card', currency: 'MYR', simulated: true, idempotencyKey: id, gatewayReference: `fixture:${id}` });
  const input = { handoverId: rental.handover.handoverId, confirmedNotHandedOver: true };
  return { rental, booking, payment, input, url: `/api/v1/rentals/${rental.publicId}/handover/not-completed` };
}
async function unchanged(row) {
  assert.equal((await RentalModel.findById(row.rental._id)).status, 'scheduled');
  assert.equal((await BookingModel.findById(row.booking._id)).status, 'approved');
  assert.equal(await NotificationModel.countDocuments({ type: 'rental_not_collected' }), 0);
  assert.equal(await PaymentModel.countDocuments({ type: { $in: ['refund','owner_settlement','deposit_release'] } }), 0);
}

test('Owner explicitly expires both records and releases one hold while preserving submitted evidence', async () => {
  const row = await fixture(), savedHandover = row.rental.handover.toObject();
  const result = await request(app).post(row.url).set(ownerHeaders).send(row.input).expect(200);
  assert.equal(result.body.data.status, 'expired');
  const saved = await RentalModel.findById(row.rental._id), booking = await BookingModel.findById(row.booking._id);
  assert.deepEqual(saved.handover.toObject(), savedHandover);
  assert.equal(saved.nonCollectionConfirmation.confirmedBy, 'owner');
  assert.equal(saved.nonCollectionConfirmation.handoverId, row.input.handoverId);
  assert.ok(saved.nonCollectionConfirmation.confirmedAt);
  assert.equal(booking.status, 'expired'); assert.equal(booking.paymentStatus, 'voided');
  assert.equal((await PaymentModel.findById(row.payment._id)).status, 'voided');
  assert.equal(await PaymentModel.countDocuments(), 1);
  assert.equal(await NotificationModel.countDocuments({ type: 'rental_not_collected' }), 2);
  assert.equal(saved.endDate.toISOString(), row.rental.endDate.toISOString());
  await request(app).post(row.url).set(ownerHeaders).send(row.input).expect(200);
  assert.equal(await NotificationModel.countDocuments({ type: 'rental_not_collected' }), 2);
  await assert.rejects(rentalService.acknowledgeHandover(saved.publicId, row.input, renter), e => e.code === 'INVALID_RENTAL_STATE');
});

test('API enforces role, ownership, explicit boolean and current handover identifier', async () => {
  const row = await fixture();
  await request(app).post(row.url).set({ 'x-user-id': 'renter', 'x-user-roles': 'renter' }).send(row.input).expect(404);
  await UserModel.create({ authId: 'nc-admin', displayName: 'Admin', email: 'admin@example.test', roles: ['admin'], activeRole: 'admin' });
  await request(app).post(row.url).set({ 'x-user-id': 'nc-admin', 'x-user-roles': 'admin' }).send(row.input).expect(403);
  await request(app).post(row.url).set({ ...ownerHeaders, 'x-user-id': 'stranger' }).send(row.input).expect(404);
  for (const confirmedNotHandedOver of [undefined, false, 'true']) {
    await request(app).post(row.url).set(ownerHeaders).send({ ...row.input, confirmedNotHandedOver }).expect(422);
  }
  await request(app).post(row.url).set(ownerHeaders).send({ ...row.input, handoverId: randomUUID() }).expect(409);
  await unchanged(row);
  assert.equal((await PaymentModel.findById(row.payment._id)).status, 'authorized');
});

test('Owner cannot expire on the pickup day; exact Malaysian midnight enables confirmation', async t => {
  t.mock.timers.enable({ apis: ['Date'], now: new Date('2026-11-09T15:59:59.999Z') });
  try {
    const row = await fixture();
    await assert.rejects(rentalService.confirmNotCollected(row.rental.publicId, row.input, owner), e => e.code === 'PICKUP_DAY_NOT_ENDED');
    await unchanged(row);
    t.mock.timers.setTime(new Date('2026-11-09T16:00:00Z').getTime());
    assert.equal((await rentalService.confirmNotCollected(row.rental.publicId, row.input, owner)).status, 'expired');
  } finally { t.mock.timers.reset(); }
});

test('submitted handovers still require Owner action; end-date review can later be closed by their confirmation', async () => {
  const row = await fixture();
  assert.equal((await expireUncollectedRentals({ now: new Date('2026-11-10') })).expired, 0);
  await expireUncollectedRentals({ now: new Date('2026-11-13') });
  const reviewed = await RentalModel.findById(row.rental._id);
  assert.ok(reviewed.handover.reviewNeededAt);
  assert.equal((await rentalService.confirmNotCollected(row.rental.publicId, row.input, owner)).status, 'expired');
  assert.deepEqual((await RentalModel.findById(row.rental._id)).handover.toObject(), reviewed.handover.toObject());
});

test('processing, acknowledged, service, active, completed, disputed and returned records cannot expire', async () => {
  for (const change of [
    { 'handover.receiptStatus': 'processing' }, { 'handover.receiptStatus': 'acknowledged' },
    { listingType: 'service' }, { status: 'active' }, { status: 'completed' }, { status: 'disputed' },
    { 'returnSubmission.recordedAt': new Date() },
  ]) {
    const row = await fixture();
    await RentalModel.updateOne({ _id: row.rental._id }, { $set: change });
    await assert.rejects(rentalService.confirmNotCollected(row.rental.publicId, row.input, owner));
    assert.equal((await PaymentModel.findById(row.payment._id)).status, 'authorized');
    assert.equal(await NotificationModel.countDocuments({ type: 'rental_not_collected' }), 0);
  }
});

test('missing, wrong-payer, wrong-payee, wrong-amount, wrong-currency and captured payments require review', async () => {
  for (const change of ['missing', { payerId: 'stranger' }, { payeeId: 'stranger' }, { amount: 999 }, { currency: 'USD' }, 'capture', 'booking-unpaid']) {
    const row = await fixture();
    if (change === 'missing') await PaymentModel.deleteOne({ _id: row.payment._id });
    else if (change === 'capture') await PaymentModel.create({ publicId: `CAP-${sequence}`, bookingId: row.booking.publicId,
      type: 'capture', payerId: 'renter', payeeId: 'owner', amount: 150, method: 'card', status: 'succeeded', idempotencyKey: `cap-${sequence}`, gatewayReference: `capture:${sequence}` });
    else if (change === 'booking-unpaid') await BookingModel.updateOne({ _id: row.booking._id }, { $set: { paymentStatus: 'unpaid' } });
    else await PaymentModel.collection.updateOne({ _id: row.payment._id }, { $set: change });
    await assert.rejects(rentalService.confirmNotCollected(row.rental.publicId, row.input, owner));
    await unchanged(row);
  }
});

test('existing cases including dismissed cases are not bypassed through non-collection', async () => {
  for (const status of ['open', 'under_review', 'dismissed']) {
    const row = await fixture();
    await DisputeModel.collection.insertOne({ publicId: `D-${sequence}`, rentalId: row.rental.publicId, status });
    await assert.rejects(rentalService.confirmNotCollected(row.rental.publicId, row.input, owner), e => e.code === 'NON_COLLECTION_REVIEW_REQUIRED');
    await unchanged(row);
  }
});

test('concurrent Owner retries and scheduler create a single expiry and notification pair', async t => {
  const row = await fixture();
  let cancellations = 0;
  t.mock.method(blockchainAdapter, 'cancel', async () => { cancellations++; return { status: 'unavailable' }; });
  const results = await Promise.all([
    rentalService.confirmNotCollected(row.rental.publicId, row.input, owner),
    rentalService.confirmNotCollected(row.rental.publicId, row.input, owner),
    expireUncollectedRentals(),
  ]);
  assert.equal(results[0].status, 'expired'); assert.equal(results[1].status, 'expired');
  assert.equal(cancellations, 1);
  assert.equal(await NotificationModel.countDocuments({ type: 'rental_not_collected' }), 2);
  assert.equal(await PaymentModel.countDocuments({ status: 'voided' }), 1);
});

test('interrupted expiry recovers on retry without another cancellation or financial change', async t => {
  const row = await fixture();
  let cancellations = 0;
  t.mock.method(blockchainAdapter, 'cancel', async () => { cancellations++; return { status: 'unavailable' }; });
  const update = RentalModel.updateOne;
  t.mock.method(RentalModel, 'updateOne', () => { throw new Error('Controlled interrupted expiry'); });
  await assert.rejects(rentalService.confirmNotCollected(row.rental.publicId, row.input, owner), /Controlled interrupted/);
  RentalModel.updateOne = update;
  const saved = await rentalService.confirmNotCollected(row.rental.publicId, row.input, owner);
  assert.equal(saved.status, 'expired'); assert.equal(cancellations, 1);
  assert.equal(await PaymentModel.countDocuments({ status: 'voided' }), 1);
  assert.equal(await NotificationModel.countDocuments({ type: 'rental_not_collected' }), 2);
});

test('receipt acknowledgement racing non-collection has one valid outcome and no capture after expiry', async t => {
  t.mock.timers.enable({ apis: ['Date'], now: new Date('2026-11-10T02:00:00Z') });
  try {
    const row = await fixture();
    const results = await Promise.allSettled([
      rentalService.acknowledgeHandover(row.rental.publicId, { handoverId: row.input.handoverId }, renter),
      rentalService.confirmNotCollected(row.rental.publicId, row.input, owner),
    ]);
    assert.equal(results.filter(result => result.status === 'fulfilled').length, 1);
    const rental = await RentalModel.findById(row.rental._id);
    const captures = await PaymentModel.countDocuments({ type: 'capture', status: 'succeeded' });
    assert.ok(['active','expired'].includes(rental.status));
    assert.equal(captures, rental.status === 'active' ? 1 : 0);
    assert.equal(await PaymentModel.countDocuments({ status: 'voided' }), rental.status === 'expired' ? 1 : 0);
  } finally { t.mock.timers.reset(); }
});

test('dispute creation racing Owner expiry cannot produce a disputed expired rental or release a disputed hold', async () => {
  const row = await fixture();
  const results = await Promise.allSettled([
    disputeService.create({ rentalId: row.rental.publicId, category: 'other', summary: 'Handover disagreement',
      description: 'The participants disagree about whether the item was handed over.', evidence: [] }, renter),
    rentalService.confirmNotCollected(row.rental.publicId, row.input, owner),
  ]);
  assert.equal(results.filter(result => result.status === 'fulfilled').length, 1);
  const saved = await RentalModel.findById(row.rental._id);
  assert.ok(['expired','disputed'].includes(saved.status));
  assert.equal(await DisputeModel.countDocuments({ rentalId: saved.publicId }), saved.status === 'disputed' ? 1 : 0);
  assert.equal((await PaymentModel.findById(row.payment._id)).status, saved.status === 'disputed' ? 'authorized' : 'voided');
});
