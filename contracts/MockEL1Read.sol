// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import "./IEL1Read.sol";

/// @notice Deterministic mock for tests + thin-market demo. Two scenarios:
/// market 0 = deep BTC perp, market 1 = thin alt perp.
contract MockEL1Read is IEL1Read {
    function _meta() internal view returns (Meta memory) {
        return Meta({hyperCoreBlock: uint64(block.number), timestamp: uint64(block.timestamp)});
    }
    function position(address, uint32 market) external view returns (Position memory p, Meta memory) {
        if (market == 0) p = Position(2e8, 97_000e8, 100_000e8, 99_950e8);       // 2 BTC long
        else p = Position(50_000e8, 2e8, 18e7, 17e7);                            // 50k thin alt
        return (p, _meta());
    }
    function margin(address) external view returns (Margin memory, Meta memory) {
        return (Margin(60_000e8, 40_000e8, 6_000e8), _meta());
    }
    function book(uint32 market) external view returns (Book memory b, Meta memory) {
        if (market == 0) b = Book(5_000_000e8, 12_000_000e8, 99_990e8, 100_010e8);
        else b = Book(8_000e8, 15_000e8, 17e7, 19e7);
        return (b, _meta());
    }
    function expectedSlippageBps(address, uint32 market, uint16 fractionBps)
        external view returns (uint256, Meta memory) {
        uint256 full = market == 0 ? 12 : 420; // bps for 100% close
        return (full * fractionBps / 10_000, _meta());
    }
}
