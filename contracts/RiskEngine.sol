// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Pure exit-risk scoring. Mirrored exactly (integer math) in
/// src/riskEngine.js. Grade is an honest reflection of exit risk:
/// penalties are concave in slippage, liquidation distance is the
/// adverse price move that brings equity down to maintenance margin,
/// and CoinGecko volatility penalizes the score directly (not only
/// the reported stress loss).
library RiskEngine {
    struct Inputs {
        uint256 notionalUsd;       // |size| * mark, USD*1e8
        uint256 accountValue;      // equity, USD*1e8
        uint256 marginUsed;        // USD*1e8 (reported; not used for liq distance)
        uint256 slippageBps;       // full-close expected slippage
        uint256 depth50BpsUsd;     // USD*1e8 within 50bps; 0 = unknown
        uint256 depth100BpsUsd;    // USD*1e8 within 100bps
        uint256 vol24hBps;         // |24h change| from CoinGecko, bps
        uint256 extLiquidityScore; // 0..100 CoinGecko external liquidity (clamped)
        uint256 maintMarginBps;    // maintenance margin rate, bps of notional
    }
    struct Result {
        uint256 score;             // 0..100 exitability
        uint8 grade;               // 0=A .. 4=E
        uint256 exitCostUsd;       // USD*1e8 (slippage capped at 100% + 5bps fee)
        uint256 exitCostEquityBps; // exit cost as bps of equity
        uint256 liqDistanceBps;    // adverse move to maintenance margin
        uint256 stressLossUsd;     // adverse move max(3%,1.5*vol) capped 100%
        uint256 stressEquityBps;   // stress loss as bps of equity
        uint256 maxReduceBps;      // fraction closable within 30bps slippage
        bool underwater;           // equity <= maintenance requirement
        uint256 slipPen;           // score breakdown, points deducted
        uint256 depthPen;
        uint256 liqPen;
        uint256 volPen;
        int256 extAdj;             // signed external-liquidity adjustment
    }

    function _min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    function evaluate(Inputs memory i) internal pure returns (Result memory r) {
        require(i.notionalUsd > 0, "no position");
        require(i.maintMarginBps <= 5000, "maint margin too high");
        uint256 ext = _min(i.extLiquidityScore, 100);
        uint256 vol = _min(i.vol24hBps, 10_000);
        uint256 effSlip = _min(i.slippageBps, 10_000);

        r.exitCostUsd = i.notionalUsd * (effSlip + 5) / 10_000;
        r.exitCostEquityBps = i.accountValue > 0
            ? _min(10_000, r.exitCostUsd * 10_000 / i.accountValue) : 10_000;

        // Adverse move (bps of notional) that erodes equity to the
        // maintenance requirement. Cross-margin approximation.
        uint256 equityBps = i.accountValue * 10_000 / i.notionalUsd;
        r.liqDistanceBps = equityBps > i.maintMarginBps
            ? equityBps - i.maintMarginBps : 0;
        r.underwater = equityBps <= i.maintMarginBps;

        uint256 stressBps = vol * 3 / 2;
        if (stressBps < 300) stressBps = 300;
        stressBps = _min(stressBps, 10_000);
        r.stressLossUsd = i.notionalUsd * stressBps / 10_000;
        r.stressEquityBps = i.accountValue > 0
            ? _min(10_000, r.stressLossUsd * 10_000 / i.accountValue) : 10_000;

        // Safe reduce: average slippage grows ~linearly with fraction
        // closed (linear book), so f = 30bps / fullSlippage. Also cap by
        // visible depth: USD within ~30bps ~= depth50 * 30/50.
        r.maxReduceBps = i.slippageBps <= 30 ? 10_000
            : _min(10_000, 30 * 10_000 / i.slippageBps);
        if (i.depth50BpsUsd > 0) {
            uint256 depthCap = i.depth50BpsUsd * 6_000 / i.notionalUsd;
            r.maxReduceBps = _min(r.maxReduceBps, _min(10_000, depthCap));
        }

        // Slippage penalty, concave: 25bps->5, 100bps->35, >=500bps->60.
        uint256 slip = i.slippageBps;
        if (slip <= 25) r.slipPen = slip / 5;
        else if (slip <= 100) r.slipPen = 5 + (slip - 25) * 30 / 75;
        else r.slipPen = 35 + _min(25, (slip - 100) * 25 / 400);

        // Depth coverage within 100bps vs notional: up to 20.
        uint256 coverageBps = _min(10_000, i.depth100BpsUsd * 10_000 / i.notionalUsd);
        r.depthPen = (10_000 - coverageBps) * 20 / 10_000;
        // Near-touch depth (50bps) below half the position: up to 5 more.
        if (i.depth50BpsUsd > 0) {
            uint256 cov50 = _min(5_000, i.depth50BpsUsd * 10_000 / i.notionalUsd);
            r.depthPen += (5_000 - cov50) * 5 / 5_000;
        }

        // Liquidation distance under 20%: up to 20.
        if (r.liqDistanceBps < 2_000) {
            r.liqPen = _min(20, (2_000 - r.liqDistanceBps) / 50);
        }

        // Volatility: direct penalty above 5% daily move (up to 10),
        // plus liquidation-under-stress penalty (up to 15).
        if (vol > 500) r.volPen = _min(10, (vol - 500) / 130);
        if (stressBps > r.liqDistanceBps) {
            r.volPen += 5 + _min(10, (stressBps - r.liqDistanceBps) / 200);
        }

        // External liquidity: +-10 around 50, truncating division.
        r.extAdj = ext >= 50 ? int256((ext - 50) / 5) : -int256((50 - ext) / 5);

        int256 s = 100 - int256(r.slipPen) - int256(r.depthPen)
            - int256(r.liqPen) - int256(r.volPen) + r.extAdj;
        if (s < 0) s = 0;
        if (s > 100) s = 100;
        // Hard caps: liquidation-imminent positions cannot grade well
        // no matter how deep the book is.
        if (r.underwater && s > 25) s = 25;
        else if (r.stressEquityBps >= 10_000 && s > 39) s = 39;
        r.score = uint256(s);
        r.grade = r.score >= 85 ? 0 : r.score >= 70 ? 1
            : r.score >= 55 ? 2 : r.score >= 40 ? 3 : 4;
    }
}
