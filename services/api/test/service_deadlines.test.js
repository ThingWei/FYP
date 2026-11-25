import test, { before, beforeEach, after } from 'node:test';
import assert from 'node:assert/strict';
import request from 'supertest';
import { MongoMemoryServer } from 'mongodb-memory-server';
import { connectDatabase, disconnectDatabase } from '../src/config/database.js';
import { app } from '../src/app.js';
import { env } from '../src/config/env.js';
import { BookingModel } from '../src/modules/booking/booking.model.js';
import { RentalModel } from '../src/modules/rental/rental.model.js';
import { UserModel } from '../src/modules/user/user.model.js';
import { DisputeModel } from '../src/modules/dispute/dispute.model.js';
import { NotificationModel } from '../src/modules/communication/notification.model.js';
import { PaymentModel } from '../src/modules/payment/payment.model.js';
import { OverdueDeliveryModel as Delivery } from '../src/modules/rental/overdueDelivery.model.js';
import { LifecycleOperationModel } from '../src/operations/lifecycleJournal.js';
import { currentAgreementTerms } from '../src/modules/booking/agreementTerms.js';
import { physicalRentalReturnDeadline } from '../src/core/calendarDate.js';
import { overdueSummary, overdueCandidateFilter } from '../src/modules/rental/overduePolicy.js';
import { runOverdueReminders } from '../src/modules/rental/overdueReminders.js';
import { assertNoOverdueReturn } from '../src/modules/rental/overdueEligibility.js';
import { rentalRepository } from '../src/modules/rental/rental.repository.js';
import { availableDisputeCategories } from '../src/modules/dispute/disputeCategoryPolicy.js';
import { disputeService } from '../src/modules/dispute/dispute.service.js';
import { runReturnDeadlineJobs } from '../src/operations/lifecycleJobs.js';
import { ServiceAgreementProofModel as Proof, queueServiceAgreementProof, runServiceAgreementProofJobs,
  serviceAgreementProofView } from '../src/modules/booking/serviceAgreementProof.js';
import { serviceProofAdapter } from '../src/integrations/serviceProofAdapter.js';

let mongo, seq = 0;
const headers = id => ({ 'x-user-id': id, 'x-user-roles': id === 'admin' ? 'admin' : 'renter,owner' });
const now = new Date('2026-11-25T15:00:00Z'); // 11 pm, same return calendar day.
const models = [BookingModel,RentalModel,UserModel,DisputeModel,PaymentModel,NotificationModel,Delivery,Proof,LifecycleOperationModel];
before(async () => { mongo=await MongoMemoryServer.create(); await connectDatabase(mongo.getUri()); await Delivery.init(); });
beforeEach(async () => {
  await Promise.all(models.map(model => model.deleteMany({})));
  await UserModel.create(['owner','renter','stranger','admin'].map(authId=>({ authId, displayName: authId,
    email: `${authId}@example.test`, roles: authId==='admin'?['admin']:['renter','owner'],
    activeRole: authId==='admin'?'admin':'renter', accountStatus:'active', settings:{emailNotifications:true} })));
});
after(async()=>{await disconnectDatabase();await mongo.stop();});
async function fixture(service=false, options={}) {
  const id=`SD${++seq}`, terms=currentAgreementTerms(service?'service':'physical');
  const booking=await BookingModel.create({ publicId:`RH-BKG-2026-${id}`, listingId:`item-${id}`,
    listingTitle:'Private booked item',listingType:service?'service':'physical',renterId:'renter',renterName:'Renter',ownerId:'owner',
    startDate:new Date(service?'2026-11-25T15:00:00Z':'2026-11-25'),endDate:new Date(service?'2026-11-25T17:00:00Z':'2026-11-25'),
    ...(service?{serviceVenue:'PRIVATE ADDRESS'}:{fulfilmentMethod:'pickup',returnTime:'23:00'}), status:'active',paymentStatus:'captured',
    pricing:{baseAmount:100,securityDeposit:service?0:50,total:service?100:150},
    agreement:{version:terms.version,termsHash:terms.termsHash,acceptedAt:new Date('2026-11-24T01:00:00Z')},decidedAt:new Date('2026-11-24T02:00:00Z') });
  const rental=await RentalModel.create({publicId:`RH-RNT-2026-${id}`,bookingId:booking.publicId,listingId:booking.listingId,
    listingType:booking.listingType,ownerId:'owner',renterId:'renter',startDate:booking.startDate,endDate:booking.endDate,
    status:'active',...(!service&&{returnTime:'23:00'}),...options});
  return {booking,rental};
}

