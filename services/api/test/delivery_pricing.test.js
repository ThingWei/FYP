import test,{before,beforeEach,after} from 'node:test';
import assert from 'node:assert/strict';
import request from 'supertest';
import {MongoMemoryServer} from 'mongodb-memory-server';
import {app} from '../src/app.js';
import {connectDatabase,disconnectDatabase} from '../src/config/database.js';
import {ListingModel} from '../src/modules/listing/listing.model.js';
import {UserModel} from '../src/modules/user/user.model.js';
import {BookingModel} from '../src/modules/booking/booking.model.js';
import {PaymentModel} from '../src/modules/payment/payment.model.js';
import {DeliveryQuoteModel} from '../src/modules/booking/deliveryQuote.service.js';
import {routingAdapter,createRoutingAdapter} from '../src/integrations/routingAdapter.js';
import {deliveryAmount} from '../src/modules/booking/deliveryPolicy.js';
import {AppError} from '../src/core/errors.js';
import {currentAgreementTerms} from '../src/modules/booking/agreementTerms.js';
import {physicalRentalDate} from '../src/core/calendarDate.js';

let mongo,routeCalls;
const original=routingAdapter.route;
const headers=id=>({'x-user-id':id,'x-user-roles':'renter,owner'});
const destination={displayAddress:'Confirmed destination',coordinates:{latitude:3.19,longitude:101.75}};
const config={mode:'distance',baseFee:5,perKm:1.5,maxDistanceKm:20,scope:'dropoff_only'};
before(async()=>{mongo=await MongoMemoryServer.create();await connectDatabase(mongo.getUri());});
beforeEach(async()=>{
  await Promise.all([ListingModel,UserModel,BookingModel,PaymentModel,DeliveryQuoteModel].map(model=>model.deleteMany({})));
  await UserModel.create(['owner','renter','other'].map(authId=>({authId,email:`${authId}@example.test`,displayName:authId,
    roles:['renter','owner'],activeRole:'renter',verification:{documentType:'mykad',status:'approved',documents:[{documentType:'mykad',status:'approved'}]}})));
  await ListingModel.create({publicId:'l-delivery',title:'Camera',ownerId:'owner',ownerName:'Owner',listingType:'physical',category:'Devices',
    dailyPrice:10,condition:'Good',securityDeposit:5,fulfilmentMethods:['pickup','owner_delivery'],deliveryPricing:config,
    location:'PRIVATE PICKUP',coordinates:{latitude:3.14,longitude:101.71},status:'active'});
  routeCalls=0;routingAdapter.route=async(origin,to)=>{routeCalls++;assert.deepEqual(origin,{latitude:3.14,longitude:101.71});assert.deepEqual(to,destination.coordinates);
    return{distanceMeters:8000,durationSeconds:600,provider:'OSRM',checkedAt:new Date().toISOString()};};
});
after(async()=>{routingAdapter.route=original;await disconnectDatabase();await mongo.stop();});
const quote=(extra={},user='renter')=>request(app).post('/api/v1/bookings/delivery-quote').set(headers(user)).send({listingId:'l-delivery',deliveryLocation:destination,...extra});
function bookInput(extra={}){const start=physicalRentalDate(new Date(Date.now()+14*86400000));return{listingId:'l-delivery',idempotencyKey:'delivery-booking-key',
  startDate:start.toISOString(),endDate:new Date(+start+2*86400000).toISOString(),pickupTime:'09:00',returnTime:'18:00',
  fulfilmentMethod:'owner_delivery',deliveryLocation:destination,agreementAccepted:true,agreementVersion:currentAgreementTerms('physical').version,...extra};}
const book=(extra={},user='renter')=>request(app).post('/api/v1/bookings').set(headers(user)).send(bookInput(extra));

test('road delivery quote, saved booking, payment and history use the same immutable amount',async()=>{
  const q=await quote().expect(200);assert.equal(q.body.data.total,17);assert.equal(q.body.data.distanceCharge,12);
  assert.equal(q.body.data.distanceKm,8);assert.equal(q.body.data.scope,'dropoff_only');
  assert.ok(!JSON.stringify(q.body).includes('PRIVATE PICKUP'));assert.ok(!JSON.stringify(q.body).includes('101.71'));
  const b=await book({deliveryQuoteId:q.body.data.quoteId}).expect(201),id=b.body.data.id;
  assert.equal(b.body.data.pricing.deliveryFee,17);assert.equal(b.body.data.pricing.total,52);
  assert.equal(b.body.data.deliveryPricingSnapshot.distanceMeters,8000);
  await ListingModel.updateOne({publicId:'l-delivery'},{$set:{'deliveryPricing.baseFee':50}});
  const pay=await request(app).post('/api/v1/payments/authorizations').set(headers('renter')).send({bookingId:id,method:'card',simulationOutcome:'success',idempotencyKey:'delivery-payment-key'}).expect(201);
  assert.equal(pay.body.data.amount,52);
  const history=await request(app).get(`/api/v1/bookings/${id}`).set(headers('renter')).expect(200);
  assert.equal(history.body.data.pricing.deliveryFee,17);assert.equal(history.body.data.deliveryPricingSnapshot.baseFee,5);
  assert.equal(routeCalls,1);
});

