// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/// Records application agreement commitments. No funds or participant signatures.
contract ServiceAgreementProof {
    address public immutable backend;
    struct Proof { bytes32 digest; uint256 recordedAt; }
    mapping(bytes32 => Proof) public proofs;
    event ProofRecorded(bytes32 indexed proofId, bytes32 digest);
    constructor() { backend = msg.sender; }
    function registryVersion() external pure returns (uint256) { return 1; }
    function recordProof(bytes32 proofId, bytes32 digest) external {
        require(msg.sender == backend, "Backend only");
        require(proofId != bytes32(0) && digest != bytes32(0), "Invalid commitment");
        Proof storage saved = proofs[proofId];
        if (saved.digest != bytes32(0)) {
            require(saved.digest == digest, "Proof conflict");
            return;
        }
        saved.digest = digest;
        saved.recordedAt = block.timestamp;
        emit ProofRecorded(proofId, digest);
    }
}
