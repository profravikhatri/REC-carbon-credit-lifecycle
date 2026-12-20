// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "../src/LinkedRECSystem.sol";

interface Vm {
    function addr(uint256 privateKey) external returns (address);
    function sign(uint256 privateKey, bytes32 digest) external returns (uint8 v, bytes32 r, bytes32 s);
    function prank(address sender) external;
    function startPrank(address sender) external;
    function stopPrank() external;
    function expectRevert() external;
}

contract MockPeer {
    bytes32 public registryId;
    mapping(bytes32 => bool) public retired;
    constructor(bytes32 id) { registryId = id; }
    function setRetired(bytes32 id, bool value) external { retired[id] = value; }
    function isRetired(bytes32 id) external view returns (bool) { return retired[id]; }
}

contract LinkedRECSystemTest {
    Vm constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 constant VERIFIER_KEY = 0xA11CE;
    address verifier;
    address producer = address(0xBEEF);
    LinkedRECSystem system;
    bytes32 registry = keccak256("registry-A");
    bytes32 unit = keccak256("source-unit-1");
    bytes32 meter = keccak256("meter-evidence-hash");

    function setUp() public {
        verifier = vm.addr(VERIFIER_KEY);
        system = new LinkedRECSystem(registry, verifier);
    }

    function _sig(bytes32 id, address who, uint128 energy, uint64 start, uint64 end, bytes32 evidence, uint256 nonce, uint256 key)
        internal returns (bytes memory)
    {
        bytes32 digest = keccak256(abi.encode(address(system), block.chainid, registry, id, who, energy, start, end, evidence, nonce));
        bytes32 ethSigned = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", digest));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, ethSigned);
        return abi.encodePacked(r, s, v);
    }

    function _issue(bytes32 id, uint256 nonce, uint256 key) internal {
        address who = vm.addr(key);
        vm.prank(who);
        system.issueREC(id, who, 1000, 100, 200, meter, nonce, _sig(id, who, 1000, 100, 200, meter, nonce, VERIFIER_KEY));
    }

    function testIssueAndRetireMintLinked() public {
        _issue(unit, 0, 0xB0B);
        address who = vm.addr(0xB0B);
        vm.prank(who);
        system.retireAndMint(unit, 250);
        require(system.isRetired(unit), "REC_NOT_RETIRED");
        require(system.carbonCredits(unit) == 250, "CREDIT_MISMATCH");
    }

    function testRejectInvalidVerifierSignature() public {
        address who = vm.addr(0xB0B);
        vm.prank(who);
        vm.expectRevert();
        system.issueREC(unit, who, 1000, 100, 200, meter, 0, _sig(unit, who, 1000, 100, 200, meter, 0, 0xBAD));
    }

    function testRejectReplayNonce() public {
        _issue(unit, 0, 0xB0B);
        bytes32 unit2 = keccak256("source-unit-2");
        address who = vm.addr(0xB0B);
        vm.prank(who);
        vm.expectRevert();
        system.issueREC(unit2, who, 1000, 100, 200, meter, 0, _sig(unit2, who, 1000, 100, 200, meter, 0, VERIFIER_KEY));
    }

    function testRejectDuplicateSourceUnit() public {
        _issue(unit, 0, 0xB0B);
        address who = vm.addr(0xB0B);
        vm.prank(who);
        vm.expectRevert();
        system.issueREC(unit, who, 1000, 100, 200, meter, 1, _sig(unit, who, 1000, 100, 200, meter, 1, VERIFIER_KEY));
    }

    function testRejectClaimBeforeIssue() public {
        vm.prank(producer);
        vm.expectRevert();
        system.retireAndMint(unit, 10);
    }

    function testRejectDoubleRetirementAndMint() public {
        address who = vm.addr(0xB0B);
        _issue(unit, 0, 0xB0B);
        vm.prank(who);
        system.retireAndMint(unit, 20);
        vm.prank(who);
        vm.expectRevert();
        system.retireAndMint(unit, 20);
    }

    function testRejectZeroCreditClaim() public {
        address who = vm.addr(0xB0B);
        _issue(unit, 0, 0xB0B);
        vm.prank(who);
        vm.expectRevert();
        system.retireAndMint(unit, 0);
        require(!system.isRetired(unit), "FAILED_CALL_CHANGED_STATE");
    }

    function testTransferThenOnlyNewOwnerCanRetire() public {
        address who = vm.addr(0xB0B);
        address newOwner = address(0xCAFE);
        _issue(unit, 0, 0xB0B);
        vm.prank(who);
        system.transferREC(unit, newOwner);
        vm.prank(who);
        vm.expectRevert();
        system.retireAndMint(unit, 10);
        vm.prank(newOwner);
        system.retireAndMint(unit, 10);
        require(system.isRetired(unit), "NEW_OWNER_RETIRE_FAILED");
    }

    function testCrossRegistryRequiresRetirementAndSingleUse() public {
        MockPeer peer = new MockPeer(keccak256("peer-registry"));
        CrossRegistryLinkedModel bridge = new CrossRegistryLinkedModel(address(peer));
        vm.expectRevert();
        bridge.mintFromPeer(unit, 100);
        peer.setRetired(unit, true);
        bridge.mintFromPeer(unit, 100);
        require(bridge.minted(unit) == 100, "PEER_MINT_FAILED");
        vm.expectRevert();
        bridge.mintFromPeer(unit, 100);
    }

    function testBaselineAllowsMintWithoutRetirement() public {
        BaselineIDOnly baseline = new BaselineIDOnly();
        baseline.issue(unit);
        baseline.mint(unit, 123);
        require(baseline.credits(unit) == 123, "BASELINE_MINT_FAILED");
    }

    function testAuctionSettlementDoesNotCheckRetirement() public {
        AuctionOnlyModel auction = new AuctionOnlyModel();
        auction.list(unit);
        auction.settle(unit, address(0x1234), 77);
        require(auction.carbonCredits(unit) == 77, "AUCTION_SETTLEMENT_FAILED");
    }
}
