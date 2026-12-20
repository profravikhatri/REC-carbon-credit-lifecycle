// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "../src/ResearchAlignedRECLifecycle.sol";

// Starter tests: add real signature helpers and positive/negative tests before reporting results.
// This file is intentionally not represented as a completed test suite.
contract ResearchAlignedRECLifecycleTest {
    function testOverlapNoOverlapReturnsZero() public {
        uint16 bps = ResearchAlignedRECLifecycle.calculateOverlapBps(
            100, 200, 250, 300
        );
        require(bps == 0, "NO_OVERLAP_EXPECTED");
    }

    function testOverlapHalfUseWindow() public {
        uint16 bps = ResearchAlignedRECLifecycle.calculateOverlapBps(
            100, 200, 150, 250
        );
        require(bps == 5000, "EXPECTED_50_PERCENT");
    }

    function testOverlapFullUseWindow() public {
        uint16 bps = ResearchAlignedRECLifecycle.calculateOverlapBps(
            100, 300, 120, 180
        );
        require(bps == 10000, "EXPECTED_FULL_MATCH");
    }
}
