// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// Research prototype. Meter truth, registry governance and bridge security remain external assumptions.
contract LinkedRECSystem {
    enum State { None, Issued, Transferred, Retired }
    struct Certificate {
        address producer;
        address owner;
        uint128 energyWh;
        uint64 intervalStart;
        uint64 intervalEnd;
        bytes32 meterCommitment;
        State state;
    }

    address public immutable admin;
    address public verifier;
    bytes32 public immutable registryId;
    uint256 public nextNonce;
    mapping(bytes32 => Certificate) public certificates;
    mapping(bytes32 => uint256) public carbonCredits; // credit units in the research model
    mapping(address => uint256) public accountNonce;
    mapping(bytes32 => bool) public consumedClaim;

    event RECIssued(bytes32 indexed recId, address indexed producer, uint128 energyWh, bytes32 meterCommitment);
    event RECTransferred(bytes32 indexed recId, address indexed from, address indexed to);
    event RECRetiredAndCreditMinted(bytes32 indexed recId, address indexed owner, uint256 credits);
    event VerifierChanged(address indexed oldVerifier, address indexed newVerifier);

    error Unauthorized(); error InvalidCertificate(); error InvalidSignature();
    error Replay(); error AlreadyRetired(); error WrongOwner(); error InvalidInterval();

    constructor(bytes32 _registryId, address _verifier) {
        admin = msg.sender; registryId = _registryId; verifier = _verifier;
    }

    modifier onlyAdmin() { if (msg.sender != admin) revert Unauthorized(); _; }

    function setVerifier(address newVerifier) external onlyAdmin {
        emit VerifierChanged(verifier, newVerifier); verifier = newVerifier;
    }

    /// Issue only after an authorized verifier signs the metering claim.
    /// Signature binds contract, chain, registry, REC, producer, energy, interval, commitment and nonce.
    function issueREC(
        bytes32 recId, address producer, uint128 energyWh,
        uint64 intervalStart, uint64 intervalEnd, bytes32 meterCommitment,
        uint256 nonce, bytes calldata signature
    ) external {
        if (msg.sender != producer) revert Unauthorized();
        if (certificates[recId].state != State.None || energyWh == 0) revert InvalidCertificate();
        if (intervalEnd <= intervalStart) revert InvalidInterval();
        if (nonce != accountNonce[producer]) revert Replay();
        bytes32 digest = keccak256(abi.encode(
            address(this), block.chainid, registryId, recId, producer, energyWh,
            intervalStart, intervalEnd, meterCommitment, nonce
        ));
        bytes32 ethSigned = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", digest));
        if (_recover(ethSigned, signature) != verifier || verifier == address(0)) revert InvalidSignature();
        accountNonce[producer] = nonce + 1;
        certificates[recId] = Certificate(producer, producer, energyWh, intervalStart, intervalEnd, meterCommitment, State.Issued);
        emit RECIssued(recId, producer, energyWh, meterCommitment);
    }

    function transferREC(bytes32 recId, address to) external {
        Certificate storage c = certificates[recId];
        if (c.state == State.None || c.state == State.Retired || to == address(0)) revert InvalidCertificate();
        if (c.owner != msg.sender) revert WrongOwner();
        address old = c.owner; c.owner = to; c.state = State.Transferred;
        emit RECTransferred(recId, old, to);
    }

    /// Atomic within one EVM transaction: the REC is retired and its linked credits minted together.
    function retireAndMint(bytes32 recId, uint256 credits) external {
        Certificate storage c = certificates[recId];
        if (c.state == State.None) revert InvalidCertificate();
        if (c.owner != msg.sender) revert WrongOwner();
        if (c.state == State.Retired || consumedClaim[recId]) revert AlreadyRetired();
        consumedClaim[recId] = true;
        c.state = State.Retired;
        carbonCredits[recId] += credits;
        emit RECRetiredAndCreditMinted(recId, msg.sender, credits);
    }

    function isRetired(bytes32 recId) external view returns (bool) {
        return certificates[recId].state == State.Retired;
    }

    function _recover(bytes32 hash, bytes calldata sig) private pure returns (address) {
        if (sig.length != 65) return address(0);
        bytes32 r; bytes32 s; uint8 v;
        assembly { r := calldataload(sig.offset) s := calldataload(add(sig.offset, 32)) v := byte(0, calldataload(add(sig.offset, 64))) }
        if (v < 27) v += 27;
        if (v != 27 && v != 28) return address(0);
        return ecrecover(hash, v, r, s);
    }
}

/// Comparison model 1: ID-only baseline. Deliberately lacks retirement coupling.
contract BaselineIDOnly {
    mapping(bytes32 => bool) public issued;
    mapping(bytes32 => uint256) public credits;
    function issue(bytes32 id) external { require(!issued[id], "DUPLICATE_ID"); issued[id] = true; }
    function mint(bytes32 id, uint256 amount) external { require(issued[id], "UNKNOWN_ID"); credits[id] += amount; }
}

/// Comparison model 2: auction/market action is recorded, but REC retirement is not linked.
contract AuctionOnlyModel {
    mapping(bytes32 => bool) public listed;
    mapping(bytes32 => address) public buyer;
    mapping(bytes32 => uint256) public carbonCredits;
    function list(bytes32 id) external { require(!listed[id], "ALREADY_LISTED"); listed[id] = true; }
    function settle(bytes32 id, address purchaser, uint256 credits) external {
        require(listed[id] && purchaser != address(0), "NOT_LISTED");
        buyer[id] = purchaser; carbonCredits[id] += credits; listed[id] = false;
    }
}

/// Comparison model 3: cross-registry wrapper. It requires an authoritative peer to report retirement.
interface IRECRegistry { function registryId() external view returns (bytes32); function isRetired(bytes32) external view returns (bool); }
contract CrossRegistryLinkedModel {
    address public immutable admin;
    IRECRegistry public peer;
    bytes32 public immutable expectedPeerRegistryId;
    mapping(bytes32 => uint256) public minted;
    mapping(bytes32 => bool) public consumed;
    constructor(address _peer) { admin = msg.sender; peer = IRECRegistry(_peer); expectedPeerRegistryId = IRECRegistry(_peer).registryId(); }
    function setPeer(address _peer) external { require(msg.sender == admin, "ADMIN_ONLY"); peer = IRECRegistry(_peer); }
    function mintFromPeer(bytes32 recId, uint256 amount) external {
        require(address(peer) != address(0), "NO_PEER");
        require(peer.registryId() == expectedPeerRegistryId, "REGISTRY_MISMATCH");
        require(peer.isRetired(recId), "PEER_NOT_RETIRED");
        require(!consumed[recId], "CLAIM_USED");
        consumed[recId] = true; minted[recId] += amount;
    }
}
