// An isolated, persistent localhost presentation database. Never opens the shared MongoDB URI.
import { randomBytes } from 'node:crypto';
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { MongoMemoryServer } from 'mongodb-memory-server';
import http from 'node:http';
import net from 'node:net';
import { Server } from 'socket.io';

const apiRoot = fileURLToPath(new URL('../..', import.meta.url));
const args = process.argv.slice(2);
if (args.some(a => !['--start'].includes(a)) || !args.includes('--start')) {
  throw new Error('Use node src/scripts/startLocalStorageDemo.js --start. This creates/reuses only the separate local presentation database.');
}
const workspace = path.join(apiRoot, '.data/local-storage-demo');
await mkdir(path.join(workspace, 'mongo'), { recursive: true });
let profile;
try { profile = JSON.parse(await readFile(path.join(workspace, 'private-profile.json'), 'utf8')); }
catch (error) {
  if (error.code !== 'ENOENT') throw error;
  profile = { secret: randomBytes(40).toString('base64url'), password: `Storage-${randomBytes(12).toString('hex')}!`,
    port: 3101, ownerEmail: 'storage-owner@example.test', renterEmail: 'storage-renter@example.test',
    adminEmail: 'storage-admin@example.test' };
  await writeFile(path.join(workspace, 'private-profile.json'), JSON.stringify(profile, null, 2), { flag: 'wx' });
}
// Do not open a second database process or touch another listener.
await new Promise((resolve, reject) => {
  const probe = net.createServer();
  probe.once('error', () => reject(new Error('Local storage demonstration port is occupied. Use the existing terminal or stop that demonstration normally before starting again. No process was stopped.')));
  probe.listen(profile.port, '127.0.0.1', () => probe.close(resolve));
});
await writeFile(path.join(workspace, 'empty.env'), '', { flag: 'a' });
Object.assign(process.env, {
  DOTENV_CONFIG_PATH: path.join(workspace, 'empty.env'), NODE_ENV: 'development', AUTH_MODE: 'local',
  LOCAL_JWT_SECRET: profile.secret, MONGODB_URI: 'mongodb://127.0.0.1:1/never-use-shared-data',
  STORAGE_PROVIDER: 'local', STORAGE_MODE: 'local', UPLOAD_DIRECTORY: path.join(workspace, 'files'),
  PORT: String(profile.port), EMAIL_MODE: 'disabled', FCM_MODE: 'disabled',
  BLOCKCHAIN_MODE: 'disabled', LIFECYCLE_JOBS_ENABLED: 'false', PRICE_SYNC_JOBS_ENABLED: 'false',
  GEMINI_ITEM_REVIEW_ENABLED: 'false', CATALOG_MODE: 'disabled',
  CORS_ORIGINS: 'http://localhost:4173,http://127.0.0.1:4173,http://localhost:8080',
});
const mongo = await MongoMemoryServer.create({ instance: { dbName: 'renthub_local_storage_demo',
  dbPath: path.join(workspace, 'mongo'), storageEngine: 'wiredTiger' } });
process.env.MONGODB_URI = mongo.getUri();
const { connectDatabase, disconnectDatabase } = await import('../config/database.js');
const { storageAdapter } = await import('../integrations/storageAdapter.js');
const { UserModel } = await import('../modules/user/user.model.js');
const { ListingModel } = await import('../modules/listing/listing.model.js');
const { uploadService } = await import('../modules/upload/upload.service.js');
const { hashPassword } = await import('../core/password.js');
await connectDatabase(mongo.getUri());
await storageAdapter.verify({ writeProbe: true });
const users = [['owner', profile.ownerEmail, ['renter', 'owner']],
  ['renter', profile.renterEmail, ['renter', 'owner']], ['admin', profile.adminEmail, ['admin']]];
