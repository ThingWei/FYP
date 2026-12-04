// Explicit replacement of listings in the isolated storage demonstration only.
// Never accepts a database URI and never loads the normal API .env.
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import mongoose from 'mongoose';

const apiRoot = fileURLToPath(new URL('../..', import.meta.url));
const workspace = path.join(apiRoot, '.data/local-storage-demo');
const args = process.argv.slice(2);
if (args.some(a => a !== '--apply') || args.length > 1) throw new Error('Use [--apply]. No database or directory override is allowed.');
const manifest = JSON.parse(await readFile(path.join(workspace, 'manifest.json'), 'utf8'));
if (manifest.purpose !== 'isolated_storage_demonstration' || manifest.sharedDatabaseOpened !== false || manifest.port !== 3101 ||
    !/^mongodb:\/\/127\.0\.0\.1:\d+\/$/.test(manifest.localMongoUri)) throw new Error('Not the isolated storage demonstration. Nothing changed.');
Object.assign(process.env, { DOTENV_CONFIG_PATH: path.join(workspace, 'empty.env'), NODE_ENV: 'development', AUTH_MODE: 'local',
  STORAGE_PROVIDER: 'local', STORAGE_MODE: 'local', UPLOAD_DIRECTORY: path.join(workspace, 'files'),
  MONGODB_URI: manifest.localMongoUri });
