// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import "./IEL1Read.sol";
import "./RiskEngine.sol";

/// @title ExitLens — can you actually exit your Hyperliquid position?
/// Read-only: no custody, no EL1Write. CoinGecko inputs (volatility,
/// external liquidity) are supplied by the caller and recorded in the
/// snapshot so the grade is reproducible.
contract ExitLens {
    IEL1Read public immutable reader;
    uint64 public maxStaleness = 30; // seconds, enforced vs HyperCore timestamp
    address public owner;

    struct Snapshot {
        address user; uint32 market; uint8 grade; uint256 score;
        uint256 exitCostUsd; uint256 maxReduceBps; uint64 hyperCoreBlock; uint64 at;
    }
    Snapshot[] public snapshots;
    event Audited(uint256 indexed id, address indexed user, uint32 market,
        uint8 grade, uint256 score, uint256 exitCostUsd, uint64 hyperCoreBlock);

    constructor(IEL1Read _reader) { reader = _reader; owner = msg.sender; }
    function setMaxStaleness(uint64 s) external { require(msg.sender == owner, "owner"); maxStaleness = s; }

    function _fresh(IEL1Read.Meta memory m) internal view {
        require(m.timestamp <= block.timestamp, "future HyperCore data");
        require(block.timestamp - m.timestamp <= maxStaleness, "stale HyperCore data");
    }

    /// @param maintMarginBps maintenance margin rate for the market
    /// (e.g. 125 for BTC 40x max lev, 1000 for a 5x alt).
    function audit(address user, uint32 market, uint256 vol24hBps,
        uint256 extLiquidityScore, uint256 maintMarginBps)
        external returns (uint256 id, RiskEngine.Result memory r)
    {
        RiskEngine.Inputs memory inp;
        uint64 hcBlock;
        {
            (IEL1Read.Position memory p, IEL1Read.Meta memory m) = reader.position(user, market);
            _fresh(m); hcBlock = m.hyperCoreBlock;
            require(p.size != 0, "no position");
            require(p.markPrice > 0, "no mark price");
            uint256 sizeAbs = p.size > 0 ? uint256(p.size) : uint256(-p.size);
            inp.notionalUsd = sizeAbs * p.markPrice / 1e8;
        }
        {
            (IEL1Read.Margin memory mg, IEL1Read.Meta memory m) = reader.margin(user);
            _fresh(m);
            inp.accountValue = mg.accountValue;
            inp.marginUsed = mg.marginUsed;
        }
        {
            (IEL1Read.Book memory b, IEL1Read.Meta memory m) = reader.book(market);
            _fresh(m);
            require(b.bestBid < b.bestAsk, "crossed book");
            inp.depth50BpsUsd = b.depth50BpsUsd;
            inp.depth100BpsUsd = b.depth100BpsUsd;
        }
        {
            (uint256 slip, IEL1Read.Meta memory m) = reader.expectedSlippageBps(user, market, 10_000);
            _fresh(m);
            inp.slippageBps = slip;
        }
        inp.vol24hBps = vol24hBps;
        inp.extLiquidityScore = extLiquidityScore;
        inp.maintMarginBps = maintMarginBps;
        r = RiskEngine.evaluate(inp);
        id = snapshots.length;
        snapshots.push(Snapshot(user, market, r.grade, r.score, r.exitCostUsd,
            r.maxReduceBps, hcBlock, uint64(block.timestamp)));
        emit Audited(id, user, market, r.grade, r.score, r.exitCostUsd, hcBlock);
    }
    function snapshotCount() external view returns (uint256) { return snapshots.length; }
}
