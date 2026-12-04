import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { validateEnv } from '../src/config/env.js';

const valid = {
  port: 3000,
  mongoUri: 'mongodb://localhost:27017/renthub',
  authMode: 'mock',
};

test('accepts valid mock-auth environment configuration', () => {
  assert.equal(validateEnv(valid), valid);
});

test('road routing stays optional and requires a safe OSRM base URL when enabled', () => {
  assert.equal(validateEnv({...valid,routingMode:'disabled'}).routingMode,'disabled');
  for(const osrmBaseUrl of ['', 'https://user:secret@example.test', 'https://route.example.test?key=secret', 'http://remote.example.test', 'file:///tmp/route']) {
    assert.throws(()=>validateEnv({...valid,routingMode:'osrm',osrmBaseUrl}),/OSRM_BASE_URL/);
  }
  for(const osrmBaseUrl of ['https://route.example.test/routed-car','http://127.0.0.1:5000']) {
    assert.equal(validateEnv({...valid,routingMode:'osrm',osrmBaseUrl}).osrmBaseUrl,osrmBaseUrl);
  }
});

test('requires Auth0 settings when Auth0 mode is enabled', () => {
  assert.throws(
    () => validateEnv({ ...valid, authMode: 'auth0' }),
    /AUTH0_ISSUER_BASE_URL is required/,
  );
});

test('requires a strong signing secret for local authentication', () => {
  assert.throws(
    () => validateEnv({ ...valid, authMode: 'local', localJwtSecret: 'short' }),
    /LOCAL_JWT_SECRET must contain at least 32 characters/,
  );
  const local = {
    ...valid,
    authMode: 'local',
    localJwtSecret: 'a-local-jwt-secret-with-32-characters',
  };
  assert.equal(validateEnv(local), local);
});

test('hybrid authentication requires both local and Auth0 settings', () => {
  assert.throws(
    () => validateEnv({ ...valid, authMode: 'hybrid' }),
    /AUTH0_ISSUER_BASE_URL is required/,
  );
  const hybrid = {
    ...valid,
    authMode: 'hybrid',
    authIssuer: 'https://tenant.example.com/',
    authAudience: 'https://api.renthub.local',
    localJwtSecret: 'a-hybrid-jwt-secret-with-32-characters',
  };
  assert.equal(validateEnv(hybrid), hybrid);
});

test('rejects mock authentication in production', () => {
  assert.throws(
    () => validateEnv({ ...valid, nodeEnv: 'production' }),
    /AUTH_MODE=mock is not allowed in production/,
  );
});

test('requires Supabase server settings in Supabase storage mode', () => {
  assert.throws(
    () => validateEnv({ ...valid, storageMode: 'supabase' }),
    /SUPABASE_URL is required/,
  );

  const supabase = {
    ...valid,
    storageMode: 'supabase',
    supabaseUrl: 'https://project-ref.supabase.co',
    supabaseSecretKey: 'server-only-secret',
    supabaseStorageBucket: 'renthub-files',
  };
  assert.equal(validateEnv(supabase), supabase);
});

test('accepts Supabase as production storage', () => {
  const production = {
    ...valid,
    nodeEnv: 'production',
    authMode: 'local',
    localJwtSecret: 'a-production-jwt-secret-with-32-characters',
    storageMode: 'supabase',
    supabaseUrl: 'https://project-ref.supabase.co',
    supabaseSecretKey: 'server-only-secret',
    supabaseStorageBucket: 'renthub-files',
  };
  assert.equal(validateEnv(production), production);
});

test('rejects demo recommendation interactions in production', () => {
  assert.throws(
    () => validateEnv({
      ...valid,
      nodeEnv: 'production',
      authMode: 'local',
      localJwtSecret: 'a-production-jwt-secret-with-32-characters',
      storageMode: 'supabase',
      supabaseUrl: 'https://project-ref.supabase.co',
      supabaseSecretKey: 'server-only-secret',
      supabaseStorageBucket: 'renthub-files',
      recommendationIncludeDemoSeed: true,
    }),
    /RECOMMENDATION_INCLUDE_DEMO_SEED must be false in production/,
  );
});

test('rejects an OpenStreetMap request interval below one second', () => {
  assert.throws(
    () =>
      validateEnv({
        ...valid,
        mapsMode: 'openstreetmap',
        openStreetMapNominatimUrl: 'https://nominatim.openstreetmap.org',
        openStreetMapUserAgent: 'RentHub/1.0',
        openStreetMapMinIntervalMs: 500,
      }),
    /OPENSTREETMAP_MIN_INTERVAL_MS must be an integer of at least 1000/,
  );
});


test('verification photo limit is bounded independently from normal uploads', () => {
  for (const maxVerificationUploadBytes of [NaN, Infinity, -1, 1023, 1.5, 41 * 1024 * 1024]) {
    assert.throws(() => validateEnv({...valid,maxVerificationUploadBytes}),/MAX_VERIFICATION_UPLOAD_BYTES/);
  }
  assert.equal(validateEnv({...valid,maxVerificationUploadBytes:20*1024*1024}).maxVerificationUploadBytes,20*1024*1024);
});


test('STORAGE_PROVIDER takes precedence while legacy STORAGE_MODE remains compatible', () => {
  const modulePath = new URL('../src/config/env.js', import.meta.url).href;
  for (const [provider, legacy, expected] of [['local', 'supabase', 'local'], ['supabase', 'local', 'supabase'], [null, 'supabase', 'supabase'], [null, null, 'local']]) {
    const config = { ...process.env, DOTENV_CONFIG_PATH: fileURLToPath(new URL('./absent-storage-test.env', import.meta.url)) };
    delete config.STORAGE_PROVIDER; delete config.STORAGE_MODE;
    if (provider) config.STORAGE_PROVIDER = provider;
    if (legacy) config.STORAGE_MODE = legacy;
    const child = spawnSync(process.execPath, ['--input-type=module', '-e', `import {env} from '${modulePath}'; process.stdout.write(env.storageMode);`], {env:config, encoding:'utf8'});
    assert.equal(child.status, 0);
    assert.equal(child.stdout, expected);
  }
});