const { ListingModel } = await import('../modules/listing/listing.model.js');
const { UserModel } = await import('../modules/user/user.model.js');
const { uploadService } = await import('../modules/upload/upload.service.js');
const { approximatePoint } = await import('../core/location.js');
const { storageAdapter } = await import('../integrations/storageAdapter.js');
const data = JSON.parse(await readFile(new URL('data/localPresentationListings.json', import.meta.url), 'utf8'));
await mongoose.connect(manifest.localMongoUri, { serverSelectionTimeoutMS: 5000 });
try {
  const options = await mongoose.connection.db.admin().command({ getCmdLineOpts: 1 });
  if (path.resolve(options.parsed?.storage?.dbPath ?? '') !== path.resolve(workspace, 'mongo')) {
    throw new Error('Database directory does not match the separate demonstration. Nothing changed.');
  }
  const owner = await UserModel.findOne({ authId: 'u-local-storage-owner', email: 'storage-owner@example.test' });
  if (!owner || !owner.roles.includes('owner')) throw new Error('Dedicated presentation Owner missing. Nothing changed.');
  const previous = await ListingModel.collection.find({}).toArray();
  if (previous.some(row => !row.ownerId?.startsWith('u-local-storage-'))) throw new Error('Non-demonstration listings found. Nothing changed.');
  const ids = previous.map(row => row.publicId);
  for (const collection of ['bookings', 'rentals', 'reviews', 'disputes', 'claims']) {
    if (await mongoose.connection.db.collection(collection).countDocuments({ listingId: { $in: ids } })) {
      throw new Error('A previous listing has linked history. Replacement stopped to preserve it.');
    }
  }
  const coordinates = { latitude: 3.1487691, longitude: 101.6936377 };
  const planned = [];
  for (const row of data.records) {
    const imagePath = path.resolve(apiRoot, '.data', row.imageFile);
    if (!imagePath.startsWith(path.resolve(apiRoot, '.data') + path.sep)) throw new Error('Invalid photo path');
    const bytes = await readFile(imagePath);
    const service = row.category === 'Services';
    const listing = new ListingModel({
      publicId: `l-local-showcase-${row.slug}`, ownerId: owner.authId, ownerName: owner.displayName,
      title: row.title, description: row.description,
      category: row.category, subcategory: row.subcategory, listingType: service ? 'service' : 'physical',
      brand: row.brand ?? '', productModel: row.productModel ?? '', packageType: row.packageType ?? '',
      sourceType: 'demo_seed', status: 'active', verified: false, dailyPrice: row.dailyPrice,
      priceProvenance: { origin: 'owner_entered', independence: 'unverified', recordedAt: new Date() },
      priceUnit: row.priceUnit ?? 'day', condition: service ? undefined : 'Good',
      itemAgeYears: service ? undefined : row.category === 'Books' ? 3 : 2,
      securityDeposit: service ? 0 : Math.min(200, Math.ceil(row.dailyPrice * 2 / 5) * 5),
      fulfilmentMethods: service ? [] : ['pickup'], serviceDetails: row.serviceDetails,
      requiredLicenceClass: row.subcategory === 'Cars' ? 'D' : row.subcategory === 'Motorcycles' ? 'B2' : '',
      location: 'Dataran Merdeka, Kuala Lumpur', state: 'Kuala Lumpur', coordinates,
      locationDetails: { coordinates, displayAddress: 'Dataran Merdeka, Kuala Lumpur', city: 'Kuala Lumpur', state: 'Kuala Lumpur', source: 'map' },
      publicGeoPoint: approximatePoint(coordinates), images: [],
    });
    await listing.validate();
    planned.push({ listing, bytes, row });
  }
  if (planned.length !== 52 || new Set(planned.map(p => p.listing.publicId)).size !== 52) throw new Error('Invalid catalogue count or duplicate IDs');
  const summary = { version: data.version, previousListings: previous.length, replacementListings: planned.length,
    physicalListings: planned.filter(p => p.listing.listingType === 'physical').length,
    serviceListings: planned.filter(p => p.listing.listingType === 'service').length,
    physicalSubcategories: new Set(planned.filter(p => p.listing.listingType === 'physical').map(p => `${p.listing.category}/${p.listing.subcategory}`)).size,
    database: 'separate local presentation only', cloudRequests: 0, applied: args.includes('--apply') };
  if (!args.includes('--apply')) { console.log(JSON.stringify(summary)); }
  else {
    const folder = path.join(workspace, 'backups', new Date().toISOString().replaceAll(/[:.]/g, '-'));
    await mkdir(folder, { recursive: true });
    await writeFile(path.join(folder, 'listings.ejson'), mongoose.mongo.BSON.EJSON.stringify(previous), { flag: 'wx' });
    const result = [];
    for (const { listing, bytes, row } of planned) {
      const asset = await uploadService.create({ authId: owner.authId }, 'listing_image',
        { buffer: bytes, size: bytes.length, originalname: `${row.slug}.png` });
      listing.images = [`upload://${asset.publicId}`];
      await listing.validate();
      result.push({ document: listing.toObject(), imageKind: row.imageKind, originalImage: row.imageFile });
    }
    // Keep all previous files and upload references. Replace listing documents only.
    // On a failed insert, restore the exact previous documents from memory/backup.
    await ListingModel.collection.deleteMany({ _id: { $in: previous.map(row => row._id) } });
    try { await ListingModel.insertMany(result.map(row => row.document), { ordered: true }); }
    catch (error) {
      await ListingModel.collection.deleteMany({ _id: { $in: result.map(row => row.document._id) } });
      if (previous.length) await ListingModel.collection.insertMany(previous);
      throw error;
    }
    await writeFile(path.join(workspace, 'catalogue-state.json'), JSON.stringify({ version: data.version, managed: true }, null, 2));
    manifest.catalogueVersion = data.version;
    manifest.listings = result.map(({ document }) => ({ listingId: document.publicId, title: document.title, images: document.images }));
    await writeFile(path.join(workspace, 'manifest.json'), JSON.stringify(manifest, null, 2));
    await writeFile(path.join(folder, 'replacement.json'), JSON.stringify({ ...summary, listings: result.map(({ document, ...image }) =>
      ({ id: document.publicId, title: document.title, category: document.category, subcategory: document.subcategory,
        amount: document.dailyPrice, images: document.images, ...image })) }, null, 2));
    if (await ListingModel.countDocuments() !== planned.length) throw new Error('Unexpected final listing count');
    await storageAdapter.verify();
    console.log(JSON.stringify({ ...summary, backupDirectory: path.relative(apiRoot, folder), oldFilesPreserved: true }));
  }
} finally { await mongoose.disconnect(); }
