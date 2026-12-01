# Mainnet Contract Sizes, Gas Snapshot & Latency Profile

> **Hook (`0x00C4`)**: `0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4` (Ethereum Mainnet, Chain ID `1`)  
> **Verifier**: `0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e`  
> **Toolchain**: `solc 0.8.26`, `optimizer_runs = 200`, `evm_version = "cancun"`

---

## 1. Verified Contract Bytecode Sizes (`forge build --sizes`)

| Contract | Runtime Size (B) | Initcode Size (B) | Runtime Margin (B) | Initcode Margin (B) |
| :--- | :---: | :---: | :---: | :---: |
| **`LiquidityShieldV4Hook`** | `7,634` | `8,919` | `16,942` | `40,233` |
| **`AdaptiveFeeHookVerifier`** | `4,124` | `4,846` | `20,452` | `44,306` |

Both production contracts sit well below the EIP-170 `24,576 B` runtime limit and EIP-3860 `49,152 B` initcode limit.

---

## 2. Foundry Gas Snapshot Bounds ([`.gas-snapshot`](../contracts/.gas-snapshot))

| Suite Entry | Configuration | Gas Bound |
| :--- | :--- | :--- |
| `testFuzz_validHookDataClampsSplitsAndAccruesERC6909` | `1,000` runs (full E2E swap + EIP-712 + ERC-6909 claim) | `μ: 368,806` / `~: 366,977` |
| `testFuzz_emptyOrMalformedHookDataTriggersCalmFallback` | `1,000` runs (`beforeSwap` calm fallback) | `μ: 57,233` / `~: 56,991` |
| `testFuzz_verifierRejectsExpiredBlockAndTimestamp` | `1,000` runs (block & timestamp expiry) | `μ: 94,407` / `~: 94,391` |
| `testFuzz_verifierRejectsFeeAboveMaxAndHighS` | `1,000` runs (`MAX_FEE_PIPS` & EIP-2 low-`s`) | `μ: 79,072` / `~: 79,073` |
| `testFuzz_verifierRejectsReplayAndMinNonce` | `1,000` runs (`NonceAlreadyUsed` & `NonceBelowMinimum`) | `μ: 214,715` / `~: 214,677` |
| `test_staticFeePoolBypassesHookOverride` | Static-fee bypass (`!key.fee.isDynamicFee()`) | `44,966` |
| `test_accessControlAndGovernanceCeilings` | Caller gating, share ceiling & `HookNotImplemented` | `77,211` |
| `test_hookPermissionsMaskIs0x00C4` | `0x00C4` mask verification | `9,307` |

*(Note: Fuzz test totals above include test harness setup, EIP-712 signing, `MockPoolManager` dispatch, and assertions. On-chain swap overhead uses immutable `poolManager`/`verifier`, EIP-1153 `tstore`/`tload` transient swap state, and early-return length checks.)*

---

## 3. Off-Chain Attestor Compute Latency (Arbitrum One L2 Stress Test)

- **P50 Signing Latency**: `16.51 µs`
- **P99 Signing Latency**: `39.02 µs`
- **Sample Size**: `549,155` total swaps (`237,327` strict institutional swaps, exact `185.96 hours` across Arbitrum One blocks `526,265,264`–`528,594,154`)
- **Production Artificial Lag**: `0 ms` (`150 ms` synthetic worst-case stress-test penalty survived across the Arbitrum One stress audit)