test('pickup is free and never calls routing or creates a delivery quote',async()=>{
  const b=await book({fulfilmentMethod:'pickup',deliveryLocation:undefined}).expect(201);
  assert.equal(b.body.data.pricing.deliveryFee,0);assert.equal(b.body.data.pricing.total,35);
  assert.equal(routeCalls,0);assert.equal(await DeliveryQuoteModel.countDocuments(),0);
});

test('legacy fixed fees remain fixed and compatible without a quote',async()=>{
  await ListingModel.updateOne({publicId:'l-delivery'},{$unset:{deliveryPricing:1},$set:{deliveryFee:12}});
  const q=await quote().expect(200);assert.equal(q.body.data.mode,'fixed');assert.equal(q.body.data.total,12);
  const b=await book().expect(201);assert.equal(b.body.data.pricing.total,47);assert.equal(b.body.data.deliveryPricingSnapshot.scope,'legacy_unspecified');
  assert.equal(routeCalls,0);
});

test('Owner can explicitly convert distance pricing to fixed or disable delivery',async()=>{
  await request(app).patch('/api/v1/listings/l-delivery').set(headers('owner'))
    .send({deliveryPricing:null,deliveryFee:9}).expect(200);
  let saved=await ListingModel.findOne({publicId:'l-delivery'});
  assert.equal(saved.deliveryPricing,null);assert.equal(saved.deliveryFee,9);
  await ListingModel.updateOne({publicId:'l-delivery'},{$set:{status:'active'}});
  assert.equal((await quote().expect(200)).body.data.total,9);assert.equal(routeCalls,0);
  await request(app).patch('/api/v1/listings/l-delivery').set(headers('owner'))
    .send({fulfilmentMethods:['pickup'],deliveryFee:0,deliveryPricing:null}).expect(200);
  saved=await ListingModel.findOne({publicId:'l-delivery'});
  assert.deepEqual([...saved.fulfilmentMethods],['pickup']);
  await ListingModel.updateOne({publicId:'l-delivery'},{$set:{status:'active'}});
  await quote().expect(409);
});

for(const variant of ['expired','foreign','address','rates','origin','missing'])test(`quote cannot be reused with ${variant} context`,async()=>{
  const q=await quote().expect(200);let extra={deliveryQuoteId:q.body.data.quoteId},user='renter';
  if(variant==='expired')await DeliveryQuoteModel.updateOne({_id:q.body.data.quoteId},{$set:{expiresAt:new Date(0)}});
  if(variant==='foreign')user='other';
  if(variant==='address')extra.deliveryLocation={...destination,coordinates:{latitude:3.2,longitude:101.76}};
  if(variant==='rates')await ListingModel.updateOne({publicId:'l-delivery'},{$set:{'deliveryPricing.perKm':2}});
  if(variant==='origin')await ListingModel.updateOne({publicId:'l-delivery'},{$set:{'coordinates.latitude':3.15}});
  if(variant==='missing')extra={};
  const result=await book(extra,user).expect(409);assert.equal(result.body.error.code,'DELIVERY_QUOTE_CHANGED');
  assert.equal(await BookingModel.countDocuments(),0);assert.equal(await PaymentModel.countDocuments(),0);
});

test('range boundary uses road metres; missing routes, pins and forged fees cannot create bookings',async()=>{
  routingAdapter.route=async()=>({distanceMeters:20000,durationSeconds:900});
  assert.equal((await quote().expect(200)).body.data.total,35);
  routingAdapter.route=async()=>({distanceMeters:20000.1,durationSeconds:900});
  assert.equal((await quote().expect(409)).body.error.code,'DELIVERY_OUT_OF_RANGE');
  routingAdapter.route=async()=>{throw new AppError('No route',422,'DELIVERY_ROUTE_UNAVAILABLE');};
  await quote().expect(422);
  await quote({deliveryLocation:{displayAddress:'Unconfirmed'}}).expect(422);
  await quote({origin:{latitude:0,longitude:0}}).expect(422);
  await book({deliveryFee:0.01}).expect(422);
  await ListingModel.updateOne({publicId:'l-delivery'},{$unset:{coordinates:1}});
  assert.equal((await quote().expect(409)).body.error.code,'DELIVERY_PICKUP_UNAVAILABLE');
  assert.equal(await BookingModel.countDocuments(),0);
});