test('service dispute categories are participant-specific and forged Owner reasons are rejected without side effects',async()=>{
  const {rental}=await fixture(true);
  assert.deepEqual(availableDisputeCategories(rental,'owner'),['cancellation','communication','other']);
  for(const category of ['service_quality','non_delivery','scope_mismatch']) {
    assert.ok(availableDisputeCategories(rental,'renter').includes(category));
    await assert.rejects(disputeService.create({rentalId:rental.publicId,category,summary:'Service complaint',
      description:'Enough information for this complaint.',evidence:[],raisedByRole:'renter'}, {authId:'owner',roles:['owner','renter']}),e=>e.code==='DISPUTE_CATEGORY_UNAVAILABLE');
  }
  assert.equal(await DisputeModel.countDocuments(),0);assert.equal(await NotificationModel.countDocuments(),0);
});

test('return appointment boundary, grace, missing/invalid fallback, leap days and receipt state',()=>{
  const row={listingType:'physical',status:'active',endDate:new Date('2026-11-25'),returnTime:'23:00'};
  assert.equal(physicalRentalReturnDeadline(row.endDate,row.returnTime).toISOString(),now.toISOString());
  assert.equal(overdueSummary(row,new Date(+now-1),0).isOverdue,false);
  assert.equal(overdueSummary(row,now,0).isOverdue,true);
  assert.equal(overdueSummary(row,now,1).isOverdue,false);
  assert.equal(overdueSummary(row,new Date(+now+3600000),1).isOverdue,true);
  assert.equal(overdueSummary(row,new Date(+now+86400000),0).needsAttention,true);
  for(const returnTime of [undefined,'invalid','24:99']) assert.equal(physicalRentalReturnDeadline(row.endDate,returnTime).toISOString(),'2026-11-25T16:00:00.000Z');
  assert.equal(physicalRentalReturnDeadline('2028-02-29','00:00').toISOString(),'2028-02-28T16:00:00.000Z');
  assert.equal(overdueSummary({...row,handover:{version:2,receiptStatus:'pending'}},now,0).isOverdue,false);
});

test('same-day queries, Owner totals, restrictions, status jobs and emails use the same appointment deadline',async t=>{
  t.mock.timers.enable({ apis: ['Date'], now });
  const {rental}=await fixture();
  assert.equal(await RentalModel.countDocuments(overdueCandidateFilter(new Date(+now-1),0)),0);
  assert.equal(await RentalModel.countDocuments(overdueCandidateFilter(now,0)),1);
  await assert.rejects(assertNoOverdueReturn('renter',now),e=>e.code==='OVERDUE_RETURN_REQUIRED');
  const originalMode=env.emailMode;env.emailMode='smtp';
  const sent=[];
  try {
    await runOverdueReminders({now,sendEmail:async input=>{sent.push(input);return{accepted:[input.email]};}});
    assert.equal(sent.length,2);assert.ok(sent.every(email=>email.returnDate.includes('23:00')));
    await runOverdueReminders({now,sendEmail:async()=>{throw Error('Duplicate email');}});
    assert.equal(await Delivery.countDocuments({status:'sent',channel:'email'}),2);
    const jobs=await Promise.all([runReturnDeadlineJobs({now}),runReturnDeadlineJobs({now})]);
    assert.equal(jobs.filter(job=>job.skipped).length,1);
    assert.equal((await RentalModel.findById(rental._id)).status,'overdue');
    assert.equal(await rentalRepository.countOverdue('owner'),1);
    const [orders,total]=await rentalRepository.listFor({field:'ownerId',identityId:'owner',page:1,limit:20,attention:'overdue'});
    assert.equal(total,1);assert.equal(orders[0].publicId,rental.publicId);
    assert.equal(await PaymentModel.countDocuments(),0);
    await RentalModel.updateOne({_id:rental._id},{$set:{'returnSubmission.recordedAt':now}});
    await assertNoOverdueReturn('renter',now);
    assert.equal(await RentalModel.countDocuments(overdueCandidateFilter(now,0)),0);
  } finally {env.emailMode=originalMode;}
});

