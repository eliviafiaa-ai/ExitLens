// Exact integer-math mirror of contracts/RiskEngine.sol (plain USD
// numbers for frontend). All divisions truncate, as in Solidity, so
// frontend score == on-chain score for the same inputs.
function evaluate(inp) {
  const {notionalUsd, accountValue, marginUsed = 0, slippageBps,
    depth50BpsUsd = 0, depth100BpsUsd, vol24hBps, extLiquidityScore,
    maintMarginBps = 125} = inp || {};
  for (const [k, v] of Object.entries({notionalUsd, accountValue, marginUsed,
      slippageBps, depth50BpsUsd, depth100BpsUsd, vol24hBps,
      extLiquidityScore, maintMarginBps}))
    if (!Number.isFinite(v) || v < 0) throw new Error(`invalid ${k}`);
  if (!(notionalUsd > 0)) throw new Error('no position');
  if (maintMarginBps > 5000) throw new Error('maint margin too high');
  const div = (a, b) => Math.trunc(a / b);
  const ext = Math.min(extLiquidityScore, 100);
  const vol = Math.min(vol24hBps, 10000);
  const effSlip = Math.min(slippageBps, 10000);

  const exitCostUsd = notionalUsd * (effSlip + 5) / 10000;
  const exitCostEquityBps = accountValue > 0
    ? Math.min(10000, div(exitCostUsd * 10000, accountValue)) : 10000;

  const equityBps = div(accountValue * 10000, notionalUsd);
  const liqDistanceBps = equityBps > maintMarginBps ? equityBps - maintMarginBps : 0;
  const underwater = equityBps <= maintMarginBps;

  const stressBps = Math.min(10000, Math.max(300, div(vol * 3, 2)));
  const stressLossUsd = notionalUsd * stressBps / 10000;
  const stressEquityBps = accountValue > 0
    ? Math.min(10000, div(stressLossUsd * 10000, accountValue)) : 10000;

  let maxReduceBps = slippageBps <= 30 ? 10000
    : Math.min(10000, div(30 * 10000, slippageBps));
  if (depth50BpsUsd > 0)
    maxReduceBps = Math.min(maxReduceBps,
      Math.min(10000, div(depth50BpsUsd * 6000, notionalUsd)));

  let slipPen;
  if (slippageBps <= 25) slipPen = div(slippageBps, 5);
  else if (slippageBps <= 100) slipPen = 5 + div((slippageBps - 25) * 30, 75);
  else slipPen = 35 + Math.min(25, div((slippageBps - 100) * 25, 400));

  const coverageBps = Math.min(10000, div(depth100BpsUsd * 10000, notionalUsd));
  let depthPen = div((10000 - coverageBps) * 20, 10000);
  if (depth50BpsUsd > 0) {
    const cov50 = Math.min(5000, div(depth50BpsUsd * 10000, notionalUsd));
    depthPen += div((5000 - cov50) * 5, 5000);
  }

  const liqPen = liqDistanceBps < 2000
    ? Math.min(20, div(2000 - liqDistanceBps, 50)) : 0;

  let volPen = vol > 500 ? Math.min(10, div(vol - 500, 130)) : 0;
  if (stressBps > liqDistanceBps)
    volPen += 5 + Math.min(10, div(stressBps - liqDistanceBps, 200));

  const extAdj = ext >= 50 ? div(ext - 50, 5) : -div(50 - ext, 5);

  let score = Math.max(0, Math.min(100,
    100 - slipPen - depthPen - liqPen - volPen + extAdj));
  // Hard caps: liquidation-imminent positions cannot grade well.
  if (underwater) score = Math.min(score, 25);
  else if (stressEquityBps >= 10000) score = Math.min(score, 39);
  const grade = score >= 85 ? 'A' : score >= 70 ? 'B'
    : score >= 55 ? 'C' : score >= 40 ? 'D' : 'E';
  return {score, grade, exitCostUsd, exitCostEquityBps, liqDistanceBps,
    stressLossUsd, stressEquityBps, maxReduceBps, underwater,
    breakdown: {slipPen, depthPen, liqPen, volPen, extAdj}};
}
// Demo scenarios matching MockEL1Read + sample CoinGecko inputs.
// maintMarginBps: BTC max-lev 40x -> 125; thin alt max-lev 5x -> 1000.
const SCENARIOS = {
  whale: {label:'Whale BTC long (deep book)', notionalUsd:200000, accountValue:60000, marginUsed:40000,
    slippageBps:12, depth50BpsUsd:5000000, depth100BpsUsd:12000000, vol24hBps:210, extLiquidityScore:92, maintMarginBps:125},
  thin: {label:'Thin alt long (shallow book)', notionalUsd:90000, accountValue:60000, marginUsed:40000,
    slippageBps:420, depth50BpsUsd:8000, depth100BpsUsd:15000, vol24hBps:1800, extLiquidityScore:18, maintMarginBps:1000},
  leveraged: {label:'Leveraged BTC long (deep book, thin equity)', notionalUsd:500000, accountValue:60000, marginUsed:55000,
    slippageBps:30, depth50BpsUsd:5000000, depth100BpsUsd:12000000, vol24hBps:210, extLiquidityScore:92, maintMarginBps:125},
};
if (typeof module !== 'undefined') module.exports = {evaluate, SCENARIOS};
