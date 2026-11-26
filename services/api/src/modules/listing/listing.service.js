import { recommendationCandidateFilter } from './recommendationFilters.js';
import { withOperationLock } from '../booking/bookingRequestLock.js';
import { withListingDeletionEligibility } from './listingDeletion.js';
import { enqueueItemVision } from './itemVision.service.js';
import { rememberLocationAfterSave } from '../user/recentLocations.js';
import { requireListingPin, approximatePoint, nearbyFilter } from '../../core/location.js';
import { AppError } from '../../core/errors.js';
import { physicalRentalDate } from '../../core/calendarDate.js';
import { env } from '../../config/env.js';
import { minimumRentalPrice, validRentalPrice, validPricePrecision } from './priceLimits.js';
import { aiClient } from '../../integrations/aiClient.js';
import { PlatformSettingModel } from '../admin/platformSetting.model.js';
import { BookingModel } from '../booking/booking.model.js';
import { PaymentModel } from '../payment/payment.model.js';
import { nextPriceProvenance, listingEvidenceReason, bookingEvidenceReason } from './priceProvenance.js';
import { ReviewModel } from '../review/review.model.js';
import { UserModel } from '../user/user.model.js';
import { availableTrustProfile } from '../user/trust.service.js';
import { realTrustScore, ownerTrustSummary, applicationTrust } from '../user/trustPolicy.js';
import { needsVehicleGrant, requireVehicleGrant } from './vehicleGrant.js';
import { requirePrivateReviewPhoto } from '../upload/privateReviewPhoto.js';
import { assertMarketplaceIdentity } from '../user/kycRequirements.js';
import { hasApprovedMykad } from '../user/drivingEligibility.js';
import {
  LISTING_CATEGORIES,
  LISTING_STATUSES,
  ListingModel,
} from './listing.model.js';
import { listingRepository } from './listing.repository.js';
import { uploadService } from '../upload/upload.service.js';
import { resolveProductIdentity } from '../catalog/catalog.service.js';
import { catalogItemType, withCatalogTypes } from '../catalog/catalog.itemType.js';
import { PricingReferenceModel } from './pricingReference.model.js';
import { compatiblePriceReferences, enabledPriceSourceIds } from './priceSync.service.js';
import { reviewedComparisonFacts } from './productComparisonFacts.js';
import { demonstrationBookingReason, limitedPriceGuide, priceRecovery } from './pricingRecovery.js';
import {
  buildRecommendationInteractions,
  modelInteraction,
  recommendationUserId,
} from './recommendationInteractions.js';
import { nextAvailableDate } from './availabilityRules.js';
import { ListingViewModel } from './listingView.model.js';
import { availabilityContext, rerankRecommendations, DAY } from './recommendationEvidence.js';
import {
  PRICING_EVIDENCE_QUERY_LIMIT,
  PRICING_EVIDENCE_WINDOW_DAYS,
  PRICING_FALLBACK_MIN_OBSERVATIONS,
  PRICING_COMPLETED_PAYMENT_STATUSES,
  evidenceCounts,
  pricingEvidenceDisclosure,
  robustPriceStats,
  selectComparableTier,
  statisticalFallback,
  statisticalFallbackConfidence,
  withComparablePresentation,
} from './pricingEvidence.js';

function pageOptions(query) {
  return {
    page: Math.max(Number(query.page) || 1, 1),
    limit: Math.min(Math.max(Number(query.limit) || 20, 1), 100),
  };
}

function escapedPattern(value) {
  return new RegExp(value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'i');
}

function rentalDays(booking) {
  if (Number.isInteger(booking.pricing?.originalRentalDays) && booking.pricing.originalRentalDays >= 1) return booking.pricing.originalRentalDays;
  const milliseconds = new Date(booking.endDate) - new Date(booking.startDate);
  return Math.max(1, Math.floor(milliseconds / 86_400_000) + 1);
}

function availabilityPayload(listing, manualRecord, occupiedBookings) {
  const manualRanges = (manualRecord?.unavailableRanges ?? []).map((range) => ({
    start: new Date(range.start),
    end: new Date(range.end),
    reason: range.reason ?? '',
    source: 'owner_blackout',
    allDay: true,
  }));
  const bookingRanges = occupiedBookings.map((booking) => ({
    start: new Date(booking.startDate),
    end: booking.listingType === 'physical'
      ? new Date(new Date(booking.endDate).getTime() + 86_400_000)
      : new Date(booking.endDate),
    reason: booking.listingType === 'physical'
      ? 'Reserved rental dates'
      : 'Reserved service time',
    source: 'booking',
    allDay: booking.listingType === 'physical',
  }));
  const unavailableRanges = [...manualRanges, ...bookingRanges]
    .sort((left, right) => left.start - right.start);
  return {
    listingId: listing.publicId,
    unavailableRanges,
    manualUnavailableRanges: manualRanges,
    nextAvailableDate: nextAvailableDate(unavailableRanges),
    weeklyHours: manualRecord?.weeklyHours ?? [],
    minimumNoticeHours: manualRecord?.minimumNoticeHours ?? 0,
    bufferHours: manualRecord?.bufferHours ?? 0,
  };
}

