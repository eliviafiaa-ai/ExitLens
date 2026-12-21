const {test} = require('node:test'); const assert = require('node:assert');
const {evaluate, SCENARIOS} = require('../src/riskEngine');

test('whale deep book grades A, cheap exit, exact parity values', () => {
  const r = evaluate(SCENARIOS.whale);
  assert.strictEqual(r.grade, 'A'); assert.strictEqual(r.score, 100);
  assert.strictEqual(r.exitCostUsd, 340); assert.strictEqual(r.maxReduceBps, 10000);
  assert.strictEqual(r.liqDistanceBps, 2875); // 30% equity - 1.25% maint
});
test('thin market grades E honestly, expensive exit, small safe reduce', () => {
  const r = evaluate(SCENARIOS.thin);
  assert.strictEqual(r.grade, 'E'); assert.strictEqual(r.score, 9);
  assert.strictEqual(r.exitCostUsd, 3825);
  assert.strictEqual(r.maxReduceBps, 533); // depth50 cap binds, not slippage model
  assert.deepStrictEqual(r.breakdown, {slipPen:55, depthPen:20, liqPen:0, volPen:10, extAdj:-6});
});
test('leveraged deep book: liq distance drives penalty, grade B', () => {
  const r = evaluate(SCENARIOS.leveraged);
  assert.strictEqual(r.grade, 'B'); assert.strictEqual(r.liqDistanceBps, 1075);
  assert.strictEqual(r.breakdown.liqPen, 18);
});
test('CoinGecko volatility drives stress loss AND score', () => {
  const lo = evaluate({...SCENARIOS.whale, vol24hBps:100});
  const hi = evaluate({...SCENARIOS.whale, vol24hBps:2000});
  assert.ok(hi.stressLossUsd > lo.stressLossUsd * 3);
  assert.ok(hi.score < lo.score, 'vol must penalize score, not just report');
});
test('liquidation-under-stress penalized', () => {
  // liq distance 1075bps; vol 1000 -> stress 1500bps > liq distance
  const calm = evaluate({...SCENARIOS.leveraged, vol24hBps:210});
  const wild = evaluate({...SCENARIOS.leveraged, vol24hBps:1000});
  assert.ok(wild.breakdown.volPen >= 5);
  assert.ok(wild.score < calm.score);
});
test('maintenance margin rate moves liq distance', () => {
  const btc = evaluate({...SCENARIOS.whale, maintMarginBps:125});
  const alt = evaluate({...SCENARIOS.whale, maintMarginBps:1000});
  assert.strictEqual(btc.liqDistanceBps - alt.liqDistanceBps, 875);
});
test('underwater when equity <= maintenance requirement', () => {
  const r = evaluate({...SCENARIOS.whale, accountValue:2000}); // 1% < 1.25%
  assert.strictEqual(r.underwater, true); assert.strictEqual(r.liqDistanceBps, 0);
  assert.ok(r.score < 70);
});
test('zero equity does not divide by zero', () => {
  const r = evaluate({...SCENARIOS.whale, accountValue:0});
  assert.strictEqual(r.exitCostEquityBps, 10000);
  assert.strictEqual(r.stressEquityBps, 10000);
  assert.strictEqual(r.underwater, true);
});
test('ext liquidity clamped to 0..100', () => {
  const a = evaluate({...SCENARIOS.thin, extLiquidityScore:100});
  const b = evaluate({...SCENARIOS.thin, extLiquidityScore:100000});
  assert.strictEqual(a.score, b.score);
  assert.strictEqual(b.breakdown.extAdj, 10);
});
test('exit cost capped at ~100% of notional', () => {
  const r = evaluate({...SCENARIOS.thin, slippageBps:50000});
  assert.ok(r.exitCostUsd <= SCENARIOS.thin.notionalUsd * 10005 / 10000);
  assert.strictEqual(r.breakdown.slipPen, 60); // concave cap
});
test('depth50 unknown (0) skips depth cap, known depth caps reduce', () => {
  const unknown = evaluate({...SCENARIOS.thin, depth50BpsUsd:0});
  assert.strictEqual(unknown.maxReduceBps, 714); // slippage model only
  assert.ok(evaluate(SCENARIOS.thin).maxReduceBps < unknown.maxReduceBps);
});
test('score monotonic in slippage, depth, volatility', () => {
  let prev = 101;
  for (const s of [0, 10, 25, 50, 100, 200, 420, 1000]) {
    const r = evaluate({...SCENARIOS.whale, slippageBps:s});
    assert.ok(r.score <= prev, `slippage ${s}`); prev = r.score;
  }
  prev = -1;
  for (const d of [0, 10000, 50000, 100000, 200000, 1000000]) {
    const r = evaluate({...SCENARIOS.thin, depth100BpsUsd:d, depth50BpsUsd:0});
    assert.ok(r.score >= prev, `depth ${d}`); prev = r.score;
  }
  prev = 101;
  for (const v of [0, 200, 500, 1000, 1800, 3000]) {
    const r = evaluate({...SCENARIOS.thin, vol24hBps:v});
    assert.ok(r.score <= prev, `vol ${v}`); prev = r.score;
  }
});
test('invalid inputs throw', () => {
  assert.throws(() => evaluate({...SCENARIOS.whale, notionalUsd:0}), /no position/);
  assert.throws(() => evaluate({...SCENARIOS.whale, slippageBps:NaN}), /invalid/);
  assert.throws(() => evaluate({...SCENARIOS.whale, accountValue:-1}), /invalid/);
  assert.throws(() => evaluate({...SCENARIOS.whale, maintMarginBps:6000}), /maint/);
  assert.throws(() => evaluate(null), /invalid/);
});
test('high leverage (thin equity) lowers score', () => {
  const safe = evaluate(SCENARIOS.whale);
  const lev = evaluate({...SCENARIOS.whale, accountValue:30000});
  assert.ok(lev.score < safe.score);
  assert.strictEqual(lev.liqDistanceBps, 1375);
});