for (const [role, email, roles] of users) {
  const authId = `u-local-storage-${role}`;
  if (!await UserModel.exists({ authId })) await UserModel.create({ authId, email,
    displayName: `Storage Demo ${role[0].toUpperCase() + role.slice(1)}`, roles, activeRole: role,
    passwordHash: await hashPassword(profile.password), accountStatus: 'active' });
}
const dataRoot = path.resolve(apiRoot, '../ai/.data/characteristics-review-v2');
let pack, reviewed;
let managedCatalogue = false;
try { managedCatalogue = JSON.parse(await readFile(path.join(workspace, 'catalogue-state.json'), 'utf8')).managed === true; }
catch (error) { if (error.code !== 'ENOENT') throw error; }
const definitions = managedCatalogue ? [] : [
  ['headphones', 'Headphones', 'Devices', 'Audio', 8],
  ['laptop', 'Laptop', 'Devices', 'Computers', 20],
  ['garment', 'Clothing', 'Clothing', 'Other clothing', 5],
];
const manifest = [];
for (const [kind, title, category, subcategory, dailyPrice] of definitions) {
  const publicId = `l-local-storage-${kind}`;
  let listing = await ListingModel.findOne({ publicId });
  if (!listing) {
    if (!pack) {
      try {
        pack = JSON.parse(await readFile(path.join(dataRoot, 'pack.json'), 'utf8'));
        const review = JSON.parse(await readFile(path.join(dataRoot, 'agent-review.json'), 'utf8'));
        reviewed = new Map(review.records.filter(r => r.decision === 'reviewed').map(r => [r.review_id, r]));
      } catch (error) {
        await disconnectDatabase(); await mongo.stop({ doCleanup: false });
        throw new Error('First-time photo preparation needs the existing reviewed public-photo pack. Existing local files and database were preserved.', { cause: error });
      }
    }
    const images = [];
    const rows = pack.records.filter(r => r.stage === 'agent' && reviewed.get(r.review_id)?.object === kind).slice(0, 3);
    for (const row of rows) {
      const bytes = await readFile(path.join(dataRoot, 'agent', row.path));
      const asset = await uploadService.create({ authId: 'u-local-storage-owner' }, 'listing_image',
        { buffer: bytes, size: bytes.length, originalname: `${kind}.jpg` });
      images.push(`upload://${asset.publicId}`);
    }
    listing = await ListingModel.create({ publicId, ownerId: 'u-local-storage-owner', ownerName: 'Storage Demo Owner',
      title: `${title} — local presentation`, description: 'Isolated presentation listing using reviewed public-source photographs. Example charges and condition; not clean pricing or rental-history evidence.',
      category, subcategory, listingType: 'physical', sourceType: 'demo_seed', dailyPrice,
      condition: 'Good', location: 'George Town, Penang', state: 'Penang', fulfilmentMethods: ['pickup'],
      images, status: 'active', verified: false });
  }
  manifest.push({ listingId: listing.publicId, title: listing.title, images: listing.images });
}
if (managedCatalogue) {
  for (const listing of await ListingModel.find({ deletedAt: null })) {
    manifest.push({ listingId: listing.publicId, title: listing.title, images: listing.images });
  }
}
const { app } = await import('../app.js');
const { registerSocket } = await import('../socket/registerSocket.js');
const { env } = await import('../config/env.js');
const server = http.createServer(app);
const io = new Server(server, { cors: { origin: env.corsOrigins } });
registerSocket(io);
server.listen(profile.port, '127.0.0.1', () => console.log(`Isolated local-storage demo ready on ${profile.port}. Private credentials: .data/local-storage-demo/private-profile.json`));
await writeFile(path.join(workspace, 'manifest.json'), JSON.stringify({ purpose: 'isolated_storage_demonstration',
  sharedDatabaseOpened: false, catalogueVersion: managedCatalogue ? 'local-presentation-v2' : 'initial-storage-v1',
  localMongoUri: mongo.getUri(), port: profile.port, listings: manifest }, null, 2));
let stopping = false;
async function stop() {
  if (stopping) return; stopping = true;
  io.disconnectSockets(true);
  io.close(async () => { await disconnectDatabase(); await mongo.stop({ doCleanup: false }); process.exit(0); });
}
process.on('SIGINT', stop); process.on('SIGTERM', stop);
