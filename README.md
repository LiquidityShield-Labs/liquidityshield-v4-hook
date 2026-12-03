# LiquidityShield v4 Hook

> **Non-Custodial, Cryptographically Bounded Liquidity Defense Layer for Uniswap v4**

[![Ethereum Mainnet](https://img.shields.io/badge/Ethereum%20Mainnet-Verified%20Exact%20Match-10B981.svg)](https://etherscan.io/address/0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4#code)
[![Verification Suites](https://img.shields.io/badge/Verification%20Suites-348%20%2F%20348%20Passing-38BDF8.svg)](benchmarks/README.md)
[![Slither Audit](https://img.shields.io/badge/Slither%20v0.11.6-0%20High%20%2F%200%20Med-10B981.svg)](SECURITY.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.24729226.svg)](https://doi.org/10.5281/zenodo.24729226)

---

## Executive Thesis

Discrete-time Automated Market Makers suffer structural **Loss-Versus-Rebalancing (LVR)** and toxic adverse selection due to latency asymmetry between continuous off-chain price discovery and block-interval on-chain settlement.

**LiquidityShield v4** operates as a **non-custodial, cryptographically bounded Liquidity Defense Layer** for Uniswap v4:
- **Zero LP Principal Custody**: Liquidity remains strictly inside the canonical Uniswap v4 `PoolManager`. The hook implements only the `0x00C4` swap permission mask (`beforeSwap`, `afterSwap`, `afterSwapReturnDelta`) and reverts with `HookNotImplemented()` on all liquidity and donation callbacks.
- **EIP-712 Bounded Enforcement**: An isolated off-chain black-box execution oracle signs short-lived `DynamicFeeOverride` payloads (`384`-byte canonical `hookData`), verified on-chain by `AdaptiveFeeHookVerifier` and clamped by `LiquidityShieldV4Hook` within governance bounds (`[minFeePips, maxFeePips]`, capped globally at `MAX_FEE_PIPS = 1_000_000`).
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

## Dual-Regime Computer-Assisted Verification Summary

All empirical metrics are certified via **IEEE 754 directed outward-rounding interval arithmetic** (`[lo, hi]` enclosures at `2⁻⁵³` ULP machine precision) with **`0` dynamic memory allocations (`0 ZeroAllocGuard violations`)** across **`7,044,653`** verified real-world state transitions and **`348 / 348`** verification suites (`32,768` stateful property-based Foundry invariant calls, `0` reverts; Slither `v0.11.6`: `0 High / 0 Medium`):

| Empirical Metric / Enclosure | Ethereum Mainnet L1 (Jan–May 2026) | Arbitrum One L2 (`185.96 hrs` Stress) |
| :--- | :---: | :---: |
| **Block Span** | `24,136,053` → `25,218,797` | `526,265,264` → `528,594,154` |
| **Verified Swaps** | `6,495,498` (`27,111,105` raw; `PAR1`-gated) | `549,155` (`237,327` strict institutional) |
| **Contraction Factor (`k < 1`)** | `[0.9998889955569699, 0.999888996761089]` | `[0.003616337056431174, 0.003616337056813516]` |
| **Critical Depletion (`ν_c`)** | `[673.7199226581185, 673.7199229481622]` | `[1.8907114757286962, 1.8907114757306343]` |
| **Collapse Exponent (`α`)** | `[0.9927445049613922, 0.9927445091577914]` | `[0.17912553320032645, 0.17912553320169838]` |
| **Boundary-Slip Threshold (`β_c`)** | `[2.9934125479239455e-6, 2.993412547923949e-6]` | `[0.05999999999999996, 0.060000000000000026]` |
| **Post-Impact Fee Capture (USD)** | `$24,372,371.50` (`[24372371.486769807, 24372371.5164266]`) | `$186,190.88` (`[186190.88178909474, 186190.88181092017]`) |
| **Pre-Impact LVR Prevented (USD)** | *Calibrated on Synchronized CEX-DEX L2 Stream* | `$39,110.52` (`[39110.51929733738, 39110.51930266126]`) |
| **Spectral Security Gap (`δ > 0`, bps)** | `[8.881784197001251e-16, 8.881784197001252e-16]` | `[24.999999999999996, 25.000000000000004]` |
| **Signing Latency / `ZeroAllocGuard`** | `0` violations (`6,495,498` signed traces) | `16.51 µs` P50 / `39.02 µs` P99 · `0` violations |

Full machine-verifiable summaries and SHA-256 digests are anchored in [`benchmarks/l1_long_horizon_summary.json`](benchmarks/l1_long_horizon_summary.json), [`benchmarks/l2_185_96h_stress_summary.json`](benchmarks/l2_185_96h_stress_summary.json), [`benchmarks/integrity_hashes.sha256`](benchmarks/integrity_hashes.sha256), and [`benchmarks/verify/verify_enclosures.py`](benchmarks/verify/verify_enclosures.py).

---

## Hard Safety Invariants Matrix

| ID | Invariant | On-Chain Enforcement | Verification |
| :--- | :--- | :--- | :--- |
| **`INV-01`** | **Zero LP Principal & ETH Custody** | No `receive()`, `fallback()`, or ERC-20 custody; all non-swap hooks revert `HookNotImplemented()` | [`InvariantsTest`](contracts/test/Invariants.t.sol) |
| **`INV-02`** | **Hard Fee Ceiling & Clamping** | `minFeePips <= defaultPoolFeeBps <= maxFeePips <= MAX_FEE_PIPS` (`1_000_000`) | [`InvariantsTest`](contracts/test/Invariants.t.sol) · [`FuzzingTest`](contracts/test/Fuzzing.t.sol) |
| **`INV-03`** | **Protocol Share Cap & No Double-Charge** | `protocolFeeShareBps <= MAX_PROTOCOL_SHARE_BPS` (`5_000` = `50%`); `lpFeePips = clampedFeePips - protocolFeePips` | [`FuzzingTest`](contracts/test/Fuzzing.t.sol) |
| **`INV-04`** | **Block, Timestamp & Nonce Replay Protection** | `validUntilBlock`, `validUntilTimestampMs`, `usedNonces[poolId][nonce]`, `minValidNonce`, EIP-2 low-`s` | [`InvariantsTest`](contracts/test/Invariants.t.sol) · [`FuzzingTest`](contracts/test/Fuzzing.t.sol) |
| **`INV-05`** | **Non-Reverting Defensive Liveness** | `beforeSwap` `try/catch` boundary emits `DefensiveFeeFallbackTriggered` on any invalid `hookData` | [`InvariantsTest`](contracts/test/Invariants.t.sol) · [`FuzzingTest`](contracts/test/Fuzzing.t.sol) |

---

## Repository Navigation Map

```text
liquidityshield-v4-hook/
├── README.md                                                     # Institutional overview, Mainnet registry & telemetry
├── SECURITY.md                                                   # Security policy, key separation & disclosure protocol
├── CHANGELOG.md                                                  # Release & deployment audit log
├── CONTRIBUTING.md                                               # Contributor guardrails & local verification workflow
├── LICENSE                                                       # MIT License
├── CITATION.cff                                                  # GitHub / Zenodo academic citation metadata (v1.1.0)
├── .github/workflows/ci.yml                                      # Foundry CI + SHA-256 / IEEE 754 enclosure verifier
├── contracts/
│   ├── foundry.toml                                              # Solc 0.8.26, Cancun EVM, fuzz & invariant config
│   ├── .gas-snapshot                                             # Formal Foundry gas snapshot bounds
│   ├── src/
│   │   ├── LiquidityShieldV4Hook.sol                             # Exact Sourcify-verified Mainnet Hook (0x2ace...40c4)
│   │   ├── AdaptiveFeeHookVerifier.sol                           # Exact Sourcify-verified Mainnet Verifier (0x10Fa...708e)
│   │   └── interfaces/
│   │       ├── ILiquidityShieldV4Hook.sol
│   │       └── IAdaptiveFeeHookVerifier.sol
│   ├── test/
│   │   ├── helpers/TestHarness.sol                               # Deterministic MockPoolManager & CREATE2 0x00C4 deployer
│   │   ├── Invariants.t.sol                                      # Stateful invariant suite (INV-01..INV-05, 32,768 calls)
│   │   └── Fuzzing.t.sol                                         # Property-based fuzz & boundary test suite
│   └── script/
│       ├── VerifyDeployment.s.sol                                # Deterministic Mainnet deployment verifier
│       ├── DeployAndVerifyTestnet.s.sol                          # Public testnet CREATE2 deployer & 5-scenario verifier
│       └── FallbackTestnetPoolManager.sol                        # Isolated local Anvil fallback PoolManager
├── scripts/
│   ├── run-testnet-live.sh                                       # One-command --dry-run (Anvil fork) & --live testnet runner
│   └── generate-testnet-proof.mjs                                # Broadcast artifact parser -> docs/TESTNET_PROOF.md
├── benchmarks/
│   ├── README.md                                                 # Dual-regime methodology & SHA-256 verification guide
│   ├── l1_long_horizon_summary.json                              # Ethereum Mainnet L1 summary (6,495,498 verified swaps)
│   ├── l2_185_96h_stress_summary.json                            # Arbitrum One L2 stress summary (185.96 hrs, 549,155 swaps)
│   ├── integrity_hashes.sha256                                   # Canonical SHA-256 audit artifact digests
│   ├── gas_profile.md                                            # Contract bytecode sizes & gas snapshot profile
│   └── verify/
│       └── verify_enclosures.py                                  # Zero-dependency SHA-256 & IEEE 754 enclosure auditor
├── docs/
│   ├── ARCHITECTURE.md                                           # Separation of powers, 384B hookData & EIP-1153 layout
│   ├── SECURITY_MODEL.md                                         # Adversarial threat matrix & Slither v0.11.6 disposition
│   ├── INTEGRATION.md                                            # Institutional integration spec, invariants & gas benchmarks
│   └── TESTNET_PROOF.md                                          # Automated public testnet / dry-run cryptographic proof
└── research/
    ├── README.md                                                 # Quantitative Research Hub & publication index
    ├── paper1_execution_latency_and_contraction.md               # Paper 01: Latency Asymmetry & Banach Contraction (k < 1)
    ├── paper2_boundary_depletion_and_onsager_dissipation.md      # Paper 02: Boundary Depletion (nu_c, alpha) & Onsager LVR
    ├── paper3_formal_hook_security_and_invariants.md             # Paper 03: Formal Hook Invariants & Spectral Gap (delta > 0)
    └── latex/                                                    # Self-contained IEEE/arXiv/SSRN .tex manuscripts
```

---

## One-Command Local Verification

```bash
python benchmarks/verify/verify_enclosures.py
cd contracts && forge test -vvv
```

For full CI parity (formatting, contract bytecode sizes, tests, gas snapshot, and SHA-256 interval verification):

```bash
python benchmarks/verify/verify_enclosures.py
cd contracts
forge fmt --check
forge build --sizes
forge test -vvv
forge snapshot --check
```

### Public Testnet Pipeline (`$0` Cost)

See [`docs/INTEGRATION.md`](docs/INTEGRATION.md) for the full institutional integration specification and [`.env.example`](.env.example) for faucet setup:

```bash
# 1. Local Anvil fork dry-run ($0 cost, executes deployment + all 5 scenarios)
bash scripts/run-testnet-live.sh --dry-run

# 2. Live public testnet broadcast + proof generation (Base Sepolia / Arbitrum Sepolia)
bash scripts/run-testnet-live.sh --live
```

---

**Official Website:** [https://liquidityshield.io](https://liquidityshield.io) · **Contact:** `contact@liquidityshield.io`