test('money uses cents and raw route distance, not the rounded displayed kilometre',()=>{
  assert.equal(deliveryAmount({...config,perKm:0.01},999).total,5.01);
  assert.equal(deliveryAmount(config,8050).total,17.08);
  assert.throws(()=>deliveryAmount(config,Infinity));
  for(const invalid of [{baseFee:-1},{perKm:1.234},{maxDistanceKm:0},{maxDistanceKm:1001},{scope:'round_trip'},{baseFee:'5'}]){
    assert.throws(()=>deliveryAmount({...config,...invalid},8000));
  }
});

test('services and blocked counterpart quotes are rejected before road lookup',async()=>{
  await UserModel.updateOne({authId:'owner'},{$set:{blockedUserIds:['renter']}});
  await quote().expect(409);assert.equal(routeCalls,0);
  await UserModel.updateOne({authId:'owner'},{$set:{blockedUserIds:[]}});
  await ListingModel.create({publicId:'l-service',title:'Tutoring',ownerId:'owner',ownerName:'Owner',listingType:'service',category:'Services',
    priceUnit:'session',dailyPrice:20,location:'Online',serviceDetails:{packageName:'Session',durationMinutes:60,venueMode:'online'},status:'active'});
  await quote({listingId:'l-service'}).expect(409);assert.equal(routeCalls,0);
});

test('OSRM adapter preserves direction, bounds requests, coalesces cache and does not invent routes',async()=>{
  let calls=0,options;
  const adapter=createRoutingAdapter({config:{routingMode:'osrm',osrmBaseUrl:'https://route.example.test/routed-car'},gate:async(_key,action)=>action(),
    request:async input=>{calls++;options=input;return{data:{code:'Ok',routes:[{distance:8000,duration:600}],waypoints:[{distance:2},{distance:3}]}};}});
  const a={latitude:3.14,longitude:101.71},b=destination.coordinates;
  const results=await Promise.all([adapter.route(a,b),adapter.route(a,b)]);assert.equal(calls,1);assert.equal(results[0].distanceMeters,8000);
  assert.ok(options.url.includes('101.71,3.14;101.75,3.19'));assert.equal(options.timeout,8000);assert.equal(options.params.overview,'false');
  await adapter.route(b,a);assert.equal(calls,2);
  const fail=createRoutingAdapter({config:{routingMode:'osrm',osrmBaseUrl:'https://route.example.test'},gate:async(_key,action)=>action(),request:async()=>{throw Error('PRIVATE provider URL');}});
  await assert.rejects(fail.route(a,b),error=>error.code==='DELIVERY_ROUTING_UNAVAILABLE'&&!error.message.includes('PRIVATE'));
  const disabled=createRoutingAdapter({config:{routingMode:'disabled'},request:async()=>{throw Error('Must not call');}});
  await assert.rejects(disabled.route(a,b),error=>error.code==='DELIVERY_ROUTING_UNAVAILABLE');
  const noRoute=createRoutingAdapter({config:{routingMode:'osrm',osrmBaseUrl:'https://route.example.test'},gate:async(_key,action)=>action(),
    request:async()=>({data:{code:'NoRoute',routes:[],waypoints:[]}})});
  await assert.rejects(noRoute.route(a,b),error=>error.code==='DELIVERY_ROUTE_UNAVAILABLE');
});

test('two API instances share a bounded provider request slot without external traffic',async()=>{
  const starts=[],config={routingMode:'osrm',osrmBaseUrl:'https://shared-route.example.test'};
  const request=async()=>{starts.push(Date.now());return{data:{code:'Ok',routes:[{distance:8000,duration:600}],waypoints:[{distance:2},{distance:3}]}};};
  const a=createRoutingAdapter({config,request}),b=createRoutingAdapter({config:{...config,osrmBaseUrl:`${config.osrmBaseUrl}/`},request});
  await Promise.all([a.route({latitude:3.14,longitude:101.71},destination.coordinates),b.route({latitude:3.14,longitude:101.71},destination.coordinates)]);
  assert.equal(starts.length,2);assert.ok(starts[1]-starts[0]>=1000);
});