function listingInput(input) {
  const listingType =
    input.listingType ?? (input.category === 'Services' ? 'service' : 'physical');
  return {
    ...(input.vehicleGrantRef !== undefined && { vehicleGrantRef: input.vehicleGrantRef }),
    ...(input.title !== undefined && { title: input.title }),
    ...(input.description !== undefined && { description: input.description }),
    ...(input.category !== undefined && { category: input.category }),
    ...(input.subcategory !== undefined && { subcategory: input.subcategory }),
    ...(input.requiredLicenceClass !== undefined && { requiredLicenceClass: input.requiredLicenceClass }),
    ...(input.brand !== undefined && { brand: input.brand }),
    ...(input.productModel !== undefined && { productModel: input.productModel }),
    ...Object.fromEntries(['isbn', 'edition', 'variant', 'packageType'].filter((key) => input[key] !== undefined).map((key) => [key, input[key]])),
    ...(input.canonicalProductId !== undefined && {
      canonicalProductId: input.canonicalProductId,
    }),
    ...(input.catalogBrandId !== undefined && { catalogBrandId: input.catalogBrandId }),
    ...(input.productMatchType !== undefined && {
      productMatchType: input.productMatchType,
    }),
    ...(input.catalogSource !== undefined && { catalogSource: input.catalogSource }),
    ...(input.itemAgeYears !== undefined && { itemAgeYears: input.itemAgeYears }),
    listingType,
    ...(input.dailyPrice !== undefined && { dailyPrice: input.dailyPrice }),
    ...(input.priceProvenance !== undefined && { priceProvenance: input.priceProvenance }),
    ...(input.priceUnit !== undefined && { priceUnit: input.priceUnit }),
    ...(input.condition !== undefined && { condition: input.condition }),
    ...(input.securityDeposit !== undefined && {
      securityDeposit: input.securityDeposit,
    }),
    ...(input.deliveryFee !== undefined && { deliveryFee: input.deliveryFee }),
    ...(input.deliveryPricing !== undefined && { deliveryPricing: input.deliveryPricing }),
    ...(input.damageWaiverAvailable !== undefined && {
      damageWaiverAvailable: input.damageWaiverAvailable,
    }),
    ...(input.damageWaiverFee !== undefined && {
      damageWaiverFee: input.damageWaiverFee,
    }),
    ...(input.fulfilmentMethods !== undefined && {
      fulfilmentMethods: input.fulfilmentMethods,
    }),
    ...(input.serviceDetails !== undefined && {
      serviceDetails: input.serviceDetails,
    }),
    ...(input.location !== undefined && { location: input.location }),
    ...(input.coordinates !== undefined && { coordinates: input.coordinates, publicGeoPoint: approximatePoint(input.coordinates) ?? null }),
    ...(input.locationDetails !== undefined && { locationDetails: input.locationDetails }),
    ...(input.state !== undefined && { state: input.state }),
    ...(input.images !== undefined && { images: input.images }),
  };
}

async function withResolvedProductIdentity(input, existing = {}) {
  const listingType = input.listingType ?? existing.listingType ??
    (input.category === 'Services' ? 'service' : 'physical');
  const category = input.category ?? existing.category;
  const price = input.dailyPrice !== undefined ? input.dailyPrice : existing.dailyPrice;
  if (price != null && (!validRentalPrice(price, category, listingType) || !validPricePrecision(price))) {
    throw new AppError(`Enter a price from RM ${minimumRentalPrice(category, listingType).toFixed(2)} to RM 1,000,000 with at most two decimal places`, 400, 'VALIDATION_ERROR');
  }
  if (listingType !== 'physical') return input;
  if ((input.isbn ?? existing.isbn) && (input.category ?? existing.category) !== 'Books') {
    throw new AppError('ISBN applies to books only', 400, 'VALIDATION_ERROR');
  }
  const requestedMatchType = input.productMatchType ?? existing.productMatchType;
  const manualProduct = requestedMatchType === 'manual_entry';
  const manualModel = requestedMatchType === 'catalog_brand_match_model_manual';
  const identity = await resolveProductIdentity({
    category: input.category ?? existing.category,
    subcategory: input.subcategory ?? existing.subcategory,
    brand: input.brand ?? existing.brand,
    productModel: input.productModel ?? existing.productModel,
    // A user can deliberately switch a previously recognised listing back to
    // manual entry. Do not silently resurrect its old canonical identifiers.
    canonicalProductId: manualProduct || manualModel
      ? null
      : input.canonicalProductId ?? existing.canonicalProductId,
    catalogBrandId: manualProduct
      ? null
      : input.catalogBrandId ?? existing.catalogBrandId,
    productMatchType: requestedMatchType,
  });
  return {
    ...input,
    priceProvenance: nextPriceProvenance({ ...input, brand: identity.brand,
      productModel: identity.model, canonicalProductId: identity.canonicalProductId }, existing),
    brand: identity.brand,
    productModel: identity.model,
    canonicalProductId: identity.canonicalProductId,
    catalogBrandId: identity.catalogBrandId,
    productMatchType: identity.productMatchType,
    catalogSource: identity.catalogSource,
  };
}

async function requireOwner(identity) {
  const user = await UserModel.findOne({ authId: identity.authId });
  if (!user) {
    throw new AppError('Owner profile not found', 404, 'USER_PROFILE_NOT_FOUND');
  }
  if (user.accountStatus !== 'active') {
    throw new AppError(`Account is ${user.accountStatus}`, 403, 'ACCOUNT_RESTRICTED');
  }
  if (!user.roles.includes('owner')) {
    throw new AppError('Owner role is required', 403, 'FORBIDDEN');
  }
  return user;
}

// Drafts can be incomplete. Mandatory publication checks run before any AI work
// or status transition, including direct API calls that bypass Flutter.
function assertListingReadyToSubmit(listing) {
  const details = [];
  const require = (valid, field, message) => { if (!valid) details.push({ field, message }); };
  require(listing.title?.trim().length >= 3, 'title', 'Enter a title with at least 3 characters');
  require(validRentalPrice(listing.dailyPrice, listing.category, listing.listingType), 'dailyPrice', 'Enter a valid price');
  const online = listing.listingType === 'service' && listing.serviceDetails?.venueMode === 'online';
  if (online && !listing.location?.trim()) listing.location = 'Online';
  require(listing.location?.trim().length >= 2, 'location', 'Choose a location');
  if (listing.listingType === 'physical') {
    require(Boolean(listing.condition), 'condition', 'Choose the item condition');
    require(listing.fulfilmentMethods.length > 0, 'fulfilmentMethods', 'Choose collection or delivery');
  } else {
    require(listing.serviceDetails?.packageName?.trim().length >= 2, 'serviceDetails.packageName', 'Enter a service package name');
    require(Number.isInteger(listing.serviceDetails?.durationMinutes) && listing.serviceDetails.durationMinutes >= 15,
      'serviceDetails.durationMinutes', 'Enter a valid service duration');
  }
  if (details.length) throw new AppError('Complete the listing before submitting it for review', 422, 'VALIDATION_ERROR', details);
  requireListingPin(listing.toObject());
}

