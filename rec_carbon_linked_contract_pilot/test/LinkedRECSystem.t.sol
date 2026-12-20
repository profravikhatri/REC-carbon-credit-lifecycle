// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import "../contracts/LinkedRECSystem.sol";

interface Vm { function addr(uint256) external returns(address); function sign(uint256,bytes32) external returns(uint8,bytes32,bytes32); function prank(address) external; function expectRevert(bytes calldata) external; }
contract FakePeer { mapping(bytes32=>bool) public retired; function registryId() external pure returns(bytes32){return keccak256("peer");} function isRetired(bytes32 id) external view returns(bool){return retired[id];} function setRetired(bytes32 id,bool v) external {retired[id]=v;} }

contract LinkedRECSystemTest {
    Vm constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 constant VERIFIER_KEY = 0xA11CE;
    address verifier;
    address producer = address(0xBEEF);
    LinkedRECSystem system;
    bytes32 rec = keccak256("REC-001");

    function setUp() public {
        verifier = vm.addr(VERIFIER_KEY);
        system = new LinkedRECSystem(keccak256("local-registry-A"), verifier);
    }

    function _issue(bytes32 id, uint256 nonce) internal {
        uint128 energy = 1000; uint64 start = 100; uint64 end = 200; bytes32 commitment = keccak256("meter-sample");
        bytes32 digest = keccak256(abi.encode(address(system), block.chainid, system.registryId(), id, producer, energy, start, end, commitment, nonce));
        bytes32 ethSigned = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", digest));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(VERIFIER_KEY, ethSigned);
        bytes memory sig = abi.encodePacked(r,s,v);
        vm.prank(producer); system.issueREC(id, producer, energy, start, end, commitment, nonce, sig);
    }

    function testValidIssueAndLinkedRetirementMint() public {
        _issue(rec, 0);
        vm.prank(producer); system.retireAndMint(rec, 50);
        require(system.isRetired(rec), "REC_NOT_RETIRED");
        require(system.carbonCredits(rec) == 50, "CREDIT_NOT_MINTED");
    }
    function testReplayNonceRejected() public {
        _issue(rec, 0);
        bytes32 id2 = keccak256("REC-002");
        uint128 energy=1000; uint64 start=100; uint64 end=200; bytes32 commitment=keccak256("m");
        bytes32 d=keccak256(abi.encode(address(system),block.chainid,system.registryId(),id2,producer,energy,start,end,commitment,uint256(0)));
        bytes32 e=keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32",d));
        (uint8 v,bytes32 r,bytes32 s)=vm.sign(VERIFIER_KEY,e);
        vm.prank(producer); vm.expectRevert(abi.encodeWithSelector(LinkedRECSystem.Replay.selector));
        system.issueREC(id2,producer,energy,start,end,commitment,0,abi.encodePacked(r,s,v));
    }
    function testDoubleRetirementRejected() public {
        _issue(rec,0); vm.prank(producer); system.retireAndMint(rec,50);
        vm.prank(producer); vm.expectRevert(abi.encodeWithSelector(LinkedRECSystem.AlreadyRetired.selector)); system.retireAndMint(rec,50);
    }
    function testNonOwnerCannotRetire() public {
        _issue(rec,0); vm.prank(address(0xCAFE)); vm.expectRevert(abi.encodeWithSelector(LinkedRECSystem.WrongOwner.selector)); system.retireAndMint(rec,50);
    }
    function testInvalidIntervalRejectedBeforeSignature() public {
        vm.prank(producer); vm.expectRevert(abi.encodeWithSelector(LinkedRECSystem.InvalidInterval.selector));
        system.issueREC(rec,producer,1000,200,100,keccak256("m"),0,"bad");
    }
    function testCrossRegistryMintRequiresPeerRetirement() public {
        FakePeer peer=new FakePeer(); CrossRegistryLinkedModel cross=new CrossRegistryLinkedModel(address(peer));
        vm.expectRevert(bytes("PEER_NOT_RETIRED")); cross.mintFromPeer(rec,10);
        peer.setRetired(rec,true); cross.mintFromPeer(rec,10); require(cross.minted(rec)==10,"MINT_FAILED");
        vm.expectRevert(bytes("CLAIM_USED")); cross.mintFromPeer(rec,10);
    }
    function testBaselineCanMintWithoutRetirementByDesign() public {
        BaselineIDOnly baseline=new BaselineIDOnly(); baseline.issue(rec); baseline.mint(rec,20);
        require(baseline.credits(rec)==20,"BASELINE_MINT_FAILED");
    }
    function testAuctionOnlySettlementDoesNotCheckRetirement() public {
        AuctionOnlyModel auction=new AuctionOnlyModel(); auction.list(rec); auction.settle(rec,producer,25);
        require(auction.carbonCredits(rec)==25,"AUCTION_MODEL_FAILED");
    }
}
