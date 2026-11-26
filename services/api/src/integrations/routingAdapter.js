import { createHash } from 'node:crypto';
import mongoose from 'mongoose';
import axios from 'axios';
import { env } from '../config/env.js';
import { validCoordinates } from '../core/location.js';
import { AppError } from '../core/errors.js';
import { withOperationLock } from '../modules/booking/bookingRequestLock.js';

const slotSchema=new mongoose.Schema({_id:String,nextAt:Date},{versionKey:false});
const Slot=mongoose.models.RoutingSlot??mongoose.model('RoutingSlot',slotSchema);
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
async function sharedSlot(key, operation) {
  return withOperationLock('road-routing-provider',key,async ensureOwned=>{
    const previous=await Slot.findById(key).lean();
    if(previous?.nextAt>Date.now()) await wait(Math.min(1100,+previous.nextAt-Date.now()));
    await ensureOwned();
    await Slot.updateOne({_id:key},{$set:{nextAt:new Date(Date.now()+1100)}},{upsert:true});
    return operation();
  });
}
export function createRoutingAdapter({config=env,request=options=>axios(options),gate=sharedSlot,clock=Date.now}={}) {
  const cache=new Map(),pending=new Map();
  return {async route(origin,destination) {
    if(config.routingMode!=='osrm'||!config.osrmBaseUrl) throw new AppError('Delivery pricing is unavailable. Choose pickup or try again later.',503,'DELIVERY_ROUTING_UNAVAILABLE');
    if(!validCoordinates(origin)||!validCoordinates(destination)) throw new AppError('Confirm valid pickup and delivery pins.',422,'LOCATION_PIN_REQUIRED');
    let base;
    try {base=new URL(config.osrmBaseUrl);
      if(base.username||base.password||base.search||base.hash||!(['https:'].includes(base.protocol)||base.protocol==='http:'&&['localhost','127.0.0.1','[::1]'].includes(base.hostname))) throw Error();
    }catch{throw new AppError('Delivery pricing is unavailable.',503,'DELIVERY_ROUTING_UNAVAILABLE');}
    const baseUrl=base.href.replace(/\/+$/,'');
    const providerKey=createHash('sha256').update(baseUrl).digest('hex');
    const key=createHash('sha256').update(JSON.stringify([baseUrl,origin.latitude,origin.longitude,destination.latitude,destination.longitude])).digest('hex');
    const hit=cache.get(key);if(hit&&hit.until>clock()) return hit.value;
    if(pending.has(key)) return pending.get(key);
    if(pending.size>=10) throw new AppError('Delivery lookup is busy. Please try again.',429,'DELIVERY_ROUTING_BUSY');
    const task=(async()=>{
      try {return await gate(providerKey,async()=>{
        const url=`${baseUrl}/route/v1/driving/${origin.longitude},${origin.latitude};${destination.longitude},${destination.latitude}`;
        const response=await request({method:'GET',url,params:{overview:'false',steps:'false',alternatives:'false',radiuses:'100;100',generate_hints:'false'},
          timeout:8000,maxRedirects:0,maxContentLength:100000,validateStatus:status=>status===200||status===400,
          headers:{'User-Agent':config.routingUserAgent||'RentHub/1.0'}});
        const data=response.data,route=data?.routes?.[0];
        if(data?.code!=='Ok'||!Number.isFinite(route?.distance)||route.distance<0||route.distance>2000000||!Number.isFinite(route.duration)||route.duration<0||
            !Array.isArray(data.waypoints)||data.waypoints.length!==2||data.waypoints.some(point=>!Number.isFinite(point.distance)||point.distance<0||point.distance>100)) {
          throw new AppError('No suitable driving route was found. Choose another address or pickup.',422,'DELIVERY_ROUTE_UNAVAILABLE');
        }
        const value={distanceMeters:route.distance,durationSeconds:route.duration,provider:'OSRM',checkedAt:new Date(clock()).toISOString()};
        if(cache.size>=300)cache.delete(cache.keys().next().value);
        cache.set(key,{until:clock()+900000,value});return value;
      });}catch(error){
        if(error instanceof AppError&&error.code.startsWith('DELIVERY_'))throw error;
        throw new AppError('The delivery route could not be checked. Try again or choose pickup.',503,'DELIVERY_ROUTING_UNAVAILABLE');
      }
    })().finally(()=>pending.delete(key));
    pending.set(key,task);return task;
  }};
}
export const routingAdapter=createRoutingAdapter();
