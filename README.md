# ExitLens — Hyperliquid Exit Risk Auditor

**Can you actually exit your Hyperliquid position?**

ExitLens is a read-only exit-risk audit for Hyperliquid perpetual positions,
built for the **Elysium Precompiles Hackathon** (Kinetiq, on TAIKAI;
build window 21 Jan–4 Feb 2027). It combines HyperCore position / margin /
mark / order-book depth / expected-slippage reads — via the Elysium
**EL1Read** precompile in the final build — with **CoinGecko** volatility and
external-liquidity data to produce an honest **A–E exitability grade**, a
realistic full-exit cost, and a safe reduce size. Audits can be recorded as
on-chain snapshots that anyone can verify.

No custody, no EL1Write, no trade execution. Educational only — not
financial advice. The grade reflects exit risk; it is never inflated to look
better (a thin market grades E, and stays E).

- **Live demo:** https://eliviafiaa-ai.github.io/ExitLens/
- **Repo:** https://github.com/eliviafiaa-ai/ExitLens

> **Pre-existing work, declared honestly:** this prototype (contracts,
> scoring, tests, BSC-testnet deployment, demo) was built before the build
> window. The build-window work is the official EL1Read adapter, Elysium
> testnet deployment, CoinGecko Analyst integration, and final demo/video.

## How it works

1. Paste any Hyperliquid address (no wallet needed to audit).
2. CoinGecko inputs are fetched live (see below) and passed to the contract.
3. `ExitLens.audit(user, market, vol24hBps, extLiquidityScore, maintMarginBps)`
   reads position, margin, book depth and expected slippage through the
   `IEL1Read` adapter, enforces HyperCore data freshness in-contract
   (rejects future/stale timestamps, zero mark, crossed book), scores the
   position with the pure `RiskEngine` library, stores a snapshot and emits
   `Audited`.
4. The demo simulates `audit()` with `eth_call` against the deployed
   contract (no gas, no write), reads `snapshotCount()` / `snapshots(i)`
   live, and optionally records a real snapshot with a BSC-testnet wallet.

## Scoring (honest, no grade inflation)

Score = 100 − penalties, all integer math; the JS mirror
(`src/riskEngine.js`) matches Solidity exactly, so the frontend fallback
score equals the on-chain score for the same inputs.

- **Slippage** (full-close, concave): 25 bps → −5, 100 bps → −35,
  ≥500 bps → −60.
- **Depth**: coverage within 100 bps vs notional (≤ −20) plus near-touch
  50 bps depth (≤ −5).
- **Liquidation distance**: adverse move that brings equity down to the
  maintenance-margin requirement (rate per market, e.g. BTC 125 bps);
  under 20% penalized ≤ −20.
- **CoinGecko volatility**: penalized directly above 5%/day (≤ −10) plus a
  liquidation-under-stress penalty (≤ −15). Stress move =
  max(3%, 1.5 × |24h change|), capped at 100%.
- **External liquidity**: ±10 around a score of 50.
- **Hard caps**: underwater (equity ≤ maintenance) score ≤ 25; a stress
  move wiping out equity score ≤ 39.
- **Safe reduce** = min(slippage model 30/fullSlippage,
  visible depth50 × 0.6 / notional). Exit cost capped at ~100% of notional.

Verified examples: deep BTC book → **grade A, score 100, exit cost $340**;
thin alt book under simulated stress → **grade E, score 9, exit cost
$3,825, safe reduce 5.33%**.

## CoinGecko integration (sponsor bounty)

CoinGecko data drives product decisions, not just a price display: the same
position grades differently when CoinGecko inputs change (try the demo's
live vs simulated-stress modes).

