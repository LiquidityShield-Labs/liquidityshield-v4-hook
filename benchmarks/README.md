# Empirical Benchmarks & Cryptographic Integrity

This directory contains the empirical stress-test telemetry, static analysis verification digests, and on-chain gas profile for **LiquidityShield v4** (`Audit ID: LS-MAINNET-V4-2026`).

---

## 1. Arbitrum One High-Frequency L2 Stress Test Methodology

Prior to Ethereum Mainnet deployment (`Chain ID: 1`, 12s block cadence), the off-chain zero-allocation Rust attestor and `LiquidityShieldV4Hook` verification boundary were stress-tested across **7 days of live Arbitrum One production liquidity flow**:

| Metric | Observed (`95.68%` Active) | `100%` Continuous-Uptime Adjusted |
| :--- | :---: | :---: |
| **Network & Block Range** | Arbitrum One `#526,265,264`–`#528,594,154` | Dedicated Private RPC / IPC |
| **Observation Window (UTC)** | `2026-11-21 14:43` → `2026-11-29 15:40` (`192.95 hrs`) | `192.95 hrs` (`100.00%` continuous) |
| **Active Capture Duration** | `184.62 hrs` (`0` software crashes) | `192.95 hrs` (`0` software crashes) |
| **Total Swaps & Notional Volume** | `237,287` swaps (`$193,182,300.11`) | Scaled `1.0451x` (`+$6,586.53` uplift) |
| **Extra Dynamic Fees Captured** | `$145,985.84` | `$152,572.37` |
| **Pre-Impact LVR Prevented** | `$5,145.61` | `$5,377.77` |
| **Post-Impact Fee Capture** | `$42,398.97` | `$44,311.91` |
| **Engine Signing Latency** | `16.51 µs` P50 / `39.02 µs` P99 | `0 ms` production artificial lag |

### Public RPC Quota Gap Transparency
- A single **8.33-hour** (`29,986.9s`, `102,353` blocks: `526,673,403`–`526,775,756` on `2026-11-23 01:55–10:15 UTC`) ingestion pause occurred strictly due to public RPC rate-limit quota throttling (`0` engine crashes).
- Even with a deliberate synthetic **`150 ms` worst-case latency penalty** injected during the Arbitrum shadow benchmark, the hook captured `$145,985.84` in extra dynamic fees.
- Connecting against a partner's dedicated private node (`wss://` / `https://` or co-located `Reth`/`Erigon` IPC) eliminates rate-limit gaps entirely for `100%` continuous capture.

---

## 2. Verification & Test Suite Breakdown

- **Total Audit Suite**: `345 / 345` passing (`100.0%` pass rate)
  - **Solidity / Foundry (`120 / 120`)**: `14` Cross-Language FFI Parity + `71` E2E ERC-6909 Settlement + `20` `LiquidityShieldV4Hook` + `15` `AdaptiveFeeHookVerifier`.
  - **Rust Cargo (`225 / 225`)**: `213` Unit & Core + `8` E2E Hook Delivery + `4` Chaos & Fuzz.
- **Static Security Analysis**: Slither `v0.11.6` (`0 High / 0 Medium` findings in `LiquidityShieldV4Hook.sol` and `AdaptiveFeeHookVerifier.sol`).
- **Repository Foundry Suite**: Run `cd contracts && forge test -vvv` to execute all local unit, fuzz, and stateful invariant checks.

---

## 3. Cryptographic Integrity Verification (`integrity_hashes.sha256`)

All 6 institutional audit artifacts published at [`https://liquidityshield.io/reports/latest/SHA256SUMS.txt`](https://liquidityshield.io/reports/latest/SHA256SUMS.txt) are anchored in [`integrity_hashes.sha256`](integrity_hashes.sha256):

### Linux / macOS
```bash
sha256sum -c benchmarks/integrity_hashes.sha256
```

### Windows PowerShell
```powershell
Get-Content benchmarks\integrity_hashes.sha256 | ForEach-Object {
    $expected, $file = $_ -split '\s+', 2
    $actual = (Get-FileHash $file -Algorithm SHA256).Hash.ToLower()
    "{0} : {1}" -f $file, ($(if ($actual -eq $expected) { "OK" } else { "MISMATCH ($actual)" }))
}
```
