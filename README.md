# LiquidityShield v4 Hook

> **Non-Custodial, Cryptographically Bounded Liquidity Defense Layer for Uniswap v4**

[![Ethereum Mainnet](https://img.shields.io/badge/Ethereum%20Mainnet-Verified%20Exact%20Match-10B981.svg)](https://etherscan.io/address/0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4#code)
[![Foundry Invariants](https://img.shields.io/badge/Foundry%20%26%20Rust-345%20%2F%20345%20Passing-38BDF8.svg)](benchmarks/README.md)
[![Slither Audit](https://img.shields.io/badge/Slither%20v0.11.6-0%20High%20%2F%200%20Med-10B981.svg)](SECURITY.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

---

## Executive Thesis

Discrete-time Automated Market Makers suffer structural **Loss-Versus-Rebalancing (LVR)** and toxic adverse selection due to latency asymmetry between continuous off-chain price discovery and block-interval on-chain settlement.

**LiquidityShield v4** operates as a **non-custodial, cryptographically bounded Liquidity Defense Layer** for Uniswap v4:
- **Zero LP Principal Custody**: Liquidity remains strictly inside the canonical Uniswap v4 `PoolManager`. The hook implements only the `0x00C4` swap permission mask (`beforeSwap`, `afterSwap`, `afterSwapReturnDelta`) and reverts with `HookNotImplemented()` on all liquidity and donation callbacks.
- **EIP-712 Bounded Enforcement**: An isolated off-chain attestor signs short-lived `DynamicFeeOverride` payloads (`384`-byte canonical `hookData`), verified on-chain by `AdaptiveFeeHookVerifier` and clamped by `LiquidityShieldV4Hook` within governance bounds (`[minFeePips, maxFeePips]`, capped globally at `MAX_FEE_PIPS = 1_000_000`).
- **Atomic Zero-Double-Charge Split**: Protocol fee shares (`<= MAX_PROTOCOL_SHARE_BPS = 5_000`) accrue solely on executed swap deltas via ERC-6909 claims in `afterSwap`, while `beforeSwap` charges LPs only `lpFeePips = clampedFeePips - protocolFeePips`.
- **Non-Reverting Fail-Safe Liveness**: Empty, malformed (`!= 384` bytes), expired, or replayed `hookData` never reverts user swaps—falling back deterministically to `defaultPoolFeeBps` via `DefensiveFeeFallbackTriggered`.

---

## Live Ethereum Mainnet Registry (Chain ID `1`)

| Component | Address | Verification & Explorer |
| :--- | :--- | :--- |
| **`Uniswap v4 PoolManager`** | `0x000000000004444c5dc75cB358380D2e3dE08A90` | [Etherscan](https://etherscan.io/address/0x000000000004444c5dc75cB358380D2e3dE08A90) |
| **`LiquidityShieldV4Hook` (`0x00C4`)** | `0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4` | [Etherscan](https://etherscan.io/address/0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4#code) · [Sourcify](https://repo.sourcify.dev/contracts/full_match/1/0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4/) |
| **`AdaptiveFeeHookVerifier`** | `0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e` | [Etherscan](https://etherscan.io/address/0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e#code) · [Sourcify](https://repo.sourcify.dev/contracts/full_match/1/0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e/) |
| **`Ledger Cold Owner & Fee Recipient`** | `0x70e0939CF2bCDF5229aAe5fa882b0789BA550122` | [Etherscan](https://etherscan.io/address/0x70e0939CF2bCDF5229aAe5fa882b0789BA550122) |
| **`Isolated EIP-712 Operational Signer`** | `0x09afeE0560a6E0A60EA1f19AD3FbCFE470602336` | [Etherscan](https://etherscan.io/address/0x09afeE0560a6E0A60EA1f19AD3FbCFE470602336) |

*Mainnet Deployment Block: `26,523,286` • Configured Mainnet Bounds: `minFeePips = 100` (`1 bps`), `defaultPoolFeeBps = 500` (`5 bps`), `maxFeePips = 10_000` (`100 bps`), `protocolFeeShareBps = 1_500` (`15.00%`).*

---

## System Architecture

```mermaid
flowchart TD
    A["Off-Chain Sub-40µs Attestor (0x09af...2336)"] -->|"EIP-712 DynamicFeeOverride + 65B Sig (384B hookData)"| B["Router / Orderflow -> PoolManager.swap()"]
    B -->|"onlyPoolManager"| C["LiquidityShieldV4Hook.beforeSwap()"]
    C -->|"hookData == 0B or try/catch fail"| D["DefensiveFeeFallbackTriggered(poolId, defaultPoolFeeBps)"]
    D -->|"Return defaultPoolFeeBps | 0x400000"| E["Pool Executes Calm Baseline Swap (0 Protocol Fee)"]
    C -->|"384B hookData -> verifyFeeOverrideAndSplit()"| F["AdaptiveFeeHookVerifier.verifyAndApplyFeeOverride()"]
    F -->|"Validates chainId, poolId, block/ts expiry, nonce, EIP-2 low-s"| G["Clamp to [minFeePips, maxFeePips] & Split LP/Protocol"]
    G -->|"tstore metaSlot & nonceSlot; return lpFeePips | 0x400000"| H["LiquidityShieldV4Hook.afterSwap()"]
    H -->|"poolManager.mint ERC-6909 + emit DynamicFeeApplied"| I["Accrued Fees Claimed by Cold Ledger (0x70e0...0122)"]
```

<details>
<summary>Compact ASCII Architecture Fallback</summary>

```text
[Off-Chain Attestor (16.51 us P50)] ──(384B hookData: DynamicFeeOverride + sig65)──▶ [PoolManager.swap]
                                                                                              │
                                                                                              ▼
                                                                             [LiquidityShieldV4Hook.beforeSwap]
                                                                                              │
                                                ┌─────────────────────────────────────────────┴──────────────────────────────────────┐
                                                ▼ (Valid 384B Envelope)                                                              ▼ (Empty / Invalid / Expired)
                                [AdaptiveFeeHookVerifier.verifyAndApplyFeeOverride]                                  [emit DefensiveFeeFallbackTriggered]
                                                │                                                                                    │
                                                ▼                                                                                    ▼
                        Clamp [minFeePips, maxFeePips] -> tstore -> afterSwap (ERC-6909 mint)                          Apply defaultPoolFeeBps (Non-Reverting)
```

</details>

---

## Empirical Telemetry Highlights

Stress-tested across **7 days of live high-frequency Arbitrum One production liquidity flow** (`blocks 526,265,264–528,594,154`, `2026-11-21 14:43 UTC → 2026-11-29 15:40 UTC`) prior to Ethereum Mainnet launch:

| Telemetry Metric | Observed (`95.68%` Uptime) | `100%` Continuous-Uptime Adjusted |
| :--- | :---: | :---: |
| **Observation Window** | `192.95 hrs` (`184.62 hrs` active, `0` crashes) | `192.95 hrs` (Dedicated Private RPC / IPC) |
| **Public RPC Quota Gap** | `8.33 hrs` (`29,986.9s`, `102,353` blocks) | Eliminated via dedicated node (`+$6,586.53` uplift) |
| **Swaps & Notional Volume** | `237,287` swaps (`$193.18M` / `$193,182,300.11`) | Scaled `1.0451x` continuous continuity |
| **Extra Dynamic Fees Captured** | `$145,985.84` | `$152,572.37` |
| **Pre-Impact LVR Prevented** | `$5,145.61` | `$5,377.77` |
| **Post-Impact Capture** | `$42,398.97` | `$44,311.91` |
| **Attestor Signing Latency** | `16.51 µs` P50 / `39.02 µs` P99 | `0 ms` artificial lag (`150 ms` synthetic penalty survived) |
| **Full Audit Verification Suite** | **`345 / 345` Passing** (`120` Foundry + `225` Rust) | **Slither `v0.11.6`**: `0 High / 0 Medium` |

Full audit artifacts and SHA-256 digests are anchored in [`benchmarks/README.md`](benchmarks/README.md) and [`benchmarks/integrity_hashes.sha256`](benchmarks/integrity_hashes.sha256).

---

## Hard Safety Invariants Matrix

| ID | Invariant | On-Chain Enforcement | Verification |
| :--- | :--- | :--- | :--- |
| **`INV-01`** | **Zero LP Principal & ETH Custody** | No `receive()`, `fallback()`, or ERC-20 custody; all non-swap hooks revert `HookNotImplemented()` | [`InvariantsTest`](contracts/test/Invariants.t.sol) |
| **`INV-02`** | **Hard Fee Ceilings & Clamping** | `minFeePips <= defaultPoolFeeBps <= maxFeePips <= MAX_FEE_PIPS` (`1_000_000`) | [`InvariantsTest`](contracts/test/Invariants.t.sol) · [`FuzzingTest`](contracts/test/Fuzzing.t.sol) |
| **`INV-03`** | **Protocol Share Cap & No Double-Charge** | `protocolFeeShareBps <= MAX_PROTOCOL_SHARE_BPS` (`5_000` = `50%`); `lpFeePips = clampedFeePips - protocolFeePips` | [`FuzzingTest`](contracts/test/Fuzzing.t.sol) |
| **`INV-04`** | **Block, Timestamp & Nonce Replay Protection** | `validUntilBlock`, `validUntilTimestampMs`, `usedNonces[poolId][nonce]`, `minValidNonce`, EIP-2 low-`s` | [`InvariantsTest`](contracts/test/Invariants.t.sol) · [`FuzzingTest`](contracts/test/Fuzzing.t.sol) |
| **`INV-05`** | **Non-Reverting Defensive Liveness** | `beforeSwap` `try/catch` boundary emits `DefensiveFeeFallbackTriggered` on any invalid `hookData` | [`InvariantsTest`](contracts/test/Invariants.t.sol) · [`FuzzingTest`](contracts/test/Fuzzing.t.sol) |

---

## Repository Navigation Map

```text
liquidityshield-v4-hook/
├── README.md                              # Institutional overview, Mainnet registry & telemetry
├── SECURITY.md                            # Security policy, key separation & disclosure protocol
├── CHANGELOG.md                           # Release & deployment audit log
├── CONTRIBUTING.md                        # Contributor guardrails & local verification workflow
├── LICENSE                                # MIT License
├── .github/workflows/ci.yml               # Foundry fmt, build --sizes, test & gas snapshot CI
├── contracts/
│   ├── foundry.toml                       # Solc 0.8.26, Cancun EVM, fuzz & invariant config
│   ├── .gas-snapshot                      # Formal Foundry gas snapshot bounds
│   ├── src/
│   │   ├── LiquidityShieldV4Hook.sol      # Exact Sourcify-verified Mainnet Hook (0x2ace...40c4)
│   │   ├── AdaptiveFeeHookVerifier.sol    # Exact Sourcify-verified Mainnet Verifier (0x10Fa...708e)
│   │   └── interfaces/
│   │       ├── ILiquidityShieldV4Hook.sol
│   │       └── IAdaptiveFeeHookVerifier.sol
│   ├── test/
│   │   ├── helpers/TestHarness.sol        # Deterministic MockPoolManager & CREATE2 0x00C4 deployer
│   │   ├── Invariants.t.sol               # Stateful invariant suite (INV-01..INV-05)
│   │   └── Fuzzing.t.sol                  # Property-based fuzz & boundary test suite
│   └── script/
│       └── VerifyDeployment.s.sol         # Deterministic Mainnet deployment verifier
├── benchmarks/
│   ├── README.md                          # Stress-test methodology & SHA-256 verification guide
│   ├── 200h_execution_summary.json        # Structured L2 stress-test & Mainnet audit JSON
│   ├── integrity_hashes.sha256            # Canonical SHA-256 audit artifact digests
│   └── gas_profile.md                     # Contract bytecode sizes & gas snapshot profile
├── docs/
│   ├── ARCHITECTURE.md                    # Separation of powers, 384B hookData & EIP-1153 layout
│   ├── SECURITY_MODEL.md                  # Adversarial threat matrix & Slither v0.11.6 disposition
│   └── INTEGRATION_GUIDE.md               # Pool init, hookData encoding & event indexing guide
└── research/
    ├── README.md                          # Quantitative Research Hub & publication index
    ├── 01_latency_asymmetry_vault_gating.md
    ├── 02_tick_edge_boundary_depletion.md
    └── 03_non_custodial_hook_invariants.md
```

---

## One-Command Local Verification

```bash
cd contracts && forge test -vvv
```

For full CI parity (formatting, contract bytecode sizes, tests, and gas snapshot verification):

```bash
cd contracts
forge fmt --check
forge build --sizes
forge test -vvv
forge snapshot --check
```

---

**Official Website:** [https://liquidityshield.io](https://liquidityshield.io) · **Contact:** `contact@liquidityshield.io`
