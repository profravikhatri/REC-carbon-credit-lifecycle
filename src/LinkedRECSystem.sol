// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// Lifecycle-governance prototype. Meter truth and environmental eligibility remain external assumptions.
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
    mapping(bytes32 => Certificate) public certificates;
    mapping(bytes32 => uint256) public carbonCredits;
    mapping(address => uint256) public accountNonce;
    mapping(bytes32 => bool) public consumedClaim;

    event RECIssued(bytes32 indexed recId, address indexed producer, uint128 energyWh, bytes32 meterCommitment);
    event RECTransferred(bytes32 indexed recId, address indexed from, address indexed to);
    event RECRetiredAndCreditMinted(bytes32 indexed recId, address indexed owner, uint256 credits);
    event VerifierChanged(address indexed oldVerifier, address indexed newVerifier);

    error Unauthorized();
    error InvalidCertificate();
    error InvalidSignature();
    error Replay();
    error AlreadyRetired();
    error WrongOwner();
    error InvalidInterval();
    error ZeroCredit();

    constructor(bytes32 id, address initialVerifier) {
        require(initialVerifier != address(0), "ZERO_VERIFIER");
        admin = msg.sender;
        registryId = id;
        verifier = initialVerifier;
    }

    modifier onlyAdmin() {
        if (msg.sender != admin) revert Unauthorized();
        _;
    }

    function setVerifier(address newVerifier) external onlyAdmin {
        require(newVerifier != address(0), "ZERO_VERIFIER");
        emit VerifierChanged(verifier, newVerifier);
        verifier = newVerifier;
    }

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
        if (_recover(ethSigned, signature) != verifier) revert InvalidSignature();

        accountNonce[producer] = nonce + 1;
        certificates[recId] = Certificate(
            producer, producer, energyWh, intervalStart, intervalEnd, meterCommitment, State.Issued
        );
        emit RECIssued(recId, producer, energyWh, meterCommitment);
    }

    function transferREC(bytes32 recId, address to) external {
        Certificate storage c = certificates[recId];
        if (c.state == State.None || c.state == State.Retired || to == address(0)) revert InvalidCertificate();
        if (c.owner != msg.sender) revert WrongOwner();
        address oldOwner = c.owner;
        c.owner = to;
        c.state = State.Transferred;
        emit RECTransferred(recId, oldOwner, to);
    }

    /// Retirement and claim minting are atomic: both commit or both revert.
    function retireAndMint(bytes32 recId, uint256 credits) external {
        Certificate storage c = certificates[recId];
        if (c.state == State.None) revert InvalidCertificate();
        if (c.owner != msg.sender) revert WrongOwner();
        if (c.state == State.Retired || consumedClaim[recId]) revert AlreadyRetired();
        if (credits == 0) revert ZeroCredit();

        consumedClaim[recId] = true;
        c.state = State.Retired;
        carbonCredits[recId] = credits;
        emit RECRetiredAndCreditMinted(recId, msg.sender, credits);
    }

    function isRetired(bytes32 recId) external view returns (bool) {
        return certificates[recId].state == State.Retired;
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
        return ecrecover(hash, v, r, s);
    }
}

/// Comparison baseline: certificate identifier is unique, but mint is not retirement-coupled.
contract BaselineIDOnly {
    mapping(bytes32 => bool) public issued;
    mapping(bytes32 => uint256) public credits;
    function issue(bytes32 id) external { require(!issued[id], "DUPLICATE_ID"); issued[id] = true; }
    function mint(bytes32 id, uint256 amount) external { require(issued[id], "UNKNOWN_ID"); credits[id] += amount; }
}

/// Comparison model: market settlement is recorded, without retirement linkage.
contract AuctionOnlyModel {
    mapping(bytes32 => bool) public listed;
    mapping(bytes32 => address) public buyer;
    mapping(bytes32 => uint256) public carbonCredits;
    function list(bytes32 id) external { require(!listed[id], "ALREADY_LISTED"); listed[id] = true; }
    function settle(bytes32 id, address purchaser, uint256 credits) external {
        require(listed[id] && purchaser != address(0), "NOT_LISTED");
        buyer[id] = purchaser;
        carbonCredits[id] += credits;
        listed[id] = false;
    }
}

interface IRECRegistry {
    function registryId() external view returns (bytes32);
    function isRetired(bytes32 id) external view returns (bool);
}

/// Peer-registry guard. Tests use a mock peer; this is not a bridge implementation.
contract CrossRegistryLinkedModel {
    address public immutable admin;
    IRECRegistry public peer;
    bytes32 public immutable expectedPeerRegistryId;
    mapping(bytes32 => uint256) public minted;
    mapping(bytes32 => bool) public consumed;

    constructor(address peerAddress) {
        require(peerAddress != address(0), "NO_PEER");
        admin = msg.sender;
        peer = IRECRegistry(peerAddress);
        expectedPeerRegistryId = IRECRegistry(peerAddress).registryId();
    }

    function mintFromPeer(bytes32 id, uint256 amount) external {
        require(address(peer) != address(0), "NO_PEER");
        require(peer.registryId() == expectedPeerRegistryId, "REGISTRY_MISMATCH");
        require(peer.isRetired(id), "PEER_NOT_RETIRED");
        require(!consumed[id], "CLAIM_USED");
        require(amount > 0, "ZERO_CREDIT");
        consumed[id] = true;
        minted[id] = amount;
    }
}
