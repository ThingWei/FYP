import mongoose from 'mongoose';
import { createHash,randomBytes } from 'node:crypto';
import { AppError } from '../../core/errors.js';
import { validateLocation,validCoordinates } from '../../core/location.js';
import { ListingModel } from '../listing/listing.model.js';
import { UserModel } from '../user/user.model.js';
import { routingAdapter } from '../../integrations/routingAdapter.js';
import { deliveryAmount,validateDeliveryPricing } from './deliveryPolicy.js';
const schema=new mongoose.Schema({_id:String,userId:String,listingId:String,destinationHash:String,settingsHash:String,
  expiresAt:Date,breakdown:mongoose.Schema.Types.Mixed},{timestamps:true});
schema.index({expiresAt:1},{expireAfterSeconds:0});
export const DeliveryQuoteModel=mongoose.models.DeliveryQuote??mongoose.model('DeliveryQuote',schema);
const hash=value=>createHash('sha256').update(JSON.stringify(value)).digest('hex');
const destinationHash=value=>hash([value.coordinates.latitude,value.coordinates.longitude,value.displayAddress.trim()]);
function settingsHash(listing){const c=listing.deliveryPricing;return hash([listing.publicId,listing.ownerId,listing.fulfilmentMethods,
  listing.coordinates?.latitude,listing.coordinates?.longitude,c?.mode,c?.baseFee,c?.perKm,c?.maxDistanceKm,c?.scope,listing.deliveryFee]);}
function fixed(listing){const amount=Math.round((listing.deliveryFee??0)*100)/100;return{mode:'fixed',scope:'legacy_unspecified',baseFee:amount,distanceCharge:0,total:amount,currency:'MYR'};}
const fail=()=>new AppError('Delivery details changed or the quote expired. Check your delivery fee again.',409,'DELIVERY_QUOTE_CHANGED');
const limits=new Map();
export const deliveryQuoteService={
  async create(input,identity){
    validateLocation(input.deliveryLocation);
    const user=await UserModel.findOne({authId:identity.authId}).select('accountStatus roles blockedUserIds').lean();
    if(!user||user.accountStatus!=='active'||!user.roles.includes('renter'))throw new AppError('Your account cannot request a delivery quote.',403,'ACCOUNT_RESTRICTED');
    const listing=await ListingModel.findOne({publicId:input.listingId,status:'active'});
    if(!listing||listing.listingType!=='physical'||!listing.fulfilmentMethods.includes('owner_delivery')||listing.ownerId===identity.authId||user.blockedUserIds?.includes(listing.ownerId))throw new AppError('Delivery is not offered for this item.',409,'DELIVERY_NOT_AVAILABLE');
    const owner=await UserModel.findOne({authId:listing.ownerId}).select('accountStatus blockedUserIds').lean();
    if(!owner||owner.accountStatus!=='active'||owner.blockedUserIds?.includes(identity.authId))throw new AppError('Delivery is not offered for this item.',409,'DELIVERY_NOT_AVAILABLE');
    const minute=Math.floor(Date.now()/60000),limit=limits.get(identity.authId);
    if(limit?.minute===minute&&limit.count>=20)throw new AppError('Please wait before checking another delivery route.',429,'DELIVERY_ROUTING_BUSY');
    if(limits.size>1000)limits.clear();limits.set(identity.authId,{minute,count:limit?.minute===minute?limit.count+1:1});
    let breakdown;
    if(listing.deliveryPricing?.mode==='distance'){
      const pricing=listing.deliveryPricing.toObject();
      try{validateDeliveryPricing(pricing);}catch{throw new AppError('The Owner needs to complete delivery pricing before a fee can be checked.',409,'DELIVERY_NOT_AVAILABLE');}
      if(!validCoordinates(listing.coordinates?.toObject?.()??listing.coordinates))throw new AppError('The Owner needs to confirm the pickup pin before delivery can be quoted.',409,'DELIVERY_PICKUP_UNAVAILABLE');
      const route=await routingAdapter.route(listing.coordinates.toObject(),input.deliveryLocation.coordinates);
      breakdown={...deliveryAmount(pricing,route.distanceMeters),provider:route.provider,routeCheckedAt:route.checkedAt};
    }else breakdown=fixed(listing);
    const row=await DeliveryQuoteModel.create({_id:`DQ-${randomBytes(16).toString('hex')}`,userId:identity.authId,listingId:listing.publicId,
      destinationHash:destinationHash(input.deliveryLocation),settingsHash:settingsHash(listing),expiresAt:new Date(Date.now()+600000),breakdown});
    return {quoteId:row._id,expiresAt:row.expiresAt,...breakdown};
  },
  async confirm(listing,input,userId){
    if(listing.listingType!=='physical'||input.fulfilmentMethod!=='owner_delivery')return undefined;
    if(!input.deliveryQuoteId){if(listing.deliveryPricing?.mode==='distance')throw fail();return fixed(listing);}
    const row=await DeliveryQuoteModel.findById(input.deliveryQuoteId).lean();
    if(!row||row.userId!==userId||row.listingId!==listing.publicId||row.expiresAt<=new Date()||
        row.destinationHash!==destinationHash(input.deliveryLocation)||row.settingsHash!==settingsHash(listing))throw fail();
    return {...row.breakdown,quoteId:row._id,quotedAt:row.createdAt};
  }
};
