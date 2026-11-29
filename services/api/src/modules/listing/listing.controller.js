import { ownedListing } from '../../core/location.js';
import { matchedData } from 'express-validator';
import { asyncHandler } from '../../core/asyncHandler.js';
import { created, ok } from '../../core/respond.js';
import { deleteListing, withListingDeletionEligibility } from './listingDeletion.js';
import { listingService } from './listing.service.js';
import { recommendationFeed } from './recommendationFeed.service.js';
import { itemVisionSummary } from './itemVision.service.js';

const bodyData = (req) => matchedData(req, { locations: ['body'] });

async function ownerResponse(document) {
  if (document.constructor.modelName === 'Listing' && !document.$locals.deleteEligibility) {
    await withListingDeletionEligibility([document]);
  }
  const value = ownedListing(document);
  if (document.listingType === 'physical') value.itemVisionReview = await itemVisionSummary(document, { checkConfiguration: false });
  return value;
}

export const listingController = {
  assess: asyncHandler(async (req, res) => ok(res, await ownerResponse(await listingService.assess(req.params.id, req.user)))),
  delete: asyncHandler(async (req, res) => ok(res, await deleteListing(req.params.id, req.user))),
  getOwned: asyncHandler(async (req, res) =>
    ok(res, await ownerResponse(await listingService.getOwned(req.params.id, req.user)))),
  searchSuggestions: asyncHandler(async(req,res)=>ok(res,await listingService.searchSuggestions(req.user,req.query))),
  recommendationFeed: asyncHandler(async (req, res) => ok(res, await recommendationFeed.home(req.user, req.query))),
  recordView: asyncHandler(async (req, res) => ok(res, await recommendationFeed.recordView(req.user, req.params.id))),
  complements: asyncHandler(async (req, res) => ok(res, await recommendationFeed.complements(req.user, req.params.id, req.query))),
  recommended: asyncHandler(async (req, res) =>
    ok(res, await listingService.recommended(req.user, req.query)),
  ),
  recommendPrice: asyncHandler(async (req, res) =>
    ok(res, await listingService.recommendPrice(bodyData(req), req.user)),
  ),
  list: asyncHandler(async (req, res) => {
    const result = await listingService.list(req.query);
    return ok(res, result.items, result.meta);
  }),
  get: asyncHandler(async (req, res) =>
    ok(res, await listingService.get(req.params.id)),
  ),
  create: asyncHandler(async (req, res) =>
    created(res, await ownerResponse(await listingService.create(bodyData(req), req.user))),
  ),
  listMine: asyncHandler(async (req, res) => {
    const result = await listingService.listMine(req.user, req.query);
    return ok(res, result.items.map(item => ownedListing(item, { includeItemEvidence: false })), result.meta);
  }),
  listAdmin: asyncHandler(async (req, res) => {
    const result = await listingService.listAdmin(req.query);
    return ok(res, result.items.map(item => ownedListing(item, { includeItemEvidence: false })), result.meta);
  }),
  update: asyncHandler(async (req, res) =>
    ok(res, await ownerResponse(await listingService.update(req.params.id, bodyData(req), req.user))),
  ),
  submit: asyncHandler(async (req, res) =>
    ok(res, await ownerResponse(await listingService.submit(req.params.id, req.user))),
  ),
  deactivate: asyncHandler(async (req, res) =>
    ok(res, await ownerResponse(await listingService.deactivate(req.params.id, req.user))),
  ),
  getAvailability: asyncHandler(async (req, res) =>
    ok(res, await listingService.getAvailability(req.params.id)),
  ),
  setAvailability: asyncHandler(async (req, res) =>
    ok(
      res,
      await ownerResponse(await listingService.setAvailability(
        req.params.id,
        bodyData(req),
        req.user,
      )),
    ),
  ),
  setPromotion: asyncHandler(async (req, res) =>
    ok(
      res,
      await ownerResponse(await listingService.setPromotion(
        req.params.id,
        bodyData(req),
        req.user,
      )),
    ),
  ),
  clearPromotion: asyncHandler(async (req, res) =>
    ok(res, await ownerResponse(await listingService.clearPromotion(req.params.id, req.user))),
  ),
  setBundle: asyncHandler(async (req, res) =>
    ok(
      res,
      await ownerResponse(await listingService.setBundle(req.params.id, bodyData(req), req.user)),
    ),
  ),
  clearBundle: asyncHandler(async (req, res) =>
    ok(res, await ownerResponse(await listingService.clearBundle(req.params.id, req.user))),
  ),
  moderate: asyncHandler(async (req, res) =>
    ok(
      res,
      await ownerResponse(await listingService.moderate(
        req.params.id,
        req.body.status,
        req.body.reason,
        req.user,
        req.body.vehicleGrantReviewed,
      )),
    ),
  ),
};
