// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/*
 Research prototype: linked P2P energy / REC / environmental-claim lifecycle.
 Dimensions:
   LIM: lifecycle state machine and one-time retirement-linked claim.
   CRM: source-unit uniqueness + peer registry retirement interface (prototype only).
   TMEC: generation/use overlap calculation and threshold gate.
   MET: evidence-status metadata; this contract does NOT authenticate physical meter truth.

 Important: this is research code, not audited production code.
 No legal REC/carbon eligibility, oracle truth, bridge finality, or production governance
 is proven by Solidity alone. Conversion scale and temporal threshold are constructor inputs
 and must be preregistered and justified in the research protocol.
*/

interface IRECPeerRegistry {
    function registryId() external view returns (bytes32);
    function isRetiredSource(bytes32 sourceUnitId) external view returns (bool);
    function sourceClaimConsumed(bytes32 sourceUnitId) external view returns (bool);
}

contract ResearchAlignedRECLifecycle {
    enum RECState { None, Issued, Listed, Sold, Retired, Cancelled }
    enum MeterEvidenceStatus { Unverified, PlausibilityScreened, Attested, Disputed, Invalidated }

    struct EnergyRecord {
        bytes32 sourceUnitId;       // globally stable source unit identity
        bytes32 recId;              // local REC identity
        address producer;
        address owner;
        uint64 generationStart;     // Unix seconds, inclusive
        uint64 generationEnd;       // Unix seconds, exclusive
        uint128 energyWh;           // integer energy quantity
        bytes32 meterEvidenceHash;  // reference/commitment, not proof of truth
        MeterEvidenceStatus meterStatus;
        RECState state;
    }

    struct UseWindow {
        uint64 useStart;            // Unix seconds, inclusive
        uint64 useEnd;              // Unix seconds, exclusive
    }

    address public immutable admin;
    address public verifier;
    bytes32 public immutable registryId;
    IRECPeerRegistry public peerRegistry;
    bytes32 public immutable expectedPeerRegistryId;

    // credits are research units; environmental methodology/conversion is external.
    uint256 public immutable creditUnitsPerKWh;
    uint16 public immutable defaultOverlapBps;

    mapping(bytes32 => EnergyRecord) public records; // recId => record
    mapping(bytes32 => bytes32) public recForSourceUnit; // sourceUnitId => recId
    mapping(bytes32 => bool) public sourceClaimConsumed;
    mapping(bytes32 => uint256) public issuedClaimUnits;
    mapping(address => uint256) public producerNonce;

    event RECIssued(bytes32 indexed recId, bytes32 indexed sourceUnitId, address indexed producer,
        uint128 energyWh, uint64 generationStart, uint64 generationEnd, bytes32 meterEvidenceHash);
    event RECListed(bytes32 indexed recId, address indexed owner);
    event RECSold(bytes32 indexed recId, address indexed seller, address indexed buyer);
    event RECRetired(bytes32 indexed recId, bytes32 indexed sourceUnitId, address indexed owner);
    event ClaimIssued(bytes32 indexed recId, bytes32 indexed sourceUnitId, uint256 claimUnits, uint16 overlapBps);
    event MeterEvidenceStatusChanged(bytes32 indexed recId, MeterEvidenceStatus status);
    event VerifierChanged(address indexed oldVerifier, address indexed newVerifier);
    event PeerRegistrySet(address indexed peer, bytes32 peerRegistryId);

    error Unauthorized();
    error InvalidInput();
    error InvalidSignature();
    error Replay();
    error DuplicateSourceUnit();
    error InvalidState();
    error WrongOwner();
    error ZeroClaim();
    error TimeMatchFailed();
    error MeterNotEligible();
    error PeerConflict();
    error PeerUnavailableOrUntrusted();
    error AlreadyConsumed();

    constructor(
        bytes32 localRegistryId,
        address initialVerifier,
        uint256 claimUnitsPerKWh,
        uint16 overlapThresholdBps,
        address peerAddress
    ) {
        if (initialVerifier == address(0) || localRegistryId == bytes32(0)) revert InvalidInput();
        if (claimUnitsPerKWh == 0 || overlapThresholdBps > 10_000) revert InvalidInput();
        admin = msg.sender;
        verifier = initialVerifier;
        registryId = localRegistryId;
        creditUnitsPerKWh = claimUnitsPerKWh;
        defaultOverlapBps = overlapThresholdBps;

        if (peerAddress != address(0)) {
            IRECPeerRegistry p = IRECPeerRegistry(peerAddress);
            bytes32 peerId = p.registryId();
            if (peerId == bytes32(0) || peerId == localRegistryId) revert InvalidInput();
            peerRegistry = p;
            expectedPeerRegistryId = peerId;
            emit PeerRegistrySet(peerAddress, peerId);
        } else {
            expectedPeerRegistryId = bytes32(0);
        }
    }

    modifier onlyAdmin() {
        if (msg.sender != admin) revert Unauthorized();
        _;
    }

    function setVerifier(address newVerifier) external onlyAdmin {
        if (newVerifier == address(0)) revert InvalidInput();
        emit VerifierChanged(verifier, newVerifier);
        verifier = newVerifier;
    }

    /*
     Verifier signs:
     contract, chain, registry, REC ID, source unit ID, producer, energy, generation window,
     evidence hash, evidence status and producer nonce.
     Signature authorizes the attestation; it does not establish sensor truth.
    */
    function issueREC(
        bytes32 recId,
        bytes32 sourceUnitId,
        address producer,
        uint128 energyWh,
        uint64 generationStart,
        uint64 generationEnd,
        bytes32 meterEvidenceHash,
        MeterEvidenceStatus meterStatus,
        uint256 nonce,
        bytes calldata signature
    ) external {
        if (msg.sender != producer || producer == address(0)) revert Unauthorized();
        if (recId == bytes32(0) || sourceUnitId == bytes32(0) || energyWh == 0) revert InvalidInput();
        if (generationEnd <= generationStart) revert InvalidInput();
        if (records[recId].state != RECState.None || recForSourceUnit[sourceUnitId] != bytes32(0))
            revert DuplicateSourceUnit();
        if (nonce != producerNonce[producer]) revert Replay();
        if (meterStatus == MeterEvidenceStatus.Disputed || meterStatus == MeterEvidenceStatus.Invalidated)
            revert MeterNotEligible();

        bytes32 digest = keccak256(abi.encode(
            address(this), block.chainid, registryId, recId, sourceUnitId, producer, energyWh,
            generationStart, generationEnd, meterEvidenceHash, meterStatus, nonce
        ));
        bytes32 ethSigned = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", digest));
        if (_recover(ethSigned, signature) != verifier) revert InvalidSignature();

        // CRM local uniqueness plus peer-registry check. Peer query failure reverts;
        // this direct call is not a bridge or proof of independent-chain finality.
        if (address(peerRegistry) != address(0)) {
            if (peerRegistry.registryId() != expectedPeerRegistryId) revert PeerConflict();
            if (peerRegistry.isRetiredSource(sourceUnitId) ||
                peerRegistry.sourceClaimConsumed(sourceUnitId)) revert PeerConflict();
        }

        producerNonce[producer] = nonce + 1;
        records[recId] = EnergyRecord(
            sourceUnitId, recId, producer, producer, generationStart, generationEnd,
            energyWh, meterEvidenceHash, meterStatus, RECState.Issued
        );
        recForSourceUnit[sourceUnitId] = recId;
        emit RECIssued(recId, sourceUnitId, producer, energyWh, generationStart, generationEnd, meterEvidenceHash);
    }

    function updateMeterEvidenceStatus(bytes32 recId, MeterEvidenceStatus status) external onlyAdmin {
        EnergyRecord storage r = records[recId];
        if (r.state == RECState.None || r.state == RECState.Retired || r.state == RECState.Cancelled)
            revert InvalidState();
        r.meterStatus = status;
        emit MeterEvidenceStatusChanged(recId, status);
    }

    function listREC(bytes32 recId) external {
        EnergyRecord storage r = records[recId];
        if (r.state != RECState.Issued || r.owner != msg.sender) revert WrongOwner();
        if (r.meterStatus == MeterEvidenceStatus.Disputed || r.meterStatus == MeterEvidenceStatus.Invalidated)
            revert MeterNotEligible();
        r.state = RECState.Listed;
        emit RECListed(recId, msg.sender);
    }

    function sellREC(bytes32 recId, address buyer) external {
        EnergyRecord storage r = records[recId];
        if (r.state != RECState.Listed || r.owner != msg.sender || buyer == address(0)) revert InvalidState();
        address seller = r.owner;
        r.owner = buyer;
        r.state = RECState.Sold;
        emit RECSold(recId, seller, buyer);
    }

    function cancelListing(bytes32 recId) external {
        EnergyRecord storage r = records[recId];
        if (r.state != RECState.Listed || r.owner != msg.sender) revert WrongOwner();
        r.state = RECState.Issued;
    }

    /*
     TMEC: overlap ratio = overlap(generation,use) / duration(use), in basis points.
     Claim issuance requires overlap >= threshold. Time match is not source eligibility.
    */
    function calculateOverlapBps(
        uint64 generationStart,
        uint64 generationEnd,
        uint64 useStart,
        uint64 useEnd
    ) public pure returns (uint16) {
        if (generationEnd <= generationStart || useEnd <= useStart) revert InvalidInput();
        uint64 left = generationStart > useStart ? generationStart : useStart;
        uint64 right = generationEnd < useEnd ? generationEnd : useEnd;
        if (right <= left) return 0;
        uint256 overlap = uint256(right) - uint256(left);
        uint256 useDuration = uint256(useEnd) - uint256(useStart);
        uint256 bps = overlap * 10_000 / useDuration;
        if (bps > 10_000) bps = 10_000;
        return uint16(bps);
    }

    function retireAndIssueClaim(
        bytes32 recId,
        UseWindow calldata useWindow,
        uint256 externallyApprovedEligibilityUnits,
        bytes calldata eligibilitySignature
    ) external {
        EnergyRecord storage r = records[recId];
        if (r.state != RECState.Sold || r.owner != msg.sender) revert WrongOwner();
        if (sourceClaimConsumed[r.sourceUnitId]) revert AlreadyConsumed();
        if (r.meterStatus != MeterEvidenceStatus.Attested) revert MeterNotEligible();

        uint16 overlap = calculateOverlapBps(
            r.generationStart, r.generationEnd, useWindow.useStart, useWindow.useEnd
        );
        // Threshold is fixed in contract configuration; caller cannot weaken it.
        if (overlap < defaultOverlapBps) revert TimeMatchFailed();

        // External eligibility approver signs the exact claim quantity and use window.
        // Signature authorizes the methodology/registry decision; it is not itself
        // proof of legal eligibility or carbon accounting correctness.
        uint256 maxUnits = uint256(r.energyWh) * creditUnitsPerKWh / 1000;
        if (externallyApprovedEligibilityUnits == 0 ||
            externallyApprovedEligibilityUnits > maxUnits) revert ZeroClaim();

        bytes32 eligibilityDigest = keccak256(abi.encode(
            address(this), block.chainid, registryId, recId, r.sourceUnitId,
            externallyApprovedEligibilityUnits, useWindow.useStart, useWindow.useEnd,
            overlap, defaultOverlapBps
        ));
        bytes32 eligibilityEthSigned = keccak256(abi.encodePacked(
            "\\x19Ethereum Signed Message:\\n32", eligibilityDigest
        ));
        if (_recover(eligibilityEthSigned, eligibilitySignature) != verifier)
            revert InvalidSignature();

        if (address(peerRegistry) != address(0)) {
            if (peerRegistry.registryId() != expectedPeerRegistryId) revert PeerConflict();
            // If peer reports consumed/retired, block duplicate environmental claim.
            if (peerRegistry.isRetiredSource(r.sourceUnitId) ||
                peerRegistry.sourceClaimConsumed(r.sourceUnitId)) revert PeerConflict();
        }

        sourceClaimConsumed[r.sourceUnitId] = true;
        r.state = RECState.Retired;
        issuedClaimUnits[recId] = externallyApprovedEligibilityUnits;
        emit RECRetired(recId, r.sourceUnitId, msg.sender);
        emit ClaimIssued(recId, r.sourceUnitId, externallyApprovedEligibilityUnits, overlap);
    }

    function isRetiredSource(bytes32 sourceUnitId) external view returns (bool) {
        bytes32 id = recForSourceUnit[sourceUnitId];
        return id != bytes32(0) && records[id].state == RECState.Retired;
    }

    function _recover(bytes32 hash, bytes calldata sig) private pure returns (address) {
        if (sig.length != 65) return address(0);
        bytes32 r;
        bytes32 s;
        uint8 v;
        assembly {
            r := calldataload(sig.offset)
            s := calldataload(add(sig.offset, 32))
            v := byte(0, calldataload(add(sig.offset, 64)))
        }
        if (v < 27) v += 27;
        if (v != 27 && v != 28) return address(0);
        // Prevent malleable high-s signatures.
        if (uint256(s) > 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0) return address(0);
        return ecrecover(hash, v, r, s);
    }
}
