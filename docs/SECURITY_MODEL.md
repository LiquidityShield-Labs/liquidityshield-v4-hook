# Security Model & Adversarial Threat Analysis

**Audit ID:** `LS-MAINNET-V4-2026`  
**Static Analyzer:** Slither `v0.11.6` (`0 High / 0 Medium` findings in `LiquidityShieldV4Hook.sol` & `AdaptiveFeeHookVerifier.sol`)

---

## 1. Live Mainnet Trust & Parameter Baseline (Chain ID `1`)

| Entity / Parameter | Live Value | Security Role |
| :--- | :--- | :--- |
| **`LiquidityShieldV4Hook` (`0x00C4`)** | `0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4` | Non-custodial hook enforcing bounds, clamping, and ERC-6909 split |
| **`AdaptiveFeeHookVerifier`** | `0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e` | EIP-712 / EIP-2 signature and unordered nonce verifier |
| **`Uniswap v4 PoolManager`** | `0x000000000004444c5dc75cB358380D2e3dE08A90` | Sole custodian of LP liquidity and ERC-6909 reserves |
| **`Cold Owner & Fee Recipient`** | `0x70e0939CF2bCDF5229aAe5fa882b0789BA550122` | Hardware Ledger governing bounds, signers, and fee sweeps |
| **`Isolated EIP-712 Signer`** | `0x09afeE0560a6E0A60EA1f19AD3FbCFE470602336` | Zero-privilege operational fee attestor |
| **Live Mainnet Fee Bounds** | `minFeePips = 100` (`1 bps`), `defaultPoolFeeBps = 500` (`5 bps`), `maxFeePips = 10_000` (`100 bps`) | Bounded globally by `MAX_FEE_PIPS = 1_000_000` (`100%`) |
| **Live Mainnet Protocol Share** | `protocolFeeShareBps = 1_500` (`15.00%`) | Bounded globally by `MAX_PROTOCOL_SHARE_BPS = 5_000` (`50.00%`) |

---

## 2. Formal Security Invariants

| ID | Invariant Statement | On-Chain Enforcement | Foundry Verification |
| :--- | :--- | :--- | :--- |
| **INV-01** | **Zero LP Principal & Native Custody** | No `receive()`, `fallback()`, or ERC-20 `transfer`/`transferFrom`/`approve` calls; all liquidity/donation hooks revert with `HookNotImplemented()`. | `InvariantsTest.invariant_zeroNativeEthCustody`, `invariant_erc6909AccountingParity` |
| **INV-02** | **Hard Fee Ceiling & Ordering** | `minFeePips <= defaultPoolFeeBps <= maxFeePips <= MAX_FEE_PIPS`; all signed `feePips` clamped to `[minFeePips, maxFeePips]`. | `InvariantsTest.invariant_feeOrderingAndHardCeilings`, `FuzzingTest.testFuzz_validHookDataClampsSplitsAndAccruesERC6909` |
| **INV-03** | **Protocol Share Ceiling & Zero Double-Charge** | `protocolFeeShareBps <= MAX_PROTOCOL_SHARE_BPS` (`5_000` = `50%`); `lpFeePips = clampedFeePips - protocolFeePips`. | `FuzzingTest.test_accessControlAndGovernanceCeilings`, `InvariantsTest.invariant_feeOrderingAndHardCeilings` |
| **INV-04** | **Single-Block, Timestamp & Nonce Replay Protection** | `block.number <= validUntilBlock`, `block.timestamp * 1000 <= validUntilTimestampMs`, `nonce != 0`, `nonce >= minValidNonce[poolId]`, `!usedNonces[poolId][nonce]`, EIP-2 low-`s`. | `InvariantsTest.invariant_noNonceReplay`, `FuzzingTest.testFuzz_verifierRejectsExpiredBlockAndTimestamp`, `testFuzz_verifierRejectsReplayAndMinNonce`, `testFuzz_verifierRejectsFeeAboveMaxAndHighS` |
| **INV-05** | **Non-Reverting Defensive Liveness** | `beforeSwap` isolates `this.verifyFeeOverrideAndSplit` inside `try / catch`, emits `DefensiveFeeFallbackTriggered`, and returns `defaultPoolFeeBps | OVERRIDE_FEE_FLAG`. | `InvariantsTest.invariant_failSafeLiveness`, `FuzzingTest.testFuzz_emptyOrMalformedHookDataTriggersCalmFallback` |

---

## 3. Adversarial Threat Model Matrix