async function requireOwnedListing(id, identity, { verifiedIdentity = false } = {}) {
  const owner = await requireOwner(identity);
  const listing = await listingRepository.findOwnedById(id, identity.authId);
  if (!listing) throw new AppError('Listing not found', 404, 'NOT_FOUND');
  if (verifiedIdentity) assertMarketplaceIdentity(owner, 'submit_listing', listing.category);
  return listing;
}

export const listingService = {
  async searchSuggestions(identity, query) {
    const viewer=await UserModel.findOne({authId:identity.authId}).select('blockedUserIds accountStatus').lean();
    if(!viewer || viewer.accountStatus!=='active')throw new AppError('Account unavailable',403,'ACCOUNT_RESTRICTED');
    const excluded=await UserModel.distinct('authId',{$or:[{accountStatus:{$ne:'active'}},{blockedUserIds:identity.authId}]});
    const pattern=escapedPattern(query.q.trim());
    const filter={status:'active',ownerId:{$nin:[identity.authId,...(viewer.blockedUserIds??[]),...excluded]},$or:[{title:pattern},{brand:pattern},{productModel:pattern},{'locationDetails.city':pattern},{state:pattern}]};
    const platform=await PlatformSettingModel.findOne({key:'platform'}).select('categories').lean();
    const categories=platform?.categories?.filter(c=>c.active).map(c=>c.name);
    if(query.category)filter.category=categories&&!categories.includes(query.category)?{$in:[]}:query.category;
    else if(categories)filter.category={$in:categories};
    const rows=await ListingModel.find(filter).select('publicId title category brand productModel locationDetails.city state').sort({createdAt:-1,_id:-1}).limit(40).lean();
    const unique=new Map();
    for(const row of rows){
      const title=row.title?.normalize('NFKC').trim().replace(/\s+/g,' ');
      if(title && [row.title,row.brand,row.productModel].some(value=>value && pattern.test(value))){
        const key=`listing:${title.toLocaleLowerCase('en')}`;
        if(!unique.has(key))unique.set(key,{title,kind:'listing',category:row.category,listingId:row.publicId});
      }
      // Public locality only: never autocomplete private street/unit addresses.
      const area=[...new Set([row.locationDetails?.city,row.state].filter(value=>typeof value==='string'&&value.trim()).map(value=>value.trim()))].join(', ');
      if(area && pattern.test(area)){
        const key=`location:${area.normalize('NFKC').toLocaleLowerCase('en')}`;
        if(!unique.has(key))unique.set(key,{title:area,kind:'location',location:area});
      }
    }
    return [...unique.values()].slice(0,8);
  },
  async recommended(identity, query, options = {}) {
    const user = await UserModel.findOne({ authId: identity.authId });
    if (!user || !user.roles.includes('renter')) {
      throw new AppError('Renter role is required', 403, 'FORBIDDEN');
    }
    const limit = options.returnAll ? 200 : Math.min(Math.max(Number(query.limit) || 10, 1), 30);
    const restrictedOwnerIds = await UserModel.distinct('authId', {
      accountStatus: { $ne: 'active' },
    });
    const excludedOwnerIds = [...new Set([
      identity.authId,
      ...(user.blockedUserIds ?? []),
      ...restrictedOwnerIds,
    ])];
    const candidateFilter = recommendationCandidateFilter({
      status: 'active', ownerId: { $nin: excludedOwnerIds },
    }, query);
    if (options.candidateIds) candidateFilter.publicId = { $in: options.candidateIds };
    if (query.availableFrom && query.availableTo) {
      const unavailableIds = await listingRepository.findUnavailableListingIds(
        new Date(query.availableFrom),
        new Date(query.availableTo),
      );
      if (unavailableIds.length) candidateFilter.publicId = { ...(candidateFilter.publicId ?? {}), $nin: unavailableIds };
    }
    const [candidates, interactionUsers, bookings, reviews] = await Promise.all([
      ListingModel.find(candidateFilter)
        .sort({ rating: -1, createdAt: -1 })
        .limit(200),
      UserModel.find({ 'savedListingIds.0': { $exists: true } })
        .select('authId savedListingIds createdAt updatedAt')
        .limit(5000)
        .lean(),
      BookingModel.find({})
        .select([
          'publicId',
          'renterId',
          'listingId',
          'status',
          'sourceType',
          'createdAt',
          'decidedAt',
          'completedAt',
        ].join(' '))
        .sort({ createdAt: -1 })
        .limit(5000)
        .lean(),
      ReviewModel.find({ authorRole: 'renter', status: 'published' })
        .select([
          'bookingId',
          'authorId',
          'authorRole',
          'listingId',
          'overallRating',
          'status',
          'createdAt',
          'updatedAt',
        ].join(' '))
        .sort({ createdAt: -1 })
        .limit(5000)
        .lean(),
    ]);
    // Always include this renter's bounded history before the global CF window.
    const [views, ownBookings, ownReviews, demoListings] = await Promise.all([
      ListingViewModel.find({ userId: identity.authId, lastViewedAt: { $gte: new Date(Date.now() - 90 * DAY) } })
        .sort({ lastViewedAt: -1 }).limit(500).lean(),
      BookingModel.find({ renterId: identity.authId }).sort({ createdAt: -1 }).limit(100).lean(),
      ReviewModel.find({ authorId: identity.authId, authorRole: 'renter', status: 'published' }).sort({ createdAt: -1 }).limit(100).lean(),
      ListingModel.find({ sourceType: 'demo_seed' }).select('publicId sourceType').limit(5000).lean(),
    ]);
    const interactions = buildRecommendationInteractions({
      users: interactionUsers,
      views,
      bookings: [...ownBookings, ...bookings],
      reviews: [...ownReviews, ...reviews],
      listings: demoListings,
      includeDemoSeed: env.recommendationIncludeDemoSeed,
    });
    const historyIds = interactions.filter(row => row.userId === identity.authId)
      .sort((a, b) => b.observedAt - a.observedAt).slice(0, 100).map(row => row.listingId);
    const profileItems = await ListingModel.find({ publicId: { $in: historyIds }, status: 'active', ownerId: { $nin: excludedOwnerIds } }).limit(100);
    const candidate = item => ({ item_id: item.publicId, title: item.title,
      category: item.category, subcategory: item.subcategory, brand: item.brand,
      product_model: item.productModel, description: item.description, condition: item.condition ?? '',
      price: item.dailyPrice, rating: item.rating, popularity: item.reviewCount, available: true });
    const recommendations = await aiClient.recommendItems({
      user_id: recommendationUserId(identity.authId),
      limit: Math.max(candidates.length, 1),
      candidates: candidates.map(candidate),
      profile_items: profileItems.map(candidate),
      interactions: interactions.map(modelInteraction),
      context: {},
    });
    const availability = await availabilityContext(query);
    const byId = new Map(candidates.map((item) => [item.publicId, item]));
    const seen = new Set();
    const validRecommendations = (Array.isArray(recommendations) ? recommendations : []).filter(row => {
      if (!row || !byId.has(row.item_id) || seen.has(row.item_id)) return false;
      seen.add(row.item_id);
      return true;
    });
    if (!validRecommendations.length) {
      return rerankRecommendations(candidates.map((item) => ({
        ...item.toJSON(),
        recommendation: {
          available: false,
          score: Math.max(0, Math.min(1, (item.rating ?? 0) / 5)),
          adapter: 'marketplace-ordering-fallback-v1',
          reason: 'Personalized ranking is unavailable; active marketplace highlights are shown',
        },
      })), query, availability).slice(0, limit);
    }
    return rerankRecommendations(validRecommendations.flatMap((recommendation) => {
      const item = byId.get(recommendation.item_id);
      return item ? [{ ...item.toJSON(), recommendation }] : [];
    }), query, availability).slice(0, limit);
  },

  async recommendPrice(input, identity) {
    const owner = await requireOwner(identity);
    const requestedProfile = input.itemProfile;
    const productIdentity = await resolveProductIdentity(requestedProfile);
    const profile = {
      ...requestedProfile,
      comparisonFacts: undefined,
      comparison_facts: undefined,
      brand: productIdentity.brand,
      product_model: productIdentity.model,
      canonicalProductId: productIdentity.canonicalProductId,
      catalogBrandId: productIdentity.catalogBrandId,
      productMatchType: productIdentity.productMatchType,
      catalogSource: productIdentity.catalogSource,
      rental_duration_days: input.rentalDurationDays ?? 1,
    };
    profile.productType = await catalogItemType({ ...profile, productModel: profile.product_model, listingType: 'physical' });
    profile.comparisonFacts = reviewedComparisonFacts((await withCatalogTypes([{ ...profile, productModel: profile.product_model }]))[0]);
    const productMatch = {
      type: profile.productMatchType,
      brand: profile.brand,
      model: profile.product_model,
      canonicalProductId: profile.canonicalProductId,
      source: profile.catalogSource,
    };
    const evidenceStart = new Date(
      Date.now() - PRICING_EVIDENCE_WINDOW_DAYS * 24 * 60 * 60 * 1000,
    );
    const allowDemonstration = env.nodeEnv !== 'production' &&
      (env.pricingEvidenceMode === 'demonstration' || env.pricingIncludeDemoSeed);
    const [platformCandidates, completedBookings, ownerRating, externalReferences] =
      await Promise.all([
        ListingModel.find({
          status: 'active',
          category: profile.category,
          listingType: 'physical',
          ...(input.excludeListingId && {
            $nor: [{
              publicId: input.excludeListingId,
              ownerId: owner.authId,
            }],
          }),
        })
          .select(
            'publicId category subcategory brand productModel canonicalProductId isbn edition variant packageType condition itemAgeYears location state dailyPrice updatedAt sourceType priceProvenance',
          )
          .sort({ updatedAt: -1 })
          .limit(PRICING_EVIDENCE_QUERY_LIMIT)
          .lean(),
      BookingModel.find({
        listingType: 'physical',
        status: 'completed',
        ...(allowDemonstration
          ? { sourceType: { $in: ['marketplace', 'demo_seed'] } }
          : { sourceType: { $ne: 'demo_seed' } }),
        paymentStatus: { $in: PRICING_COMPLETED_PAYMENT_STATUSES },
        'pricing.baseAmount': { $gt: 0 },
        $or: [
          { completedAt: { $gte: evidenceStart } },
          { completedAt: { $exists: false }, createdAt: { $gte: evidenceStart } },
        ],
      })
        .select('publicId ownerId listingId listingType startDate endDate pricing.baseAmount pricing.originalRentalDays paymentStatus completedAt sourceType status pricingEvidenceSnapshot')
        .sort({ completedAt: -1 })
        .limit(PRICING_EVIDENCE_QUERY_LIMIT)
        .lean(),
      ReviewModel.aggregate([
        {
          $match: {
            subjectId: owner.authId,
            subjectRole: 'owner',
            status: 'published',
          },
        },
        {
          $group: {
            _id: null,
            average: { $avg: '$overallRating' },
            count: { $sum: 1 },
          },
        },
      ]),
      PricingReferenceModel.find({ active: true, sourceType: 'external_asking_price',
        country: 'MY', currency: 'MYR', category: profile.category, subcategory: profile.subcategory,
        observedAt: { $gte: evidenceStart, $lte: new Date() }, dailyPrice: { $gt: 0 },
        $or: [
          { collectionMethod: { $ne: 'automatic' }, reviewedAt: { $exists: true, $ne: null } },
          { collectionMethod: 'automatic', validationStatus: 'accepted', validatedAt: { $exists: true, $ne: null } },
        ],
      }).sort({ observedAt: -1 }).limit(PRICING_EVIDENCE_QUERY_LIMIT).lean(),
    ]);
    const activeCandidates = [
      ...(await withCatalogTypes(platformCandidates.filter((item) => !listingEvidenceReason(item))))
        .map((item) => ({ ...item, sourceType: 'marketplace_listing' })),
      ...compatiblePriceReferences(externalReferences, profile, await enabledPriceSourceIds()).map((item) => ({ ...item,
        itemAgeYears: item.itemAgeYears ?? undefined, updatedAt: item.observedAt })),
    ];
    const paymentEvidence = completedBookings.length ? await PaymentModel.find({
      bookingId: { $in: completedBookings.map((b) => b.publicId) }, type: { $in: ['authorization', 'capture'] },
    }).select('bookingId simulated type status amount currency gatewayReference createdAt').limit(PRICING_EVIDENCE_QUERY_LIMIT * 4).lean() : [];
    const activeTier = selectComparableTier(activeCandidates, profile);
    const cleanBookings = completedBookings.filter((b) => !bookingEvidenceReason(b, paymentEvidence));
    const demonstrationBookings = allowDemonstration ? completedBookings.filter((b) =>
      bookingEvidenceReason(b, paymentEvidence) && !demonstrationBookingReason(b, paymentEvidence)) : [];
    const completedCandidates = await withCatalogTypes([...cleanBookings, ...demonstrationBookings].flatMap((booking) => {
      const listing = booking.pricingEvidenceSnapshot;
      const dailyPrice = booking.pricing.baseAmount / rentalDays(booking);
      return Number.isFinite(dailyPrice) && dailyPrice > 0
        ? [{
            ...listing,
            dailyPrice,
            rentalDurationDays: rentalDays(booking),
            observedAt: booking.completedAt,
            sourceType: demonstrationBookings.includes(booking) ? 'simulated_completed_rental' : 'marketplace',
            demonstrationSeed: booking.sourceType === 'demo_seed',
          }]
        : [];
    }));
    const cleanHistoricalTier = selectComparableTier(completedCandidates.filter((r) => r.sourceType === 'marketplace'), profile);
    // Prefer independent comparisons. Never mix simulated history into a clean cohort.
    const historicalTier = activeTier.items.length || cleanHistoricalTier.items.length
      ? cleanHistoricalTier : selectComparableTier(completedCandidates.filter((r) => r.sourceType === 'simulated_completed_rental'), profile);
    const activeEvidenceCounts = evidenceCounts(activeTier.items, profile);
    const historicalEvidenceCounts = evidenceCounts(historicalTier.items, profile);
    const marketplaceCompletedCount = historicalTier.items.filter(
      (item) => item.sourceType === 'marketplace',
    ).length;
    const demoSeedCompletedCount = historicalTier.items.filter(
      (item) => item.demonstrationSeed && item.sourceType === 'simulated_completed_rental',
    ).length;
    const simulatedCompletedCount = historicalTier.items.filter((r) => r.sourceType === 'simulated_completed_rental').length;
    const activeStats = robustPriceStats(
      activeTier.items.map((listing) => listing.dailyPrice),
    );
    const historicalStats = robustPriceStats(
      historicalTier.items.map((listing) => listing.dailyPrice),
    );
    const evidenceDates = [
      ...activeTier.items.map((listing) => listing.updatedAt),
      ...historicalTier.items.map((listing) => listing.observedAt),
    ].filter(Boolean);
    const freshest = evidenceDates.length
      ? Math.max(...evidenceDates.map((date) => new Date(date).getTime()))
      : null;
    const marketEvidence = {
      excluded_platform_listing_count: platformCandidates.filter((item) => listingEvidenceReason(item)).length,
      excluded_completed_rental_count: completedBookings.filter((b) => bookingEvidenceReason(b, paymentEvidence)).length,
      comparable_active_count: activeStats.count,
      comparable_active_median: activeStats.median,
      comparable_active_mean: activeStats.mean,
      comparable_active_iqr: activeStats.iqr,
      marketplace_active_listing_count: activeTier.items.filter((item) => item.sourceType === 'marketplace_listing').length,
      external_asking_price_count: activeTier.items.filter((item) => item.sourceType === 'external_asking_price').length,
      automated_asking_price_count: activeTier.items.filter((item) => item.collectionMethod === 'automatic').length,
      reviewed_asking_price_count: activeTier.items.filter((item) => item.sourceType === 'external_asking_price' && item.collectionMethod !== 'automatic').length,
      historical_rental_count: historicalStats.count,
      historical_rental_median: historicalStats.median,
      historical_rental_mean: historicalStats.mean,
      historical_rental_iqr: historicalStats.iqr,
      exact_active_count: activeEvidenceCounts.exact,
      similar_active_count: activeEvidenceCounts.similar,
      exact_completed_rental_count: historicalEvidenceCounts.exact,
      similar_completed_rental_count: historicalEvidenceCounts.similar,
      marketplace_completed_rental_count: marketplaceCompletedCount,
      demo_seed_completed_rental_count: demoSeedCompletedCount,
      simulated_completed_rental_count: simulatedCompletedCount,
      demonstration_completed_rental_count: simulatedCompletedCount,
      eligible_demonstration_completed_count: demonstrationBookings.length,
      evidence_mode: allowDemonstration ? 'demonstration' : 'clean',
      evidence_cohort: simulatedCompletedCount ? 'demonstration' : 'independent_comparisons',
      market_freshness_days: freshest === null
        ? null
        : Math.max(0, Math.floor((Date.now() - freshest) / 86_400_000)),
      demand_supply_ratio: historicalStats.count / Math.max(activeStats.count, 1),
      active_comparable_tier: activeTier.name,
      historical_comparable_tier: historicalTier.name,
      evidence_window_days: PRICING_EVIDENCE_WINDOW_DAYS,
      comparable_selection_version: activeTier.selection.version,
      product_comparison_policy: 'reviewed-class-v1',
      comparison_class_available: Boolean(profile.comparisonFacts),
    };
    const recommendation = await aiClient.recommendPrice({
      schema_version: 'renthub-price-v2',
      item_profile: profile,
      market_evidence: marketEvidence,
      rental_duration_days: input.rentalDurationDays ?? 1,
      owner_trust_score: realTrustScore(applicationTrust(await availableTrustProfile(owner.authId), 'owner')),
      owner_average_rating: ownerRating[0]?.average ?? 0,
      owner_completed_rentals: completedBookings.filter((b) => b.ownerId === owner.authId && !bookingEvidenceReason(b, paymentEvidence)).length,
      prediction_month: new Date().getUTCMonth() + 1,
    });
    const disclosure = pricingEvidenceDisclosure(marketEvidence);
    const present = (result) => withComparablePresentation({ ...result,
      ...(simulatedCompletedCount ? { confidence: Math.min(result.confidence ?? 0, 0.49), confidence_label: 'low' } : {}),
    }, activeTier, historicalTier);
    if (recommendation.available && disclosure.evidence_status !== 'insufficient') {
      return present({ ...recommendation, ...disclosure, evidence: marketEvidence, product_match: productMatch });
    }
    const fallback = statisticalFallback(activeStats, historicalStats, profile.category);
    if (!fallback) {
      const guide = limitedPriceGuide(activeTier, historicalTier, profile.category);
      if (guide) return present({ ...guide, ...disclosure, currency: 'MYR',
        evidence: marketEvidence, product_match: productMatch, evaluation: {},
        warnings: ['A limited comparable-price guide, not an independently validated model prediction.'] });
      return present({
        ...recommendation,
        ...disclosure,
        available: false,
        suggested_daily_price: null,
        lower_bound: null,
        upper_bound: null,
        model_source: 'insufficient_data',
        evidence: marketEvidence,
        product_match: productMatch,
        pricing_guidance: priceRecovery(profile, activeCandidates.length + completedCandidates.length,
          activeTier.items.length + historicalTier.items.length, Boolean(recommendation.error)),
        warnings: [
          ...(recommendation.warnings ?? []),
          'Not enough current marketplace evidence for a statistical fallback.',
        ],
      });
    }
    const fallbackUsesHistory = historicalStats.count >= PRICING_FALLBACK_MIN_OBSERVATIONS;
    const fallbackStats = fallbackUsesHistory ? historicalStats : activeStats;
    const fallbackConfidence = statisticalFallbackConfidence(
      fallbackStats,
      marketEvidence.market_freshness_days,
      profile.productMatchType,
    );
    return present({
      available: true,
      ...disclosure,
      ...fallback,
      confidence: disclosure.product_specific_evidence
        ? fallbackConfidence.score : Math.min(fallbackConfidence.score, 0.49),
      confidence_label: disclosure.product_specific_evidence ? fallbackConfidence.label : 'low',
      currency: 'MYR',
      adapter: 'market-statistical-fallback-v1',
      model_source: fallback.source,
      model_version: null,
      evidence: marketEvidence,
      product_match: productMatch,
      evaluation: {},
      explanation: [
        `The AI model was unavailable, so the ${fallback.source.replaceAll('_', ' ')} was used.`,
        `Evidence tier: ${fallbackUsesHistory ? historicalTier.name : activeTier.name}.`,
      ],
      warnings: [
        'This is a market-statistical fallback, not an AI prediction.',
        ...(!disclosure.product_specific_evidence ? [
          'Insufficient product-specific evidence; this broader estimate is not a verified price for the selected brand/model.',
        ] : []),
        ...(recommendation.error ? [recommendation.error] : []),
      ],
      similar_listing_average: activeStats.mean,
      historical_average: historicalStats.mean,
    });
  },

  async list(query) {
    const { page, limit } = pageOptions(query);
    const filter = nearbyFilter(query);
    const platform = await PlatformSettingModel.findOne({ key: 'platform' })
      .select('categories')
      .lean();
    const activeCategories = platform?.categories
      ?.filter((category) => category.active)
      .map((category) => category.name);
    if (query.search?.trim()) {
      const pattern = escapedPattern(query.search.trim());
      filter.$or = [
        { title: pattern },
        { description: pattern },
        { 'locationDetails.city': pattern }, { state: pattern },
      ];
    }
    if (LISTING_CATEGORIES.includes(query.category)) {
      filter.category =
        activeCategories && !activeCategories.includes(query.category)
          ? { $in: [] }
          : query.category;
    } else if (activeCategories) {
      filter.category = { $in: activeCategories };
    }
    if (['physical', 'service'].includes(query.type)) filter.listingType = query.type;
    if (query.location?.trim()) filter.$and = [{ $or: [{ 'locationDetails.city': escapedPattern(query.location.trim()) }, { state: escapedPattern(query.location.trim()) }] }];
    if (query.verified !== undefined) filter.verified = query.verified === 'true';
    if (query.promoted === 'true') {
      const now = new Date();
      filter['promotion.enabled'] = true;
      filter['promotion.startsAt'] = { $lte: now };
      filter['promotion.endsAt'] = { $gte: now };
    }
    if (query.minPrice !== undefined || query.maxPrice !== undefined) {
      filter.dailyPrice = {
        ...(query.minPrice !== undefined && { $gte: Number(query.minPrice) }),
        ...(query.maxPrice !== undefined && { $lte: Number(query.maxPrice) }),
      };
    }
    let unavailableIds = [];
    if (query.availableFrom && query.availableTo) {
      unavailableIds = await listingRepository.findUnavailableListingIds(
        new Date(query.availableFrom),
        new Date(query.availableTo),
      );
    }
    const [items, total] = await listingRepository.listPublic({
      page,
      limit,
      filter,
      unavailableIds,
      sort: {
        recommended: { promoted: -1, rating: -1, createdAt: -1 },
        price_asc: { dailyPrice: 1, createdAt: -1 },
        price_desc: { dailyPrice: -1, createdAt: -1 },
        rating: { rating: -1, reviewCount: -1, createdAt: -1 },
        newest: { createdAt: -1 },
        trust: { ownerTrustScore: -1, rating: -1, createdAt: -1 },
      }[query.sort ?? 'recommended'],
    });
    return { items, meta: { page, limit, total } };
  },

  async get(id) {
    const listing = await listingRepository.findPublicById(id);
    if (!listing) throw new AppError('Listing not found', 404, 'NOT_FOUND');
    return listing;
  },

  async getOwned(id, identity) {
    await requireOwner(identity);
    const listing = await listingRepository.findOwnedById(id, identity.authId);
    if (!listing) throw new AppError('Listing not found', 404, 'NOT_FOUND');
    await withListingDeletionEligibility([listing]);
    return listing;
  },

  async create(input, identity) {
    const owner = await requireOwner(identity);
    const trust = await availableTrustProfile(owner.authId);
    if (input.coordinates || input.locationDetails) requireListingPin(input);
    await uploadService.assertOwnedReferences(identity, input.images, ['listing_image']);
    if (input.vehicleGrantRef) await requirePrivateReviewPhoto(identity.authId, input.vehicleGrantRef, 'vehicle_grant');
    const normalizedInput = await withResolvedProductIdentity(input);
    const created = await listingRepository.create({
      ...listingInput(normalizedInput),
      ownerId: owner.authId,
      ownerName: owner.displayName,
      ownerTrustScore: realTrustScore(applicationTrust(trust, 'owner')),
      ownerTrustProfile: ownerTrustSummary(trust),
      verified: hasApprovedMykad(owner),
      status: 'draft',
    });
    await rememberLocationAfterSave(owner.authId, created.locationDetails, 'Pickup');
    return created;
  },

  async listMine(identity, query) {
    await requireOwner(identity);
    const { page, limit } = pageOptions(query);
    const status = LISTING_STATUSES.includes(query.status) ? query.status : undefined;
    const [items, total] = await listingRepository.listOwned({
      ownerId: identity.authId,
      page,
      limit,
      status,
      category: LISTING_CATEGORIES.includes(query.category) ? query.category : undefined,
      search: query.search,
    });
    await withListingDeletionEligibility(items);
    return { items, meta: { page, limit, total } };
  },

  async listAdmin(query) {
    const { page, limit } = pageOptions(query);
    const status = LISTING_STATUSES.includes(query.status) ? query.status : undefined;
    const [items, total] = await listingRepository.listAdmin({
      page,
      limit,
      status,
    });
    await withListingDeletionEligibility(items);
    return { items, meta: { page, limit, total } };
  },

  async update(id, input, identity) {
    const listing = await requireOwnedListing(id, identity);
    await uploadService.assertOwnedReferences(identity, input.images, ['listing_image']);
    if (input.vehicleGrantRef) await requirePrivateReviewPhoto(identity.authId, input.vehicleGrantRef, 'vehicle_grant');
    if (listing.status === 'pending_review') {
      throw new AppError(
        'A listing cannot be edited while under review',
        409,
        'INVALID_LISTING_STATE',
      );
    }
    if (input.coordinates || input.locationDetails) requireListingPin(input, listing);
    const normalizedInput = await withResolvedProductIdentity(input, listing);
    if (input.coordinates !== undefined && input.locationDetails === undefined && listing.locationDetails) {
      // Compatibility clients may send only a pin. Never retain mismatched
      // private details or old GPS accuracy after changing that pin/address.
      if (input.coordinates === null || input.location !== undefined && input.location !== listing.location) {
        normalizedInput.locationDetails = null;
      } else {
        const details = listing.locationDetails.toObject();
        delete details.accuracyMeters;
        normalizedInput.locationDetails = { ...details, coordinates: input.coordinates, source: 'map' };
      }
    }
    if (input.location !== undefined && input.location !== listing.location && input.coordinates === undefined) {
      normalizedInput.coordinates = null; // Do not retain an old pin after manual location edits.
    }
    listing.set(listingInput({
      ...normalizedInput,
      listingType: listing.listingType,
    }));
    // Edited photos/category/condition must never inherit an old automated result.
    listing.itemVerification = undefined;
    if (input.vehicleGrantRef !== undefined || input.category !== undefined || input.subcategory !== undefined) listing.vehicleGrantReview = undefined;
    if (listing.status === 'active' || listing.status === 'rejected') {
      listing.status = 'draft';
      listing.moderationReason = '';
    }
    await listing.save();
    if (input.locationDetails) await rememberLocationAfterSave(identity.authId, listing.locationDetails, 'Pickup');
    return listing;
  },

  async submit(id, identity) {
    const listing = await requireOwnedListing(id, identity, { verifiedIdentity: true });
    if (!['draft', 'rejected'].includes(listing.status)) {
      throw new AppError(
        'Only draft or rejected listings can be submitted',
        409,
        'INVALID_LISTING_STATE',
      );
    }
    assertListingReadyToSubmit(listing);
    requireVehicleGrant(listing);
    if (needsVehicleGrant(listing)) await requirePrivateReviewPhoto(identity.authId, listing.vehicleGrantRef, 'vehicle_grant');
    if (listing.listingType === 'physical' && listing.images.length < 3) {
      throw new AppError(
        'At least three item images are required before submission',
        400,
        'ITEM_IMAGES_REQUIRED',
      );
    }
    if (listing.listingType === 'physical') {
      const images = await uploadService.readOwnedReferences(
        identity,
        listing.images,
        ['listing_image'],
      );
      listing.itemVerification = await aiClient.verifyItem({
        images,
        category: listing.category,
        subcategory: listing.subcategory,
        condition: listing.condition,
        listingType: listing.listingType,
        productType: await catalogItemType(listing),
      });
      listing.itemVerificationHistory.push({
        checkedAt: new Date(),
        images: [...listing.images],
        category: listing.category,
        subcategory: listing.subcategory,
        condition: listing.condition,
        result: listing.itemVerification,
      });
      if (
        env.aiEnforcementMode === 'strict' &&
        !['approved', 'approved_candidate'].includes(listing.itemVerification.outcome)
      ) {
        await listing.save();
        throw new AppError(
          'Item verification must pass before submission',
          409,
          'ITEM_VERIFICATION_REQUIRED',
          listing.itemVerification,
        );
      }
    }
    listing.status = 'pending_review';
    listing.moderationReason = '';
    await listing.save();
    // Optional cloud assistance cannot turn a successful submission into a failed write.
    await enqueueItemVision(listing).catch(() => console.warn('Item photo review could not be queued; administrator review remains available.'));
    return listing;
  },

  async deactivate(id, identity) {
    const listing = await requireOwnedListing(id, identity);
    listing.status = 'inactive';
    await listing.save();
    return listing;
  },

  async moderate(id, status, reason, identity, vehicleGrantReviewed) {
    const listing = await listingRepository.findById(id);
    if (!listing || listing.deletedAt) throw new AppError('Listing not found', 404, 'NOT_FOUND');
    if (listing.status !== 'pending_review') {
      throw new AppError(
        'Only pending listings can be moderated',
        409,
        'INVALID_LISTING_STATE',
      );
    }
    if (status === 'rejected' && !reason?.trim()) {
      throw new AppError('A rejection reason is required', 400, 'REASON_REQUIRED');
    }
    if (status === 'active') {
      requireVehicleGrant(listing);
      if (needsVehicleGrant(listing)) {
        await requirePrivateReviewPhoto(listing.ownerId, listing.vehicleGrantRef, 'vehicle_grant');
        if (vehicleGrantReviewed !== true) throw new AppError('Review the vehicle registration document before approval.', 409, 'VEHICLE_GRANT_REVIEW_REQUIRED');
        listing.vehicleGrantReview = { reference: listing.vehicleGrantRef, reviewedBy: identity.authId, reviewedAt: new Date() };
      }
      const owner = await UserModel.findOne({ authId: listing.ownerId });
      if (!owner || owner.accountStatus !== 'active') {
        throw new AppError('The Owner account must be active before publishing this listing', 403, 'OWNER_ACCOUNT_RESTRICTED');
      }
      assertMarketplaceIdentity(owner, 'publish_listing', listing.category);
      listing.verified = true;
    }
    listing.status = status;
    listing.moderationReason = status === 'rejected' ? reason.trim() : '';
    await listing.validate();
    const updated = await ListingModel.findOneAndUpdate({ _id: listing._id, status: 'pending_review', updatedAt: listing.updatedAt, vehicleGrantRef: listing.vehicleGrantRef ?? null }, { $set: { status: listing.status, verified: listing.verified, moderationReason: listing.moderationReason, ...(listing.vehicleGrantReview && { vehicleGrantReview: listing.vehicleGrantReview.toObject() }) } }, { new: true, runValidators: true });
    if (!updated) throw new AppError('This listing changed. Refresh and review the current submission.', 409, 'STALE_LISTING_REVIEW');
    return updated;
  },

  async getAvailability(id) {
    const listing = await listingRepository.findPublicById(id);
    if (!listing) throw new AppError('Listing not found', 404, 'NOT_FOUND');
    const [manualRecord, occupiedBookings] = await Promise.all([
      listingRepository.findAvailability(listing.publicId),
      listingRepository.findBookingUnavailableRanges(listing.publicId),
    ]);
    return availabilityPayload(listing, manualRecord, occupiedBookings);
  },

  async setAvailability(id, input, identity) {
    const context = await requireOwnedListing(id, identity);
    return withOperationLock('listing-decision', context.publicId, async ensureOwned => {
      const listing = await requireOwnedListing(id, identity);
      const unavailableRanges = (input.unavailableRanges ?? []).map((range) =>
        listing.listingType === 'physical'
          ? {
              ...range,
              start: physicalRentalDate(range.start),
              end: physicalRentalDate(range.end),
            }
          : range,
      );
      const previous = await listingRepository.findAvailability(listing.publicId);
      const data = {
        unavailableRanges,
        weeklyHours: listing.listingType === 'service' ? input.weeklyHours ?? [] : [],
        minimumNoticeHours: input.minimumNoticeHours ?? previous?.minimumNoticeHours ?? 0,
        bufferHours: input.bufferHours ?? previous?.bufferHours ?? 0,
      };
      await ensureOwned();
      return listingRepository.saveAvailability(
        listing.publicId,
        identity.authId,
        data,
      );
    });
  },

  async setPromotion(id, input, identity) {
    const listing = await requireOwnedListing(id, identity);
    listing.promotion = {
      enabled: input.enabled ?? true,
      label: input.label,
      discountPercent: input.discountPercent,
      startsAt: input.startsAt,
      endsAt: input.endsAt,
    };
    listing.promoted = input.enabled ?? true;
    await listing.save();
    return listing;
  },

  async clearPromotion(id, identity) {
    const listing = await requireOwnedListing(id, identity);
    listing.promotion = undefined;
    listing.promoted = false;
    await listing.save();
    return listing;
  },

  async setBundle(id, input, identity) {
    const listing = await requireOwnedListing(id, identity);
    if (listing.listingType !== 'physical') {
      throw new AppError(
        'Only physical items can use bundles',
        400,
        'INVALID_BUNDLE_TYPE',
      );
    }
    const listingIds = [...new Set(input.listingIds)];
    if (!listingIds.includes(listing.publicId)) {
      throw new AppError(
        'Bundle must include the selected listing',
        400,
        'INVALID_BUNDLE',
      );
    }
    const ownedItems = await ListingModel.find({
      publicId: { $in: listingIds },
      ownerId: identity.authId,
      listingType: 'physical',
      status: 'active',
    }).select('publicId');
    if (ownedItems.length !== listingIds.length) {
      throw new AppError(
        'Every bundle item must be an active physical listing owned by you',
        400,
        'INVALID_BUNDLE_ITEMS',
      );
    }
    listing.bundleOffer = {
      active: input.active ?? true,
      title: input.title,
      listingIds,
      discountPercent: input.discountPercent,
    };
    await listing.save();
    return listing;
  },

  async clearBundle(id, identity) {
    const listing = await requireOwnedListing(id, identity);
    listing.bundleOffer = undefined;
    await listing.save();
    return listing;
  },
};
