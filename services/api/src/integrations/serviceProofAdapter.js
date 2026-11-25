import { readFile, writeFile, mkdir, rename } from 'node:fs/promises';
import { createHash, randomUUID } from 'node:crypto';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { Contract, ContractFactory, JsonRpcProvider, FetchRequest, getCreateAddress } from 'ethers';
import { env } from '../config/env.js';
import { withOperationLock } from '../modules/booking/bookingRequestLock.js';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../../..');
const definition = () => readFile(path.join(root, 'blockchain/artifacts/contracts/ServiceAgreementProof.sol/ServiceAgreementProof.json'), 'utf8').then(JSON.parse);
const zero = `0x${'0'.repeat(64)}`;

export function createServiceProofAdapter({ registryDirectory } = {}) {
  async function connection() {
    if (env.blockchainMode !== 'ganache') throw new Error('disabled');
    const request = new FetchRequest(env.ganacheRpcUrl); request.timeout = 10000;
    const provider = new JsonRpcProvider(request, undefined, { cacheTimeout: -1 });
    try {
      if ((await provider.getNetwork()).chainId !== 1337n) throw new Error('wrong_network');
      return { provider, signer: await provider.getSigner(0), abi: (await definition()).abi };
    } catch (error) { provider.destroy(); throw error; }
  }
  async function readStored(chain, record, proofKey, digest) {
    if (!record?.contractAddress || await chain.provider.getCode(record.contractAddress) === '0x') return null;
    const contract = new Contract(record.contractAddress, chain.abi, chain.provider);
    if (await contract.registryVersion() !== 1n) return null;
    const saved = await contract.proofs(proofKey);
    if (saved.digest !== digest) return null;
    const receipt = record.lastTransactionHash && await chain.provider.getTransactionReceipt(record.lastTransactionHash);
    if (!receipt || receipt.status !== 1) return null;
    const matches = receipt.logs.some(log => {
      try { const event = contract.interface.parseLog(log);
        return log.address.toLowerCase() === record.contractAddress.toLowerCase() && event?.name === 'ProofRecorded' &&
          event.args.proofId === proofKey && event.args.digest === digest;
      } catch { return false; }
    });
    return matches ? { ...record, recordedAt: new Date(Number(saved.recordedAt) * 1000), blockNumber: receipt.blockNumber } : null;
  }
  async function registry(chain, ensureOwned) {
    const key = createHash('sha256').update(env.ganacheRpcUrl).digest('hex');
    const directory = registryDirectory ?? path.resolve(path.dirname(env.uploadDirectory), 'service-proof-registry');
    await mkdir(directory, { recursive: true });
    const file = path.join(directory, `${key}.json`);
    let saved;
    try { saved = JSON.parse(await readFile(file, 'utf8')); } catch (error) { if (error.code !== 'ENOENT') throw error; }
    const address = await chain.signer.getAddress();
    async function valid(target) {
      if (!target || await chain.provider.getCode(target) === '0x') return false;
      try { const c = new Contract(target, chain.abi, chain.provider);
        return await c.registryVersion() === 1n && (await c.backend()).toLowerCase() === address.toLowerCase();
      } catch { return false; }
    }
    if (await valid(saved?.address)) return new Contract(saved.address, chain.abi, chain.signer);
    const latestNonce = await chain.provider.getTransactionCount(address, 'latest');
    if (saved?.nonce != null && latestNonce <= saved.nonce) {
      if (saved.transactionHash && await chain.provider.getTransaction(saved.transactionHash)) {
        await chain.provider.waitForTransaction(saved.transactionHash, 1, 15000);
        if (await valid(saved.address)) return new Contract(saved.address, chain.abi, chain.signer);
        throw new Error('registry_pending');
      }
      const pendingNonce = await chain.provider.getTransactionCount(address, 'pending');
      if (pendingNonce > saved.nonce) throw new Error('registry_pending');
    } else saved = null;
    const nonce = saved?.nonce ?? await chain.provider.getTransactionCount(address, 'pending');
    saved = { nonce, address: getCreateAddress({ from: address, nonce }) };
    async function persist() {
      const temporary = `${file}.${randomUUID()}.tmp`;
      await writeFile(temporary, JSON.stringify(saved), { flag: 'wx', mode: 0o600 });
      await rename(temporary, file);
    }
    await persist(); // Deployment nonce/address are recoverable before submission.
    await ensureOwned();
    const factory = new ContractFactory(chain.abi, (await definition()).bytecode, chain.signer);
    const transaction = await chain.signer.sendTransaction({ ...await factory.getDeployTransaction(), nonce });
    saved.transactionHash = transaction.hash; await persist();
    const receipt = await chain.provider.waitForTransaction(transaction.hash, 1, 15000);
    if (receipt?.status !== 1 || !await valid(saved.address)) throw new Error('registry_unavailable');
    return new Contract(saved.address, chain.abi, chain.signer);
  }
  return {
    async verify({ proof, proofKey, digest }) {
      let chain;
      try { chain = await connection(); return await readStored(chain, proof, proofKey, digest); }
      catch { return null; } finally { chain?.provider.destroy(); }
    },
    async record({ proofKey, digest, onSubmitted = async () => {} }) {
      if (!/^0x[a-f0-9]{64}$/.test(proofKey) || !/^0x[a-f0-9]{64}$/.test(digest)) throw new Error('invalid_commitment');
      const lockKey = createHash('sha256').update(env.ganacheRpcUrl).digest('hex');
      return withOperationLock('service-proof-chain', lockKey, async ensureOwned => {
        const chain = await connection();
        try {
          const contract = await registry(chain, ensureOwned);
          let saved = await contract.proofs(proofKey);
          if (saved.digest !== zero && saved.digest !== digest) throw new Error('proof_conflict');
          if (saved.digest === zero) {
            await ensureOwned();
            const transaction = await contract.recordProof(proofKey, digest);
            await onSubmitted({ contractAddress: await contract.getAddress(), lastTransactionHash: transaction.hash });
            await chain.provider.waitForTransaction(transaction.hash, 1, 15000);
          }
          saved = await contract.proofs(proofKey);
          if (saved.digest !== digest) throw new Error('proof_pending');
          const events = await contract.queryFilter(contract.filters.ProofRecorded(proofKey));
          const event = events.find(value => value.args.digest === digest);
          if (!event) throw new Error('proof_pending');
          const proof = { contractAddress: await contract.getAddress(), lastTransactionHash: event.transactionHash,
            network: 'Local blockchain', recordedState: 'agreement_recorded' };
          const verified = await readStored(chain, proof, proofKey, digest);
          if (!verified) throw new Error('proof_unavailable');
          return verified;
        } finally { chain.provider.destroy(); }
      });
    },
  };
}
export const serviceProofAdapter = createServiceProofAdapter();
