# LiquidityShield v4 — Public Testnet Cryptographic Proof

> **LOCAL ANVIL FORK DRY-RUN PRE-FLIGHT VERIFIED (`$0` Cost)** — Executed against a live fork of **Base Sepolia (Chain ID `84532`)** canonical Uniswap v4 `PoolManager`. Transaction hashes below are local simulation receipts; run `bash scripts/run-testnet-live.sh --live` after funding a testnet wallet to populate live Base Sepolia explorer proofs.

---

## 1. Execution & Network Metadata

| Property | Value |
| :--- | :--- |
| **Execution Mode** | `dry-run (Anvil fork)` |
| **Target Network** | **Base Sepolia** (Chain ID `84532`) |
| **Block Range** | `66920325` → `66920327` |
| **UTC Timestamp Window** | `2026-12-03T13:53:30.000Z` → `2026-12-03T13:53:30.000Z` |
| **Total Pipeline Gas** | `6,596,332` gas (0.00003927 ETH) |
| **Hook Address Mask (`0x3FFF`)** | `0x00C4` (expected `0x00C4`) |

---

## 2. Deployed Contract Registry

| Component | Address / Identifier | Role |
| :--- | :--- | :--- |
| **Uniswap v4 `PoolManager`** | `0x05e73354cfdd6745c338b50bcfdfa3aa6fa03408` | Canonical v4 singleton holding 100% of LP liquidity |
| **`LiquidityShieldV4Hook` (`0x00C4`)** | `0xf7bac4f05f7b6da7ce6a41f787852fb8c62f00c4` | Deterministic `CREATE2` non-custodial dynamic-fee hook |
| **`AdaptiveFeeHookVerifier`** | `0xd88d1a1e4e79ecb78d64d910924276a378930f63` | EIP-712 / EIP-2 secp256k1 verifier & nonce registry |
| **`TestnetScenarioExecutor`** | `0x94e2ed3e622f8c47e00ea00dbb1652480ee56b12` | `IUnlockCallback` pool initializer, LP seeder & swap driver |
| **Test Token 0 (`currency0`)** | `0x63a4dc7198e5506ae618cf03ab3e811598e205c9` | Sorted lower ERC-20 pool currency |
| **Test Token 1 (`currency1`)** | `0xa2eb5a90bf56fe2956cdc044c187519cc97877f2` | Sorted higher ERC-20 pool currency |
| **Initialized `PoolId`** | `0x80a38999cf2c36daff86f00af57bd4ac4bc73a2811340104ee1fb32578ecde4b` | Tick `0`, Liquidity `10000000.00` |

---

## 3. 5-Scenario On-Chain Verification Matrix

| # | Scenario | Tx Receipt | Block | Gas Used | Applied Fee (Total / LP / Protocol) | Output Received | Protocol Fee (ERC-6909) | Hook Event Proof |
| :---: | :--- | :--- | :---: | :---: | :--- | :---: | :---: | :--- |
| 1 | Benign Flow (Baseline 5 bps) | `0x48b4d232...9269a5` | `66920327` | `324,645` | `500 / 425 / 75 pips` | `999.4001` | `0.074960` | `DynamicFeeApplied` (nonce `1`) |
| 2 | Toxic Flow Shield (100 bps Override) | `0x908a93eb...0219f7` | `66920327` | `217,341` | `10000 / 8500 / 1500 pips` | `989.7167` | `1.486805` | `DynamicFeeApplied` (nonce `2`) |
| 3 | Expired Signature Fallback (5 bps) | `0x2217cca1...d8ed2b` | `66920327` | `144,111` | `500 / 500 / 0 pips` | `999.0022` | `0.000000` | `DefensiveFeeFallbackTriggered` (`500` pips) |
| 4 | Replay Defense (Reused Nonce Fallback) | `0x157bf436...73aa6c` | `66920327` | `149,060` | `500 / 500 / 0 pips` | `998.8026` | `0.000000` | `DefensiveFeeFallbackTriggered` (`500` pips) |
| 5 | Invalid Signer Defense (Fallback) | `0xd51881b3...e65b4a` | `66920327` | `155,736` | `500 / 500 / 0 pips` | `998.6030` | `0.000000` | `DefensiveFeeFallbackTriggered` (`500` pips) |
| 6 | Empty hookData Permissionless Swap | `0x4345bc22...02c384` | `66920327` | `131,254` | `500 / 500 / 0 pips` | `998.4035` | `0.000000` | `DefensiveFeeFallbackTriggered` (`500` pips) |

**Verified Toxic Flow Protection Delta (Scenario 1 vs Scenario 2):** `9.683393` tokens retained by the pool (`10000 pips (100.00 bps)` vs `500 pips (5.00 bps)`), with `1.486805` accrued as ERC-6909 protocol fees and `0` tokens custodied by the hook.

---

## 4. Complete Transaction & Gas Ledger

| Step | Operation | Transaction | Block | Gas Used | Status |
| :---: | :--- | :--- | :---: | :---: | :---: |
| 1 | Deploy AdaptiveFeeHookVerifier (CREATE) | `0xf6b2a84d...6e2f77` | `66920325` | `1,028,720` | PASS (0x1) |
| 2 | Deploy LiquidityShieldV4Hook (CREATE2) | `0x812ed06b...859160` | `66920326` | `1,797,872` | PASS (0x1) |
| 3 | setAuthorizedCaller(address,bool) | `0x7f704eda...d013ab` | `66920327` | `47,702` | PASS (0x1) |
| 4 | Deploy TestnetMockERC20 (CREATE) | `0xc925525a...e9b65a` | `66920327` | `503,705` | PASS (0x1) |
| 5 | Deploy TestnetMockERC20 (CREATE) | `0x608a8c79...66ffb7` | `66920327` | `503,717` | PASS (0x1) |
| 6 | Deploy TestnetScenarioExecutor (CREATE) | `0xcc382add...4bb1d3` | `66920327` | `1,145,960` | PASS (0x1) |
| 7 | mint(address,uint256) | `0x752d1036...350b94` | `66920327` | `68,219` | PASS (0x1) |
| 8 | mint(address,uint256) | `0x313721d4...a88bb5` | `66920327` | `68,219` | PASS (0x1) |
| 9 | initializeAndSeedLiquidity(uint128) | `0xf778b362...8c8bd2` | `66920327` | `310,071` | PASS (0x1) |
| 10 | Benign Flow (Baseline 5 bps) | `0x48b4d232...9269a5` | `66920327` | `324,645` | PASS (0x1) |
| 11 | Toxic Flow Shield (100 bps Override) | `0x908a93eb...0219f7` | `66920327` | `217,341` | PASS (0x1) |
| 12 | Expired Signature Fallback (5 bps) | `0x2217cca1...d8ed2b` | `66920327` | `144,111` | PASS (0x1) |
| 13 | Replay Defense (Reused Nonce Fallback) | `0x157bf436...73aa6c` | `66920327` | `149,060` | PASS (0x1) |
| 14 | Invalid Signer Defense (Fallback) | `0xd51881b3...e65b4a` | `66920327` | `155,736` | PASS (0x1) |
| 15 | Empty hookData Permissionless Swap | `0x4345bc22...02c384` | `66920327` | `131,254` | PASS (0x1) |
