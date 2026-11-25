import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { mkdtemp, rm, access } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { MongoMemoryServer } from 'mongodb-memory-server';
import { JsonRpcProvider, Contract } from 'ethers';
import { connectDatabase, disconnectDatabase } from '../src/config/database.js';
import { env } from '../src/config/env.js';
import { createServiceProofAdapter } from '../src/integrations/serviceProofAdapter.js';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const require = createRequire(import.meta.url);
let ganache;
try {
  ganache = require(path.join(root, 'blockchain/node_modules/ganache'));
  await access(path.join(root, 'blockchain/artifacts/contracts/ServiceAgreementProof.sol/ServiceAgreementProof.json'));
} catch { ganache = null; }

test('service proof on an isolated chain: verification, duplicates, lost responses and chain reset',
  { skip: !ganache && 'Prepare blockchain dependencies and compile the proof contract first.' }, async () => {
    const mongo = await MongoMemoryServer.create();
    const directory = await mkdtemp(path.join(os.tmpdir(), 'renthub-service-proof-'));
    const server = ganache.server({ wallet: { deterministic: true }, chain: { chainId: 1337 }, logging: { quiet: true } });
    const previous = { mode: env.blockchainMode, url: env.ganacheRpcUrl };
    let provider;
    try {
      await connectDatabase(mongo.getUri());
      await server.listen(0, '127.0.0.1');
      env.blockchainMode = 'ganache';
      env.ganacheRpcUrl = `http://127.0.0.1:${server.address().port}`;
      provider = new JsonRpcProvider(env.ganacheRpcUrl, undefined, { cacheTimeout: -1 });
      const adapter = createServiceProofAdapter({ registryDirectory: directory });
      const proofKey = `0x${'1'.repeat(64)}`, digest = `0x${'2'.repeat(64)}`;
      const proof = await adapter.record({ proofKey, digest });
      assert.ok(await adapter.verify({ proof, proofKey, digest }));
      assert.equal((await adapter.record({ proofKey, digest })).lastTransactionHash, proof.lastTransactionHash);
      assert.equal(await provider.getBalance(proof.contractAddress), 0n);
      assert.equal(await adapter.verify({ proof, proofKey, digest: `0x${'3'.repeat(64)}` }), null);
      assert.equal(await adapter.verify({ proof: { ...proof, lastTransactionHash: `0x${'4'.repeat(64)}` }, proofKey, digest }), null);
      await assert.rejects(adapter.record({ proofKey, digest: `0x${'3'.repeat(64)}` }));
      const contract = new Contract(proof.contractAddress,
        ['event ProofRecorded(bytes32 indexed proofId, bytes32 digest)'], provider);
      assert.equal((await contract.queryFilter(contract.filters.ProofRecorded(proofKey))).length, 1);

      const secondKey = `0x${'5'.repeat(64)}`;
      await assert.rejects(adapter.record({ proofKey: secondKey, digest,
        onSubmitted: async () => { throw Error('Response lost after submission'); } }));
      const recovered = await adapter.record({ proofKey: secondKey, digest });
      assert.ok(await adapter.verify({ proof: recovered, proofKey: secondKey, digest }));
      assert.equal((await contract.queryFilter(contract.filters.ProofRecorded(secondKey))).length, 1);

      // A disconnected or restarted chain must never display old references as verified.
      env.blockchainMode = 'disabled';
      assert.equal(await adapter.verify({ proof, proofKey, digest }), null);
      env.blockchainMode = 'ganache';
      const snapshot = await provider.send('evm_snapshot', []);
      const thirdKey = `0x${'6'.repeat(64)}`;
      const third = await adapter.record({ proofKey: thirdKey, digest });
      await provider.send('evm_revert', [snapshot]);
      assert.equal(await adapter.verify({ proof: third, proofKey: thirdKey, digest }), null);
    } finally {
      provider?.destroy();
      env.blockchainMode = previous.mode; env.ganacheRpcUrl = previous.url;
      await server.close();
      await disconnectDatabase(); await mongo.stop();
      // directory is the exact dedicated mkdtemp result, never a project/storage path.
      await rm(directory, { recursive: true, force: true });
    }
  });
