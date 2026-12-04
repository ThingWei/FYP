import express from 'express';
import cors from 'cors';
import helmet from 'helmet';
import morgan from 'morgan';
import { databaseHealth } from './config/database.js';
import { env } from './config/env.js';
import { audit } from './middleware/audit.js';
import { errorHandler, notFound } from './middleware/errorHandler.js';
import { userModule } from './modules/user/index.js';
import { listingModule } from './modules/listing/index.js';
import { bookingModule } from './modules/booking/index.js';
import { paymentModule } from './modules/payment/index.js';
import { rentalModule } from './modules/rental/index.js';
import { communicationModule } from './modules/communication/index.js';
import { reviewModule } from './modules/review/index.js';
import { disputeModule } from './modules/dispute/index.js';
import { loyaltyModule } from './modules/loyalty/index.js';
import { adminModule } from './modules/admin/index.js';
import { uploadModule } from './modules/upload/index.js';
import { catalogModule } from './modules/catalog/index.js';
import { mapsRouter } from './modules/maps/maps.routes.js';

morgan.token('safe-path', (req) => req.path);
export const app = express();
const apiCapabilities = ['product-catalog-v1', 'mykad-capture-validation-v1', 'mykad-readability-pair-v1', 'mykad-screen-account-binding-v1', 'mykad-current-draft-pair-v1', 'mykad-bidirectional-capture-pair-v1', 'driving-licence-ocr-review-v1', 'mandatory-identity-access-v1', 'listing-maps-push-status-v1', 'precise-locations-v1'];
apiCapabilities.push('recommendation-feed-v2');
apiCapabilities.push('listing-delivery-fees-v1');
apiCapabilities.push('notification-targets-v1');
apiCapabilities.push('pricing-daily-baseline-v1');
apiCapabilities.push('pricing-suitability-v1');
apiCapabilities.push('evidence-led-product-selection-v1');
apiCapabilities.push('admin-record-details-v1');
apiCapabilities.push('trust-profile-v1');
apiCapabilities.push('user-records-messaging-v2');
apiCapabilities.push('renter-handover-ack-v1');
apiCapabilities.push('service-agreement-proof-v1', 'return-appointment-deadline-v1');
apiCapabilities.push('distance-delivery-quotes-v1');
apiCapabilities.push('review-evidence-appointments-v1');
apiCapabilities.push('admin-item-photo-assessment-v3', 'conditional-listing-deletion-v1', 'admin-case-workspace-v1');
apiCapabilities.push('item-gemini-opt-in-v1');
apiCapabilities.push('provider-aware-protected-storage-v1');
const storageStatus = () => ({ provider: env.storageMode, localReadsAuthenticated: true,
  remoteReadsEnabled: env.storageMode !== 'local',
  remoteHost: (() => { try { return new URL(env.supabaseUrl).hostname; } catch { return null; } })() });
app.use(
  helmet(),
  cors({ origin: env.corsOrigins }),
  express.json({ limit: '2mb' }),
  morgan(':method :safe-path :status :response-time ms'),
  audit,
);
const api = express.Router();
api.use('/maps', mapsRouter);
api.get('/health', (_req, res) =>
  res.json({
    success: true,
    data: { status: 'ok', capabilities: apiCapabilities, storage: storageStatus(), itemPhotoReview: { enabled: env.geminiItemReviewEnabled, contract: 'renthub-item-vision-v3' } },
  }),
);
api.get('/ready', (_req, res) => {
  const database = databaseHealth();
  const ready = database.status === 'up';
  return res.status(ready ? 200 : 503).json({
    success: ready,
    data: {
      status: ready ? 'ready' : 'not_ready',
      database,
      capabilities: apiCapabilities,
      storage: storageStatus(),
      itemPhotoReview: { enabled: env.geminiItemReviewEnabled, contract: 'renthub-item-vision-v3' },
    },
  });
});
for (const [path, module] of Object.entries({
  users: userModule,
  listings: listingModule,
  bookings: bookingModule,
  payments: paymentModule,
  rentals: rentalModule,
  messages: communicationModule,
  reviews: reviewModule,
  disputes: disputeModule,
  rewards: loyaltyModule,
  admin: adminModule,
  uploads: uploadModule,
  catalog: catalogModule,
})) {
  api.use(`/${path}`, module.router);
}
app.use('/api/v1', api);
app.use(notFound);
app.use(errorHandler);