test('Mongo deadline filtering matches fallback, grace and unstarted handover boundaries',async()=>{
  for(const returnTime of [undefined,'invalid','24:00','23:00','00:00']) {
    const {rental}=await fixture();
    // Simulate old/imported invalid values without weakening current validation.
    if (returnTime === undefined) await RentalModel.collection.updateOne({_id:rental._id},{$unset:{returnTime:1}});
    else await RentalModel.collection.updateOne({_id:rental._id},{$set:{returnTime}});
    const deadline=physicalRentalReturnDeadline(rental.endDate,returnTime);
    for(const grace of [0,1]) {
      const cutoff=new Date(+deadline+grace*3600000);
      for(const offset of [-1,0,1]) {
        assert.equal(await RentalModel.countDocuments({...overdueCandidateFilter(new Date(+cutoff+offset),grace),_id:rental._id}),offset>=0?1:0);
      }
    }
    await RentalModel.updateOne({_id:rental._id},{$set:{'handover.version':2,'handover.receiptStatus':'pending'}});
    assert.equal(await RentalModel.countDocuments({...overdueCandidateFilter(new Date(+deadline+86400000),0),_id:rental._id}),0);
  }
});

test('legacy completed/uncertain reminder stages are not resent after switching to return appointments',async()=>{
  const {rental}=await fixture();const legacy=new Date('2026-11-25T16:00:00Z');
  for(const userId of ['owner','renter']) await Delivery.create({key:`old-${userId}`,rentalId:rental.publicId,
    userId,role:userId,stage:'initial',channel:'email',deadline:legacy,status:userId==='owner'?'sent':'uncertain',nextAttemptAt:now});
  let sends=0;const mode=env.emailMode;env.emailMode='smtp';
  try {await runOverdueReminders({now:new Date('2026-11-25T17:00:00Z'),sendEmail:async()=>{sends++;return{};}});assert.equal(sends,0);}
  finally {env.emailMode=mode;}
});

test('service proof is participant/admin restricted, freezes the agreed snapshot and exposes no private fields',async t=>{
  const {booking}=await fixture(true), url=`/api/v1/bookings/${booking.publicId}/agreement/proof`;
  await request(app).post(url).set(headers('stranger')).expect(404);
  const before=await PaymentModel.countDocuments();
  await request(app).post(url).set(headers('renter')).expect(200);
  await request(app).post(url).set(headers('owner')).expect(200);
  await request(app).post(url).set(headers('admin')).expect(200);
  assert.equal(await Proof.countDocuments(),1);assert.equal(await PaymentModel.countDocuments(),before);
  const row=await Proof.findById(booking.publicId).select('+snapshot').lean();
  assert.equal(row.snapshot.ownerApprovedAt,booking.decidedAt.toISOString());
  const mode=env.blockchainMode;env.blockchainMode='ganache';
  let writes=0;t.mock.method(serviceProofAdapter,'record',async({proofKey,digest})=>{writes++;assert.equal(proofKey,row.proofKey);assert.equal(digest,row.digest);
    return{contractAddress:`0x${'1'.repeat(40)}`,lastTransactionHash:`0x${'2'.repeat(64)}`,network:'Local blockchain',recordedAt:now,recordedState:'agreement_recorded'};});
  t.mock.method(serviceProofAdapter,'verify',async({proof})=>proof);
  try {
    await runServiceAgreementProofJobs();await runServiceAgreementProofJobs();assert.equal(writes,1);
    const response=await request(app).get(`/api/v1/bookings/${booking.publicId}/agreement`).set(headers('renter')).expect(200);
    assert.equal(response.body.data.record.status,'saved');assert.equal(response.body.data.record.proof.digest,row.digest);
    assert.ok(!JSON.stringify(response.body.data.record).includes('PRIVATE ADDRESS'));
    assert.equal(response.body.data.record.snapshot,undefined);
    await BookingModel.updateOne({_id:booking._id},{$set:{listingTitle:'Changed snapshot'}});
    assert.equal((await serviceAgreementProofView(await BookingModel.findById(booking._id))).proofState,'changed');
  } finally {env.blockchainMode=mode;}
});

test('proof failure is retryable without altering booking/payment; incomplete approval is not invented',async t=>{
  const {booking}=await fixture(true);await queueServiceAgreementProof(booking.publicId);
  const mode=env.blockchainMode;env.blockchainMode='ganache';
  t.mock.method(serviceProofAdapter,'record',async()=>{throw Error('PRIVATE provider error');});
  try {await runServiceAgreementProofJobs();assert.equal((await Proof.findById(booking.publicId)).status,'retry');
    assert.equal((await BookingModel.findById(booking._id)).status,'active');assert.equal(await PaymentModel.countDocuments(),0);
    const view=await serviceAgreementProofView(booking);assert.equal(view.proofState,'retry');assert.ok(!JSON.stringify(view).includes('PRIVATE'));
  }finally{env.blockchainMode=mode;}
  await BookingModel.updateOne({_id:booking._id},{$unset:{decidedAt:1}});
  await assert.rejects(queueServiceAgreementProof(booking.publicId),e=>e.code==='SERVICE_PROOF_NOT_ELIGIBLE');
});
