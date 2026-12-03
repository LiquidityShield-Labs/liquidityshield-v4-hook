# Changelog

All notable releases and verified deployment milestones for `LiquidityShield-Labs/liquidityshield-v4-hook` are documented in this file.

## [1.1.0] - 2026-12-01 (Dual-Regime L1/L2 Interval-Verified Research Release)

### Added
- **Publication-Grade Quantitative Research Series (`research/`)**:
  - `research/paper1_execution_latency_and_contraction.md`: Sub-Block Execution Latency, Continuous-Time CEX-DEX Divergence, and Banach Contraction ($k < 1$) via Atomic `beforeSwap` Attestations.
  - `research/paper2_boundary_depletion_and_onsager_dissipation.md`: Non-Linear Continuum Mechanics of Concentrated Liquidity, Tick-Edge Manifold Collapse ($`\nu_c`$, $`\alpha`$), and Onsager Anomalous Dissipation Regularization ($`\beta_c`$).
  - `research/paper3_formal_hook_security_and_invariants.md`: Formal Security Invariants, Spectral Security Gap ($`\delta > 0`$), Bounded Dynamic Fee Envelopes, and Non-Custodial Liveness Guarantees for Institutional Uniswap v4 Hooks.
- **Synchronized Dual-Regime Benchmark Summaries & Verifier (`benchmarks/`)**:
  - Added `benchmarks/l1_long_horizon_summary.json` (`6,495,498` verified `WETH/USDC/USDT/WBTC` Ethereum Mainnet L1 swaps from `27,111,105` raw across `PAR1`-verified partitions `2026_01`, `2026_02`, `2026_04`, `2026_05`; blocks `24,136,053–25,218,797`).
  - Added `benchmarks/l2_185_96h_stress_summary.json` (`549,155` total / `237,327` strict institutional Arbitrum One L2 swaps across exact block-derived `185.96 hours`, blocks `526,265,264–528,594,154`; `348 / 348` verification suites, `32,768` stateful invariant calls).
  - Added zero-dependency `benchmarks/verify/verify_enclosures.py` and wired it into `.github/workflows/ci.yml` alongside updated `benchmarks/integrity_hashes.sha256`.

### Removed
- Removed legacy placeholder research stubs and the approximate legacy stress-summary JSON artifact, replacing them with exact block-derived L1/L2 summaries and full manuscripts.

## [1.0.0] - 2026-11-30 (Audit ID: `LS-MAINNET-V4-2026`)

### Added
- **Ethereum Mainnet Deployment (Chain ID `1`, Block `26,523,286`)**:
  - `LiquidityShieldV4Hook` (`0x00C4` permission mask) deployed and Etherscan/Sourcify exact-match verified at `0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4`.
  - `AdaptiveFeeHookVerifier` (EIP-712 / EIP-2 secp256k1 verifier) deployed and Etherscan/Sourcify exact-match verified at `0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e`.
- **Audit & Telemetry Package**:
  - Added `benchmarks/integrity_hashes.sha256`, `benchmarks/gas_profile.md`, and `benchmarks/README.md` covering the Arbitrum One high-frequency stress audit (`185.96 hrs` block-derived window, `549,155` total / `237,327` strict institutional swaps, `16.51 µs` P50 / `39.02 µs` P99 signing latency) and SHA-256 audit digests.
- **Verification & Documentation Suite**:
  - Added Foundry stateful invariant suite (`contracts/test/Invariants.t.sol`), property-based fuzz suite (`contracts/test/Fuzzing.t.sol`), and deterministic Mainnet verification script (`contracts/script/VerifyDeployment.s.sol`).
  - Added `docs/ARCHITECTURE.md`, `docs/SECURITY_MODEL.md`, `docs/INTEGRATION_GUIDE.md`, `SECURITY.md`, and the `research/` Quantitative Research Hub.
  - Added GitHub Actions CI workflow (`.github/workflows/ci.yml`) enforcing formatting, contract sizes, tests, and gas snapshots.
