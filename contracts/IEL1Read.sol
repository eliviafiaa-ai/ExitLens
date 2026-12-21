// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Adapter interface for Elysium EL1Read precompile (HyperCore reads).
/// Official address/ABI not yet public (Dec 2026) — swap implementation
/// without touching ExitLens logic. All values scaled: prices USD*1e8,
/// sizes coin*1e8, bps plain.
interface IEL1Read {
    struct Position { int256 size; uint256 entryPrice; uint256 markPrice; uint256 oraclePrice; }
    struct Margin { uint256 accountValue; uint256 marginUsed; int256 unrealizedPnl; }
    struct Book { uint256 depth50BpsUsd; uint256 depth100BpsUsd; uint256 bestBid; uint256 bestAsk; }
    struct Meta { uint64 hyperCoreBlock; uint64 timestamp; }

    function position(address user, uint32 market) external view returns (Position memory, Meta memory);
    function margin(address user) external view returns (Margin memory, Meta memory);
    function book(uint32 market) external view returns (Book memory, Meta memory);
    /// @return slippageBps expected slippage to close `fractionBps` of position
    function expectedSlippageBps(address user, uint32 market, uint16 fractionBps)
        external view returns (uint256 slippageBps, Meta memory);
}
