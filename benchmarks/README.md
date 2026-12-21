# Empirical Benchmarks & Cryptographic Integrity

This directory contains the dual-regime IEEE 754 interval-arithmetic empirical summaries, programmatic enclosure verifier, SHA-256 integrity manifest, and on-chain gas profile for **LiquidityShield v4** (`Audit ID: LS-MAINNET-V4-2026`).

---

## 1. Dual-Regime Computer-Assisted Empirical Validation (`7,044,653` Transitions)

All empirical parameters are certified via IEEE 754 binary64 directed outward-rounding interval arithmetic (`[lo, hi]` enclosures at $`2^{-53}`$ machine precision) with **`0` `ZeroAllocGuard` heap-allocation violations** across two complementary regimes:

### 1A. Ethereum Mainnet (L1) Multi-Month Horizon (`benchmarks/l1_long_horizon_summary.json`)
- **Network & Block Range**: Ethereum Mainnet (`Chain ID: 1`), blocks `24,136,053`–`25,218,797` (`2026-01-01T00:00:11Z` to `2026-05-31T23:59:59Z`)
- **Dataset Hygiene (`PAR1` EOF Gate)**: `6,495,498` verified `WETH/USDC/USDT/WBTC` swaps extracted from `27,111,105` raw swaps across four `PAR1` footer-verified partitions (`2026_01`: `7,058,319`; `2026_02`: `6,566,021`; `2026_04`: `7,156,472`; `2026_05`: `6,330,293`) after rejecting truncated upstream partitions `2026_03` and `2026_06`.
- **Key Verified L1 Enclosures (`[lo, hi]`)**:
  - **Contraction Factor ($k < 1$)**: `[0.9998889955569699, 0.999888996761089]` (`3,569,413` toxic-regime swaps)
  - **Critical Boundary Depletion ($`\nu_c`$)**: `[673.7199226581185, 673.7199229481622]` (`2,758,541` collapse events)
  - **Power-Law Collapse Exponent ($`\alpha`$)**: `[0.9927445049613922, 0.9927445091577914]`
  - **Regularization Threshold ($`\beta_c`$)**: `[2.9934125479239455e-6, 2.993412547923949e-6]`
  - **Post-Impact Fee Capture (USD)**: `[24372371.486769807, 24372371.5164266]` (`$24,372,371.50`)
  - **Spectral Security Gap ($`\delta > 0`$, bps)**: `[8.881784197001251e-16, 8.881784197001252e-16]` (`6,495,498` signed traces, ceiling `[99.99999999999999, 100.00000000000001]` bps)

### 1B. Arbitrum One (L2) High-Frequency Out-of-Sample Stress Audit (`benchmarks/l2_185_96h_stress_summary.json`)
- **Network & Block Range**: Arbitrum One (`Chain ID: 42161`), blocks `526,265,264`–`528,594,154` (exact block-derived duration **`185.96 hours`**)
- **Sample Volume**: **`549,155`** total swaps (`237,327` strict institutional swaps; `0` engine crashes)
- **Attestor Signing Latency**: `16.51 µs` P50 / `39.02 µs` P99 (`150 ms` synthetic worst-case stress penalty survived; `0 ms` production artificial lag)
- **Key Verified L2 Enclosures (`[lo, hi]`)**:
  - **Contraction Factor ($k < 1$)**: `[0.003616337056431174, 0.003616337056813516]` (`308,501` toxic swaps, `69,675` pre-impact leads)
  - **Critical Boundary Depletion ($`\nu_c`$)**: `[1.8907114757286962, 1.8907114757306343]` (`6,407` collapse events)
  - **Power-Law Collapse Exponent ($`\alpha`$)**: `[0.17912553320032645, 0.17912553320169838]`
  - **Regularization Threshold ($`\beta_c`$)**: `[0.05999999999999996, 0.060000000000000026]`
  - **Pre-Impact LVR Prevented (USD)**: `[39110.51929733738, 39110.51930266126]` (`$39,110.52`)
  - **Post-Impact Fee Capture (USD)**: `[186190.88178909474, 186190.88181092017]` (`$186,190.88`)
  - **Spectral Security Gap ($`\delta > 0`$, bps)**: `[24.999999999999996, 25.000000000000004]` (`308,501` signed overrides + `240,654` calm fallbacks, ceiling `[29.999999999999996, 30.000000000000004]` bps)

---

## 2. Verification & Static Analysis Suite Breakdown

- **Total Cross-Stack Verification Suites**: **`348 / 348`** passing (`123` Solidity/Foundry/FFI + `225` off-chain Rust engine suites; `100.0%` pass rate)
- **Public Standalone Foundry Suite (`contracts/test/`)**: `13 / 13` suites:
  - **Stateful Foundry Invariants (`InvariantsTest`)**: `5` invariants × `256` runs × `128` call depth = **`32,768` stateful property-based calls** (`0` reverts) across `INV-01`..`INV-05`
  - **Stateless Foundry Fuzzing (`FuzzingTest`)**: `5` fuzz harnesses × `1,000` runs (`5,000` runs) + `3` deterministic unit checks
- **Static Security Analysis**: Slither `v0.11.6` (`0 High / 0 Medium` findings in `LiquidityShieldV4Hook.sol` and `AdaptiveFeeHookVerifier.sol`; see [`docs/SECURITY_MODEL.md`](../docs/SECURITY_MODEL.md))
- **Repository Foundry Suite**: Run `cd contracts && forge fmt --check && forge build --sizes && forge test -vvv && forge snapshot --check`

---

## 3. Programmatic Enclosure & SHA-256 Integrity Verification

Run the zero-dependency Python verifier to validate all SHA-256 digests in [`integrity_hashes.sha256`](integrity_hashes.sha256), confirm IEEE 754 interval ordering (`lo <= hi`), and assert $k < 1$, $`\delta > 0`$, fee lattice bounds, and `zero_alloc_violations == 0`:

```bash
python benchmarks/verify/verify_enclosures.py
```

### Standard CLI Digest Check

```bash
sha256sum -c benchmarks/integrity_hashes.sha256
```

```powershell
Get-Content benchmarks\integrity_hashes.sha256 | ForEach-Object {
    $expected, $file = $_ -split '\s+', 2
    $actual = (Get-FileHash $file -Algorithm SHA256).Hash.ToLower()
    "{0} : {1}" -f $file, ($(if ($actual -eq $expected) { "OK" } else { "MISMATCH ($actual)" }))
}
```
