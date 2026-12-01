# Changelog

All notable releases and verified deployment milestones for `LiquidityShield-Labs/liquidityshield-v4-hook` are documented in this file.

## [1.0.0] - 2026-11-30 (Audit ID: `LS-MAINNET-V4-2026`)

### Added
- **Ethereum Mainnet Deployment (Chain ID `1`, Block `26,523,286`)**:
  - `LiquidityShieldV4Hook` (`0x00C4` permission mask) deployed and Etherscan/Sourcify exact-match verified at `0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4`.
  - `AdaptiveFeeHookVerifier` (EIP-712 / EIP-2 secp256k1 verifier) deployed and Etherscan/Sourcify exact-match verified at `0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e`.
- **Audit & Telemetry Package**:
  - Added `benchmarks/200h_execution_summary.json`, `benchmarks/integrity_hashes.sha256`, `benchmarks/gas_profile.md`, and `benchmarks/README.md` covering the 7-day Arbitrum One high-frequency stress test (`192.95 hrs` window, `237,287` swaps, `$193.18M` notional volume, `16.51 µs` P50 / `39.02 µs` P99 latency) and SHA-256 audit digests.
- **Verification & Documentation Suite**:
  - Added Foundry stateful invariant suite (`contracts/test/Invariants.t.sol`), property-based fuzz suite (`contracts/test/Fuzzing.t.sol`), and deterministic Mainnet verification script (`contracts/script/VerifyDeployment.s.sol`).
  - Added `docs/ARCHITECTURE.md`, `docs/SECURITY_MODEL.md`, `docs/INTEGRATION_GUIDE.md`, `SECURITY.md`, and the `research/` Quantitative Research Hub.
  - Added GitHub Actions CI workflow (`.github/workflows/ci.yml`) enforcing formatting, contract sizes, tests, and gas snapshots.
