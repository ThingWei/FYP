const { expect } = require('chai');
const { ethers } = require('hardhat');

describe('ServiceAgreementProof', function () {
  it('records one non-financial commitment and does not accept conflicting re-recording', async function () {
    const [backend, renter] = await ethers.getSigners();
    const registry = await (await ethers.getContractFactory('ServiceAgreementProof')).deploy();
    const key = ethers.id('opaque-server-proof-key'), digest = ethers.id('private-agreement-with-random-salt');
    expect(await registry.backend()).to.equal(backend.address);
    await expect(registry.recordProof(key, digest)).to.emit(registry, 'ProofRecorded').withArgs(key, digest);
    const first = await registry.proofs(key);
    await expect(registry.recordProof(key, digest)).not.to.emit(registry, 'ProofRecorded');
    expect((await registry.proofs(key)).recordedAt).to.equal(first.recordedAt);
    await expect(registry.recordProof(key, ethers.id('different'))).to.be.revertedWith('Proof conflict');
    await expect(registry.connect(renter).recordProof(ethers.id('another'), digest)).to.be.revertedWith('Backend only');
    expect(await ethers.provider.getBalance(await registry.getAddress())).to.equal(0);
    await expect(backend.sendTransaction({ to: await registry.getAddress(), value: 1 })).to.be.reverted;
  });
});
