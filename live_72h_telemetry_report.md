# LiquidityShield v4 — Archived 51.60-Hour Testnet Telemetry & Execution Report

> **Generated:** `2026-12-05T18:03:53Z` (`2026-12-05T21:03:53+03:00`)
> **Scope note:** This report archives the **51.60-hour continuous window** (`71.7%` of a planned 72h run) of the **Base Sepolia (`84532`) signing/verification bridge** on `liquidityshield-vps` prior to VPS decommission. Ethereum Mainnet was checked read-only: **no engine transactions, rebalances, or fee updates were observed there.** Mainnet figures below are therefore state checks, not execution counts.

## 1. System Health & Uptime

| Component | Status | Telemetry |
| :--- | :---: | :--- |
| Bridge (`tmux: ls-testnet-bridge`) | **ARCHIVED** | `liquidityshield-vps:/opt/liquidityshield-testnet-bridge` (decommissioned) |
| Window | Archived | `2026-12-03T14:26:59Z` → `2026-12-05T18:02:51Z` |
| Duration | **51.60 h** | `185,751 s` continuous archived window (`71.7%` of planned 72h window) |
| Cycles | **99.97% pass** | `15,073` total · **`15,069` verified** · `4` errors |
| Errors | Stable | Last error `2026-12-03T18:57Z`; **none in the last ~47 h**; last 5 cycles all verified |
| Round-trip latency | Nominal | min `180 ms` · avg **`315 ms`** · max `11,104 ms` (L2 blocks `66,930,751 → 67,859,513`) |
| Ethereum Mainnet RPC | Online | head `26,565,641` |

## 2. On-Chain Execution & Invariants

**Ethereum Mainnet (read-only):** Hook `0x2aceC208…40c4` and Verifier `0x10FaEd56…708e` hold `0` ETH; `totalAccruedProtocolFees = 0`; `0` hook events in the last 500 blocks; fee bounds `min 100 / default 500 / max 10,000` pips, protocol share `1,500` bps (all unchanged).

**Base Sepolia:** `15/15` deployment + scenario txs succeeded (`6,596,346` gas); `15,069` off-chain-signed `verifyFeeOverride` calls verified by authorized signer `0x7332…F312`. These are `eth_call` verifications, not state-changing transactions.

| Invariant | Status | Evidence |
| :--- | :---: | :--- |
| INV-01 zero custody | Held | `0` ETH on Mainnet hook/verifier; Base Sepolia custody check passed at deployment |
| INV-02 fee ceilings | Held | `100 ≤ 500 ≤ 10,000 ≤ 1,000,000` read live on Mainnet |
| INV-03 protocol share cap | Held | `1,500 ≤ 5,000` bps read live |
| INV-04 expiry/nonce/replay | Held | Replay and expired payloads fell back to default fee in the 5-scenario run; continuous verification clean |
| INV-05 non-reverting liveness | Held | All fallback scenarios settled with no revert |

*Caveat:* INV-01..05 were exercised by the Base Sepolia scenarios and the Foundry suite; Mainnet shows no swap activity to validate them under live load.

## 3. Performance Metrics

- Scenario 1 (500 pips): output `999.4001`, protocol fee `0.074960`.
- Scenario 2 (10,000 pips): output `989.7167`, protocol fee `1.486805` → **`9.683393` tokens** retained by the pool vs Scenario 1.
- Fallback swaps: `131,254`–`155,762` gas; override swaps `217,329`–`324,645` gas.
- Signing latency benchmark `16.51 µs` P50 / `39.02 µs` P99 (prior benchmark, not re-measured); live public-RPC round trip averages `315 ms`.
- These are controlled testnet scenarios; **no real LVR-mitigation data exists for this window.**

## 4. Public Visibility

| Surface | Status |
| :--- | :--- |
| Etherscan (Mainnet) | Hook and Verifier contracts live ([hook](https://etherscan.io/address/0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4#code), [verifier](https://etherscan.io/address/0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e#code)) |
| BaseScan (Base Sepolia) | Live, see `docs/TESTNET_PROOF.md` |
| GitHub PR #106 (`fewwwww/awesome-uniswap-hooks`) | **Open**, not merged, `0` comments |
| Uniswap Forum Topic #26380 | **Open**, `1` post, `4` views, no replies |

## 5. Actionable Summary

- **No parameter tuning needed.** The archived 51.60-hour Base Sepolia bridge run (`15,069 / 15,073` verified, `99.97%` pass rate) is sealed as-is.
- Neither external submission has received any response yet.
- If a true Mainnet canary is intended, note it is not running yet: only the archived Base Sepolia bridge run is recorded here.
