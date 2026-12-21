# LiquidityShield v4 — Completed 72-Hour Testnet Telemetry & Execution Report

> **Window Completed:** `2026-12-03T14:26:59Z` → `2026-12-06T14:26:56Z` (`259,195 s` = **`72.00 h`**, `100.0%` complete)
> **Scope note:** This report records the completed **72.00-hour continuous run** of the **Base Sepolia (`84532`) signing/verification bridge** (`bridge-72h.jsonl`, `4,522,030` bytes, `21,063` cycles). Ethereum Mainnet was checked read-only: **no engine transactions, rebalances, or fee updates were observed there.** Mainnet figures below are therefore state checks, not execution counts.

## 1. System Health & Uptime

| Component | Status | Telemetry |
| :--- | :---: | :--- |
| Bridge (`bridge-72h.jsonl`) | **COMPLETED** | Archived from `/opt/liquidityshield/liquidityshield-testnet-bridge/logs/bridge-72h.jsonl` |
| Window | Completed | `2026-12-03T14:26:59Z` → `2026-12-06T14:26:56Z` |
| Duration | **72.00 h (100%)** | `259,195 s` continuous completed run |
| Cycles | **99.98% pass** | `21,063` total · **`21,059` verified** · `4` errors (`0.02%`) |
| Errors | Stable | `2× verifyFeeOverride` + `2× hashTypedDataV4` transient RPC `cast call` errors; last error `2026-12-03T18:57Z` (**0 errors in final ~67.5 h**) |
| Round-trip latency | Nominal | min `180 ms` · avg **`298 ms`** · P50 `241 ms` · P99 `1,001 ms` · max `11,104 ms` (L2 blocks `66,930,751 → 68,226,735`) |
| Ethereum Mainnet RPC | Online | head `26,565,641` |

## 2. On-Chain Execution & Invariants

**Ethereum Mainnet (read-only):** Hook `0x2aceC208…40c4` and Verifier `0x10FaEd56…708e` hold `0` ETH; `totalAccruedProtocolFees = 0`; `0` hook events in the last 500 blocks; fee bounds `min 100 / default 500 / max 10,000` pips, protocol share `1,500` bps (all unchanged).

**Base Sepolia:** `15/15` deployment + scenario txs succeeded (`6,596,346` gas); `21,059` off-chain-signed `verifyFeeOverride` calls verified by authorized signer `0x7332…F312` across `72.00` hours. These are `eth_call` verifications, not state-changing transactions.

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

- **No parameter tuning needed.** The completed 72.00-hour Base Sepolia bridge run (`21,059 / 21,063` verified, `99.98%` pass rate, `0` errors in the final ~67.5 h) is sealed.
- Neither external submission has received any response yet.
- If a true Mainnet canary is intended, note it is not running swap load yet: only the completed 72.00h Base Sepolia bridge run is recorded here.
