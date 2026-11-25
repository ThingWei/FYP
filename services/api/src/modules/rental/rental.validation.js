import { textInput } from '../../core/inputValidation.js';
import { numericInput, wholeInput, moneyInput } from '../../core/inputValidation.js';
import { body, param, query } from 'express-validator';
import { RENTAL_STATUSES } from './rental.model.js';
import { isUploadReference } from '../../core/uploadReference.js';

const rentalId = param('id').custom(textInput).bail().trim()
  .matches(
    /^(?:[a-f\d]{24}|RH-(?:RNT|BKG|SVC)-\d{4}-[A-Z0-9]+)$/i,
  )
  .withMessage('Invalid rental identifier');

const evidenceFields = [
  body('condition').custom(textInput).bail().trim().isLength({ min: 2, max: 120 }),
  body('notes').optional().custom(textInput).bail().trim().isLength({ max: 1000 }),
  body('evidence').isArray({ min: 1, max: 10 }),
  body('evidence.*').custom(textInput).bail().trim()
    .custom((value) => isUploadReference(value))
    .withMessage('Each item must reference an uploaded evidence file'),
];

export const rentalIdValidation = [rentalId];

export const listRentalsValidation = [
  query('attention').optional().isIn(['overdue']).custom((value, { req }) => {
    if (req.path !== '/owner') throw new Error('Attention filters apply to Owner orders only');
    return true;
  }),
  query('page').optional().custom(wholeInput).bail().isInt({ min: 1 }),
  query('limit').optional().custom(wholeInput).bail().isInt({ min: 1, max: 100 }),
  query('status').optional().isIn(RENTAL_STATUSES),
  query('bookingIds').optional().custom(textInput).bail().custom(value => {
    const ids=value.split(',');
    if(!ids.length || ids.length>50 || ids.some(id=>!/^RH-(?:BKG|SVC)-\d{4}-[A-Z0-9]+$/i.test(id)))throw new Error('Invalid booking references');
    return true;
  }),
];

export const handoverValidation = [rentalId, ...evidenceFields];
export const handoverAcknowledgementValidation = [rentalId, body('handoverId').isUUID(4)];
export const nonCollectionValidation = [rentalId, body('handoverId').isUUID(4),
  body('confirmedNotHandedOver').custom(value => value === true).withMessage('Confirm the item was not handed over')];
export const returnSubmissionValidation = [rentalId, ...evidenceFields];

export const extensionRequestValidation = [
  rentalId,
  body('requestedEndDate').isISO8601({ strict: true }),
  body('reason').custom(textInput).bail().trim().isLength({ min: 3, max: 500 }),
];

export const extensionDecisionValidation = [
  rentalId,
  body('extensionId').optional().isString().matches(/^EXT-[a-f0-9-]{36}$/i),
  body('status').isIn(['approved', 'rejected']),
  body('reason').optional().custom(textInput).bail().trim().isLength({ max: 500 }),
];

export const extensionPaymentValidation = [
  rentalId,
  body('extensionId').isString().matches(/^EXT-[a-f0-9-]{36}$/i),
  body('method').isIn(['card', 'fpx', 'wallet']),
  body('simulationOutcome').isIn(['success', 'declined']),
  body('idempotencyKey').custom(textInput).bail().trim().isLength({ min: 8, max: 100 }).matches(/^[a-zA-Z0-9:_-]+$/),
];

export const returnConfirmationValidation = [
  rentalId,
  body('condition').custom(textInput).bail().trim().isLength({ min: 2, max: 120 }),
  body('notes').optional().custom(textInput).bail().trim().isLength({ max: 1000 }),
  body('depositDeduction').custom(moneyInput).bail().isFloat({ min: 0 }).toFloat(),
];