| Threat Vector | Potential Impact | On-Chain Enforcement & Mitigation | Revert / Fallback Outcome | Verification Coverage |
| :--- | :--- | :--- | :--- | :--- |
| **1. Compromised Operational Signer Key** (`0x09af...2336`) | Maliciously elevated or suppressed fee quotes | Signer has zero admin or withdrawal privileges (`onlyOwner` is Cold Ledger `0x70e0...0122`). Any quote is clamped on-chain to `[minFeePips, maxFeePips]`, and Cold Ledger can immediately revoke via `setAuthorizedSigner(signer, false)`. | Clamped to `[minFeePips, maxFeePips]`; revoked signer triggers `SignerNotAuthorized(recovered)` -> `DefensiveFeeFallbackTriggered` | `FuzzingTest.testFuzz_validHookDataClampsSplitsAndAccruesERC6909` |
| **2. Off-Chain Attestor Downtime** | Missing `hookData` on incoming swaps | `beforeSwap` checks `hookData.length == 0`, clears transient state, and applies calm baseline `defaultPoolFeeBps` (`500` pips = `5 bps`). Swaps never halt. | Emits `DefensiveFeeFallbackTriggered(poolId, defaultPoolFeeBps)` | `FuzzingTest.testFuzz_emptyOrMalformedHookDataTriggersCalmFallback` |
| **3. Public RPC Outage / Stale Quotes** | Expired `validUntilBlock` or `validUntilTimestampMs` in mempool | `AdaptiveFeeHookVerifier._validateOverrideEnvelope` rejects expired attestations; `beforeSwap` catches the revert cleanly and falls back to `defaultPoolFeeBps`. | Verifier reverts `SignatureExpiredBlock` / `SignatureExpiredTimestamp`; Hook emits `DefensiveFeeFallbackTriggered` | `FuzzingTest.testFuzz_verifierRejectsExpiredBlockAndTimestamp` |
| **4. Cross-Block, Cross-Pool, or Signature-Malleability Replay** | Reuse of a high-fee attestation across blocks, chains, pools, or flipped `s` values | Bound to `block.chainid`, `address(poolManager)`, `expectedPoolId`, `usedNonces[poolId][nonce]`, `minValidNonce[poolId]`, and `uint256(s) <= SECP256K1N_HALF`. | Verifier reverts `InvalidChainId`, `InvalidPoolAddress`, `InvalidPoolId`, `NonceAlreadyUsed`, `NonceBelowMinimum`, or `SignatureSNotLow`; Hook falls back safely | `FuzzingTest.testFuzz_verifierRejectsReplayAndMinNonce`, `testFuzz_verifierRejectsFeeAboveMaxAndHighS` |
| **5. Malicious Pool Initialization / Unauthorized Caller** | Spoofed `beforeSwap` / `afterSwap` / `unlockCallback` or fake `PoolManager` | `onlyPoolManager` gates `beforeSwap`, `afterSwap`, and `unlockCallback`; `onlyAuthorizedCaller` gates `verifyAndApplyFeeOverride` and `consumeFeeOverride`; `_UNLOCK_AUTHORIZED_SLOT` transient flag gates `unlockCallback`; static-fee pools bypass override. | Reverts `UnauthorizedPoolManager(msg.sender)`, `UnauthorizedCaller(msg.sender)`, `Unauthorized()`, or `HookNotImplemented()` | `FuzzingTest.test_staticFeePoolBypassesHookOverride`, `test_accessControlAndGovernanceCeilings` |
| **6. Malformed `hookData` / Gas Griefing** | ABI decoding panic or oversized calldata DOS | `verifyFeeOverrideAndSplit` enforces `hookData.length == CANONICAL_HOOK_DATA_LENGTH` (`384` bytes) before `abi.decode`, wrapped in `try/catch` inside `beforeSwap`. | Reverts `InvalidHookDataLength(length)` inside `try/catch` -> Hook emits `DefensiveFeeFallbackTriggered` | `FuzzingTest.testFuzz_emptyOrMalformedHookDataTriggersCalmFallback`, `InvariantsTest.invariant_failSafeLiveness` |

---

## 4. Slither `v0.11.6` Static Analysis Disposition

- **High Severity (`LiquidityShieldV4Hook.sol` & `AdaptiveFeeHookVerifier.sol`)**: **0**
- **Medium Severity (`LiquidityShieldV4Hook.sol` & `AdaptiveFeeHookVerifier.sol`)**: **0**
- **Low Severity (4 total, all reviewed and intentional)**:
  1. `calls-loop` (`LiquidityShieldV4Hook.unlockCallback` `#253–#280`): Chunks claims exceeding `MAX_INT128_PROTOCOL_FEE` (`2^127 - 1`); executes at most 1 iteration for normal claims and is protected by `nonReentrant`, `onlyPoolManager`, and `_UNLOCK_AUTHORIZED_SLOT`.
  2. `reentrancy-events` (`LiquidityShieldV4Hook.beforeSwap` `#337`): `DefensiveFeeFallbackTriggered` is emitted after `this.verifyFeeOverrideAndSplit(...)` (self-call gated by `msg.sender == address(this)` calling only the immutable `verifier`).
  3. `timestamp` (`AdaptiveFeeHookVerifier._validateOverrideEnvelope` `#291`): Intentional `block.timestamp * 1000 > validUntilTimestampMs` millisecond expiry bound alongside `validUntilBlock`.
  4. Upstream `lib/v4-core/src/libraries/FullMath.sol#81` (`incorrect-exp` in Newton-Raphson modular inverse) is canonical Uniswap v4 Core library code outside `contracts/src/`.
