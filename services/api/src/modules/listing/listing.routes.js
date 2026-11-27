import { Router } from 'express';
import { authenticate, authorize } from '../../middleware/auth.js';
import { validate } from '../../middleware/validate.js';
import { listingController } from './listing.controller.js';
import { query } from 'express-validator';
import { textInput } from '../../core/inputValidation.js';
import { LISTING_CATEGORIES } from './listing.model.js';
import {
  availabilityValidation,
  bundleValidation,
  createListingValidation,
  listingIdValidation,
  listListingsValidation,
  listMineValidation,
  moderationValidation,
  priceRecommendationValidation,
  promotionValidation,
  recommendationValidation,
  updateListingValidation,
} from './listing.validation.js';

export const listingRouter = Router();
listingRouter.get('/search-suggestions',authenticate,authorize('renter'),query('q').custom(textInput).bail().trim().isLength({min:2,max:100}),query('category').optional().isIn(LISTING_CATEGORIES),validate,listingController.searchSuggestions);
listingRouter.get('/recommendation-feed', authenticate, authorize('renter'), recommendationValidation, validate, listingController.recommendationFeed);
listingRouter.post('/:id/views', authenticate, authorize('renter'), listingIdValidation, validate, listingController.recordView);
listingRouter.get('/:id/complements', authenticate, authorize('renter'), listingIdValidation, recommendationValidation, validate, listingController.complements);

listingRouter.get(
  '/recommended',
  authenticate,
  authorize('renter'),
  recommendationValidation,
  validate,
  listingController.recommended,
);
listingRouter.post(
  '/price-recommendation',
  authenticate,
  authorize('owner'),
  priceRecommendationValidation,
  validate,
  listingController.recommendPrice,
);

listingRouter.get(
  '/',
  listListingsValidation,
  validate,
  listingController.list,
);
listingRouter.get(
  '/owner/mine',
  authenticate,
  authorize('owner'),
  listMineValidation,
  validate,
  listingController.listMine,
);
listingRouter.get(
  '/admin',
  authenticate,
  authorize('admin'),
  listMineValidation,
  validate,
  listingController.listAdmin,
);
listingRouter.get('/owner/:id', authenticate, authorize('owner'), listingIdValidation, validate, listingController.getOwned);
listingRouter.post('/:id/assessment', authenticate, authorize('owner'), listingIdValidation, validate, listingController.assess);
listingRouter.post(
  '/',
  authenticate,
  authorize('owner'),
  createListingValidation,
  validate,
  listingController.create,
);
listingRouter.patch(
  '/:id/moderation',
  authenticate,
  authorize('admin'),
  moderationValidation,
  validate,
  listingController.moderate,
);
listingRouter.put(
  '/:id/availability',
  authenticate,
  authorize('owner'),
  availabilityValidation,
  validate,
  listingController.setAvailability,
);
listingRouter.get(
  '/:id/availability',
  listingIdValidation,
  validate,
  listingController.getAvailability,
);
listingRouter.put(
  '/:id/promotion',
  authenticate,
  authorize('owner'),
  promotionValidation,
  validate,
  listingController.setPromotion,
);
listingRouter.delete(
  '/:id/promotion',
  authenticate,
  authorize('owner'),
  listingIdValidation,
  validate,
  listingController.clearPromotion,
);
listingRouter.put(
  '/:id/bundle',
  authenticate,
  authorize('owner'),
  bundleValidation,
  validate,
  listingController.setBundle,
);
listingRouter.delete(
  '/:id/bundle',
  authenticate,
  authorize('owner'),
  listingIdValidation,
  validate,
  listingController.clearBundle,
);
listingRouter.post(
  '/:id/submit',
  authenticate,
  authorize('owner'),
  listingIdValidation,
  validate,
  listingController.submit,
);
listingRouter.post('/:id/delete', authenticate, authorize('owner'), listingIdValidation, validate, listingController.delete);
listingRouter.delete(
  '/:id',
  authenticate,
  authorize('owner'),
  listingIdValidation,
  validate,
  listingController.deactivate,
);
listingRouter.patch(
  '/:id',
  authenticate,
  authorize('owner'),
  updateListingValidation,
  validate,
  listingController.update,
);
listingRouter.get(
  '/:id',
  listingIdValidation,
  validate,
  listingController.get,
);
