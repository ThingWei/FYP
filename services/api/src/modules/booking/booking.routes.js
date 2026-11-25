import { Router } from 'express';
import { query, body } from 'express-validator';
import { authenticate, authorize } from '../../middleware/auth.js';
import { validate } from '../../middleware/validate.js';
import { bookingController } from './booking.controller.js';
import {
  bookingIdValidation,
  cancellationValidation,
  createBookingValidation,
  decisionValidation,
  listBookingsValidation,
} from './booking.validation.js';

export const bookingRouter = Router();
bookingRouter.get('/agreement-terms', authenticate, query('listingType').isIn(['physical', 'service']), validate, bookingController.terms);
bookingRouter.get('/:id/agreement', authenticate, bookingIdValidation, validate, bookingController.agreement);
bookingRouter.post('/:id/agreement/proof', authenticate, bookingIdValidation, validate, bookingController.requestAgreementProof);

bookingRouter.post(
  '/',
  authenticate,
  authorize('renter'),
  createBookingValidation,
  validate,
  bookingController.create,
);
bookingRouter.get(
  '/mine',
  authenticate,
  authorize('renter'),
  listBookingsValidation,
  validate,
  bookingController.listMine,
);
bookingRouter.get(
  '/owner',
  authenticate,
  authorize('owner'),
  listBookingsValidation,
  validate,
  bookingController.listOwner,
);
bookingRouter.get(
  '/admin',
  authenticate,
  authorize('admin'),
  listBookingsValidation,
  validate,
  bookingController.listAdmin,
);
bookingRouter.patch(
  '/:id/decision',
  authenticate,
  authorize('owner'),
  decisionValidation,
  validate,
  bookingController.decide,
);
bookingRouter.post(
  '/:id/cancel',
  authenticate,
  authorize('renter'),
  cancellationValidation,
  validate,
  bookingController.cancel,
);
bookingRouter.patch('/:id/archive', authenticate, bookingIdValidation, body('archived').custom(value => typeof value === 'boolean'), validate, bookingController.archive);
bookingRouter.get('/:id/locations', authenticate, bookingIdValidation, validate, bookingController.locations);
bookingRouter.get(
  '/:id',
  authenticate,
  bookingIdValidation,
  validate,
  bookingController.get,
);