| Endpoint | Fields used | Decision it drives |
|---|---|---|
| `GET https://api.coingecko.com/api/v3/simple/price?ids=bitcoin&vs_currencies=usd&include_24hr_vol=true&include_24hr_change=true` | `usd_24h_change` | `vol24hBps = round(|change| × 100)` → stress scenario size + volatility score penalty |
| same | `usd_24h_vol` | `extLiquidityScore` via log scale ($10M/day → 0, ~$20B/day → 100) → external-liquidity grade adjustment |
| same | `usd` | spot reference shown next to the grade |

The prototype uses CoinGecko's free public endpoint from the browser (no
key). In the build window this moves behind the hackathon Analyst plan key
(server-side, never in the repo/browser), with caching and per-asset ids.
CoinGecko inputs are recorded in every on-chain snapshot call, so any grade
is reproducible from its inputs.

## Deployment (21 Dec 2026, pre-window prototype)

Elysium testnet (99801) RPC is live, but every faucet was gated (official
429 bot wall, QuickNode requires mainnet balance, captcha elsewhere), and
the official EL1Read address/ABI is not public yet. So the prototype is
deployed on **BSC testnet (chain 97)** with `MockEL1Read` (deterministic
deep-BTC market 0 + thin-alt market 1) until EL1Read + faucet access land.
Position/book data is mock; the contract, scoring, freshness checks,
snapshot storage and CoinGecko inputs are live. See `deployments.json`.

- ExitLens: [`0xAD0c27Fc8c317C0838a121858d73fFe38c75fd08`](https://testnet.bscscan.com/address/0xAD0c27Fc8c317C0838a121858d73fFe38c75fd08)
- MockEL1Read: `0xF9ad4B80049c3b51bFC8012488D9C3F68D1071c0`
- Audit tx, deep BTC + live CoinGecko vol: `ae792622ddd3146d1e24c09dc304e4a3dc38e4f020cffda0cf01e10dd0ff50d1` — grade A, score 100, exit cost $340
- Audit tx, thin alt + simulated stress: `18afa7642d10f61c5f3d3decfb1ea25d29a8dc5b4a5d93fd0e44b23b80f8230f` — grade E, score 9, exit cost $3,825

## Layout

- `contracts/IEL1Read.sol` — adapter interface for the EL1Read precompile
  (official address/ABI TBD; swap implementation without touching logic)
- `contracts/MockEL1Read.sol` — deterministic mock (deep BTC + thin alt)
- `contracts/RiskEngine.sol` — pure scoring library
- `contracts/ExitLens.sol` — freshness checks, audit, snapshot + event
- `src/riskEngine.js` — exact JS mirror of the scoring (frontend fallback)
- `frontend/index.html` — live demo (CoinGecko + contract `eth_call`)
- `scripts/compile.js` — solc compile check
- `scripts/build-pages.js` — builds the GitHub Pages bundle in `dist-pages/`
- `test/` — `node:test` suite (14 tests)
- `deployments.json` — addresses, tx hashes, deployment notes

## Run locally

```bash
npm install
npm run compile   # solc 0.8.28, optimizer 200 runs
npm test          # 14/14
npm run build:pages
# then open frontend/index.html, or serve dist-pages/
```

The demo talks to BSC testnet via `https://bsc-testnet.publicnode.com` and
to CoinGecko's public endpoint; if either is unreachable it falls back to
the local JS scoring mirror and labels the source on screen.

## Status / honesty / roadmap

- EL1Read is not fully live on Elysium testnet as of Dec 2026
  (block/freshness reads only); adapter + mock are used until the official
  precompile ships. EL1Read data is sequencer-attested, not proven by
  HyperCore — freshness is therefore enforced in-contract.
- Build window (21 Jan–4 Feb 2027): probe EL1Read day 1, point the adapter
  at the official precompile, deploy on Elysium testnet (99801), CoinGecko
  Analyst key + per-asset data, final demo + video, submit on TAIKAI
  (main track + CoinGecko bounty).
- Later: snapshot history/leaderboard (Goldsky), spot context (Zerion),
  one-click reduce via EL1Write as roadmap only — v1 stays read-only.

## License

MIT
