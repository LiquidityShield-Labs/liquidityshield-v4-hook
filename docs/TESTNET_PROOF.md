# LiquidityShield v4 — Public Testnet Cryptographic Proof

> **LIVE PUBLIC TESTNET VERIFIED** — All contracts and 5 on-chain scenarios were broadcast, mined, and verified on **Base Sepolia (Chain ID `84532`)**.

---

## 1. Execution & Network Metadata

| Property | Value |
| :--- | :--- |
| **Execution Mode** | `live` |
| **Target Network** | **Base Sepolia** (Chain ID `84532`) |
| **Block Range** | `66929245` → `66929247` |
| **UTC Timestamp Window** | `2026-12-03T14:21:57.000Z` → `2026-12-03T14:22:52.000Z` |
| **Total Pipeline Gas** | `6,596,346` gas (0.00003298 ETH) |
| **Hook Address Mask (`0x3FFF`)** | `0x00C4` (expected `0x00C4`) |

---

## 2. Deployed Contract Registry

| Component | Address / Identifier | Role |
| :--- | :--- | :--- |
| **Uniswap v4 `PoolManager`** | [`0x05e73354cfdd6745c338b50bcfdfa3aa6fa03408`](https://sepolia.basescan.org/address/0x05e73354cfdd6745c338b50bcfdfa3aa6fa03408) | Canonical v4 singleton holding 100% of LP liquidity |
| **`LiquidityShieldV4Hook` (`0x00C4`)** | [`0x27f93629bd7fad807c99d37578912dbf51d300c4`](https://sepolia.basescan.org/address/0x27f93629bd7fad807c99d37578912dbf51d300c4) | Deterministic `CREATE2` non-custodial dynamic-fee hook |
| **`AdaptiveFeeHookVerifier`** | [`0xcd205873dc8806a459aaa718ffea4a8cf0995cf7`](https://sepolia.basescan.org/address/0xcd205873dc8806a459aaa718ffea4a8cf0995cf7) | EIP-712 / EIP-2 secp256k1 verifier & nonce registry |
| **`TestnetScenarioExecutor`** | [`0x85670df98db029041478e876ff35536d73a0b9f6`](https://sepolia.basescan.org/address/0x85670df98db029041478e876ff35536d73a0b9f6) | `IUnlockCallback` pool initializer, LP seeder & swap driver |
| **Test Token 0 (`currency0`)** | [`0x0e6ef991bbd5c96d096e4a1110cf0dc690405b02`](https://sepolia.basescan.org/address/0x0e6ef991bbd5c96d096e4a1110cf0dc690405b02) | Sorted lower ERC-20 pool currency |
| **Test Token 1 (`currency1`)** | [`0xdb7a9884f4c5f3242a1134ec447fd593562eef82`](https://sepolia.basescan.org/address/0xdb7a9884f4c5f3242a1134ec447fd593562eef82) | Sorted higher ERC-20 pool currency |
| **Initialized `PoolId`** | `0x6e4366de5b9f4fd5577778abc35b5d1b1b9718ad65e5f77e4a518615e4bb65b7` | Tick `0`, Liquidity `10000000.00` |

---

## 3. 5-Scenario On-Chain Verification Matrix

| # | Scenario | Tx Receipt | Block | Gas Used | Applied Fee (Total / LP / Protocol) | Output Received | Protocol Fee (ERC-6909) | Hook Event Proof |
| :---: | :--- | :--- | :---: | :---: | :--- | :---: | :---: | :--- |
| 1 | Benign Flow (Baseline 5 bps) | [0xd489b615...9511de](https://sepolia.basescan.org/tx/0xd489b6155931016d9ac32aaf7ec62ca6c271a0e012687258ba34060faf9511de) | `66929247` | `324,645` | `500 / 425 / 75 pips` | `999.4001` | `0.074960` | `DynamicFeeApplied` (nonce `1`) |
| 2 | Toxic Flow Shield (100 bps Override) | [0x52d4b9ba...50dcb7](https://sepolia.basescan.org/tx/0x52d4b9bae80530097403a8ce8b551dce6ef8f35706866d3f48cb4153c850dcb7) | `66929247` | `217,329` | `10000 / 8500 / 1500 pips` | `989.7167` | `1.486805` | `DynamicFeeApplied` (nonce `2`) |
| 3 | Expired Signature Fallback (5 bps) | [0x30e14bf2...fb9dc1](https://sepolia.basescan.org/tx/0x30e14bf206c18d030b2d1b00e4e0c3b0a67e80e74e954b82c9153800d2fb9dc1) | `66929247` | `144,123` | `500 / 500 / 0 pips` | `999.0022` | `0.000000` | `DefensiveFeeFallbackTriggered` (`500` pips) |
| 4 | Replay Defense (Reused Nonce Fallback) | [0xa1ee7987...0d492e](https://sepolia.basescan.org/tx/0xa1ee7987d8b47b9732e2c1f0b9564841768b6fcb879f3d9f39004c15df0d492e) | `66929247` | `149,048` | `500 / 500 / 0 pips` | `998.8026` | `0.000000` | `DefensiveFeeFallbackTriggered` (`500` pips) |
| 5 | Invalid Signer Defense (Fallback) | [0xe50c2b12...e46f5e](https://sepolia.basescan.org/tx/0xe50c2b1218b368bb511e3264221e9229842b7984bec55210e8847e8b60e46f5e) | `66929247` | `155,762` | `500 / 500 / 0 pips` | `998.6030` | `0.000000` | `DefensiveFeeFallbackTriggered` (`500` pips) |
| 6 | Empty hookData Permissionless Swap | [0x9138a9ee...24df04](https://sepolia.basescan.org/tx/0x9138a9ee31913648266e7d264c4a3287786b5ed98b77c270db878ba58a24df04) | `66929247` | `131,254` | `500 / 500 / 0 pips` | `998.4035` | `0.000000` | `DefensiveFeeFallbackTriggered` (`500` pips) |

**Verified Toxic Flow Protection Delta (Scenario 1 vs Scenario 2):** `9.683393` tokens retained by the pool (`10000 pips (100.00 bps)` vs `500 pips (5.00 bps)`), with `1.486805` accrued as ERC-6909 protocol fees and `0` tokens custodied by the hook.

---

## 4. Complete Transaction & Gas Ledger

| Step | Operation | Transaction | Block | Gas Used | Status |
| :---: | :--- | :--- | :---: | :---: | :---: |
| 1 | Deploy AdaptiveFeeHookVerifier (CREATE) | [0x7448ba3b...fd476d](https://sepolia.basescan.org/tx/0x7448ba3b49f581b46d7b718e0ea34e46cb4d2f677810ce96ff5e8d721cfd476d) | `66929245` | `1,028,720` | PASS (0x1) |
| 2 | Deploy LiquidityShieldV4Hook (CREATE2) | [0xc0347771...edaef8](https://sepolia.basescan.org/tx/0xc0347771c22a70f9b60906c1472ba098f3604753084692527e6a9ea600edaef8) | `66929245` | `1,797,872` | PASS (0x1) |
| 3 | setAuthorizedCaller(address,bool) | [0x8fca48e1...39fe15](https://sepolia.basescan.org/tx/0x8fca48e1f1ad2614a71a8aa3e3740fcc1810756b1554cced9b1288a1ea39fe15) | `66929245` | `47,702` | PASS (0x1) |
| 4 | Deploy TestnetMockERC20 (CREATE) | [0x8dfa1413...c60afb](https://sepolia.basescan.org/tx/0x8dfa14133df51d8438e9cc1065fa7bdcd706d4b7db0e71efdbe09d22a7c60afb) | `66929245` | `503,705` | PASS (0x1) |
| 5 | Deploy TestnetMockERC20 (CREATE) | [0x52aa7d30...9461a9](https://sepolia.basescan.org/tx/0x52aa7d3080ad77018125cf5da74a73f9df1fa9db77cc4551df9c48c82e9461a9) | `66929245` | `503,717` | PASS (0x1) |
| 6 | Deploy TestnetScenarioExecutor (CREATE) | [0xaf2621f3...1ed66d](https://sepolia.basescan.org/tx/0xaf2621f38b13afd516c5a640b5bb3d319cbfa758c00b21fc98b7ac572f1ed66d) | `66929247` | `1,145,960` | PASS (0x1) |
| 7 | mint(address,uint256) | [0xff501d97...797475](https://sepolia.basescan.org/tx/0xff501d97003d9b90ffaccac2d184f3bcb9ad8aa5cba2f77880824e2026797475) | `66929247` | `68,219` | PASS (0x1) |
| 8 | mint(address,uint256) | [0x9045d5d0...18b1b8](https://sepolia.basescan.org/tx/0x9045d5d0c73fb7b1c2a6a686a4de76099bdb1d26d9f6602cc7c69b955f18b1b8) | `66929247` | `68,219` | PASS (0x1) |
| 9 | initializeAndSeedLiquidity(uint128) | [0x9d6cd201...4e5308](https://sepolia.basescan.org/tx/0x9d6cd2015f160a502b37d5d258148d8c1b37efcc4e07f7bcdad2ce75124e5308) | `66929247` | `310,071` | PASS (0x1) |
| 10 | Benign Flow (Baseline 5 bps) | [0xd489b615...9511de](https://sepolia.basescan.org/tx/0xd489b6155931016d9ac32aaf7ec62ca6c271a0e012687258ba34060faf9511de) | `66929247` | `324,645` | PASS (0x1) |
| 11 | Toxic Flow Shield (100 bps Override) | [0x52d4b9ba...50dcb7](https://sepolia.basescan.org/tx/0x52d4b9bae80530097403a8ce8b551dce6ef8f35706866d3f48cb4153c850dcb7) | `66929247` | `217,329` | PASS (0x1) |
| 12 | Expired Signature Fallback (5 bps) | [0x30e14bf2...fb9dc1](https://sepolia.basescan.org/tx/0x30e14bf206c18d030b2d1b00e4e0c3b0a67e80e74e954b82c9153800d2fb9dc1) | `66929247` | `144,123` | PASS (0x1) |
| 13 | Replay Defense (Reused Nonce Fallback) | [0xa1ee7987...0d492e](https://sepolia.basescan.org/tx/0xa1ee7987d8b47b9732e2c1f0b9564841768b6fcb879f3d9f39004c15df0d492e) | `66929247` | `149,048` | PASS (0x1) |
| 14 | Invalid Signer Defense (Fallback) | [0xe50c2b12...e46f5e](https://sepolia.basescan.org/tx/0xe50c2b1218b368bb511e3264221e9229842b7984bec55210e8847e8b60e46f5e) | `66929247` | `155,762` | PASS (0x1) |
| 15 | Empty hookData Permissionless Swap | [0x9138a9ee...24df04](https://sepolia.basescan.org/tx/0x9138a9ee31913648266e7d264c4a3287786b5ed98b77c270db878ba58a24df04) | `66929247` | `131,254` | PASS (0x1) |
