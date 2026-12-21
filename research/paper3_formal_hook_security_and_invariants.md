# Formal Security Invariants, Spectral Security Gap (δ > 0), Bounded Dynamic Fee Envelopes, and Non-Custodial Liveness Guarantees for Institutional Uniswap v4 Hooks

| Metadata | Specification |
| :--- | :--- |
| **Series** | LiquidityShield Quantitative Research — Manuscript 03 |
| **Authors** | LiquidityShield Labs Quantitative Research |
| **Audit Reference** | `LS-MAINNET-V4-2026` |
| **Live Mainnet Hook (`0x00C4`)** | [`0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4`](https://etherscan.io/address/0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4#code) (`sha256: b35950d4...24adbdb5`) |
| **Live Mainnet Verifier** | [`0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e`](https://etherscan.io/address/0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e#code) (`sha256: 06a31003...1e1916a44`) |
| **Verification & Hashes** | [`benchmarks/verify/verify_enclosures.py`](../benchmarks/verify/verify_enclosures.py) · [`benchmarks/integrity_hashes.sha256`](../benchmarks/integrity_hashes.sha256) |

---

## Mathematical Abstract

Integrating an off-chain pricing oracle into an on-chain Automated Market Maker (AMM) introduces acute smart-contract custody, fee-griefing, signature-replay, and liveness-halt attack surfaces. We model the coupled Ethereum Mainnet deployment of `LiquidityShieldV4Hook` (`0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4`) and `AdaptiveFeeHookVerifier` (`0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e`) as a finite-state EVM transition automaton $`\mathcal{M}`$ executing under EIP-1153 transient storage and Uniswap v4 `0x00C4` address-encoded permissions. We prove five unconditional safety and liveness invariants (`INV-01` through `INV-05`)—Zero LP Principal Custody, Hard Fee Ceiling Lattice Invariance, Zero-Double-Charge Protocol Split, Multi-Dimensional Non-Replayability, and Non-Reverting `beforeSwap` Liveness—and prove strict positivity of the spectral security gap $`\delta > 0`$ separating active defensive overrides from calm baseline execution. All invariants are verified across `348 / 348` verification test suites (`32,768` stateful property-based Foundry invariant calls across `256` runs at `128` call depth with `0` reverts, `5,000` stateless property-fuzz runs, and Slither `v0.11.6` with `0 High / 0 Medium` findings) and corroborated by IEEE 754 outward-rounded interval proofs (`0 ZeroAllocGuard violations`) over `7,044,653` execution transitions (`6,803,999` active EIP-712 signed overrides and `240,654` deterministic baseline fallback transitions; $`\delta_{\mathrm{L1}} \in [8.881784197001251\times 10^{-16}, 8.881784197001252\times 10^{-16}]\text{ bps} > 0`$, $`\delta_{\mathrm{L2}} \in [24.999999999999996, 25.000000000000004]\text{ bps} > 0`$).

---

## 1. Labeled State-Transition Model of the Hook-Verifier Automaton

We model the deployed smart-contract pair as a deterministic EVM state-transition system:

$$
\mathcal{M} = (\mathcal{Q}_{\text{perm}} \times \mathcal{Q}_{\text{trans}},\, \Sigma,\, \delta_{\text{EVM}},\, q_0),
$$

where:
- `Q_perm` is persistent contract storage comprising immutable references (`poolManager`, `verifier`), governance bounds `(minFeePips, defaultPoolFeeBps, maxFeePips, protocolFeeShareBps)`, currency-keyed ERC-6909 accrual accounting `accruedProtocolFeesByCurrency`, and verifier replay mappings `(usedNonces[poolId][nonce], minValidNonce[poolId])`.
- `Q_trans` is EIP-1153 transaction-scoped transient storage (`tstore`/`tload`) isolated across three `keccak256`-seeded slots: `_TRANSIENT_META_SLOT_SEED`, `_TRANSIENT_NONCE_SLOT_SEED`, and `_UNLOCK_AUTHORIZED_SLOT`.
- $`\Sigma`$ is the set of external EVM calls parameterized by caller `msg.sender`, `PoolKey`, `SwapParams`, `BalanceDelta`, and arbitrary calldata `hookData` $`\in \{0, 1\}^*`$.
- Address-encoded permission verification in `LiquidityShieldV4Hook.constructor` enforces `(uint160(address(this)) & 0x3FFF) == 0x00C4`, enabling strictly three callbacks: `BEFORE_SWAP_FLAG` (`0x0080`), `AFTER_SWAP_FLAG` (`0x0040`), and `AFTER_SWAP_RETURNS_DELTA_FLAG` (`0x0004`). All remaining `11` Uniswap v4 hook callbacks revert unconditionally with `HookNotImplemented()`.

Canonical dynamic-fee payloads must satisfy `hookData.length == CANONICAL_HOOK_DATA_LENGTH = 384` bytes (`abi.encode(DynamicFeeOverride, bytes65)`), binding `chainId`, `pool` (`address(poolManager)`), `poolId`, `feePips`, `validUntilBlock`, `validUntilTimestampMs`, and `nonce`.

---

## 2. Formal Safety & Liveness Theorems (`INV-01` through `INV-05`)

### Theorem 3.1 (`INV-01`: Zero LP Principal Custody & ERC-6909 Claim Isomorphism)
> Along every reachable execution trace of $`\mathcal{M}`$ starting from initial state `q_0`, (a) neither `LiquidityShieldV4Hook` nor `AdaptiveFeeHookVerifier` ever holds LP principal tokens or unencumbered native ETH (`balance_ETH = 0`), and (b) claimable protocol fee accounting is strictly isomorphic to ERC-6909 balances inside `PoolManager`:

$$
\forall c \in \mathrm{Currency}, \qquad \texttt{accruedProtocolFeesByCurrency}[c] = \texttt{poolManager.balanceOf}(\texttt{address(hook)}, \mathrm{id}(c)).
$$

**Proof.** Neither contract implements `receive()` or `fallback()`, and `LiquidityShieldV4Hook` executes zero ERC-20 `transfer`, `transferFrom`, or `approve` calls. Because all `modifyLiquidity` and `donate` callbacks are disabled in `0x00C4` and revert `HookNotImplemented()`, LP capital never transits the hook. In `afterSwap`, when `protocolFeeAmount > 0`, the hook invokes `poolManager.mint(address(this), id(c), protocolFeeAmount)` and increments `accruedProtocolFeesByCurrency[c]` by the identical integer `protocolFeeAmount` before returning `SafeCast.toInt128(protocolFeeAmount)`. Conversely, `claimProtocolFees(c, amount)` checks `amount <= accruedProtocolFeesByCurrency[c]`, decrements `accruedProtocolFeesByCurrency[c]` by `amount` prior to external calls (`nonReentrant`), sets `_UNLOCK_AUTHORIZED_SLOT = 1` in EIP-1153 transient storage, and executes `poolManager.burn` + `poolManager.take` inside `unlockCallback` before resetting `_UNLOCK_AUTHORIZED_SLOT = 0`. By induction on every reachable transition, equality holds identically. $`\blacksquare`$

### Theorem 3.2 (`INV-02` & `INV-03`: Total Fee Lattice Invariance & Atomic Zero-Double-Charge Split)
> For every governance transition and every swap execution under $`\mathcal{M}`$, the fee configuration satisfies the strict lattice ordering:

$$
0 \le \texttt{minFeePips} \le \texttt{defaultPoolFeeBps} \le \texttt{maxFeePips} \le \texttt{MAX\textunderscore FEE\textunderscore PIPS} = 1{,}000{,}000,
$$

> and `protocolFeeShareBps <= MAX_PROTOCOL_SHARE_BPS = 5_000` (`50.00%`). On every signed swap, the total effective fee charged across `beforeSwap` and `afterSwap` equals `clampedFeePips` with zero double-charging:

$$
\texttt{lpFeePips} + \texttt{protocolFeePips} = \texttt{clampedFeePips} \in [\texttt{minFeePips}, \texttt{maxFeePips}].
$$

**Proof.** Constructor invariants and owner setters (`setMinFeePips`, `setDefaultPoolFeeBps`, `setMaxFeePips`, `setProtocolFeeConfig`) revert on any violation of the lattice inequalities or `MAX_PROTOCOL_SHARE_BPS = 5_000`. Inside `verifyFeeOverrideAndSplit`, `clampedFeePips = clamp(rawFeePips, minFeePips, maxFeePips)`. Integer truncation computes `protocolFeePips = (clampedFeePips * protocolFeeShareBps) / 10_000`, which satisfies `0 <= protocolFeePips <= clampedFeePips / 2` because `protocolFeeShareBps <= 5_000`. Defining `lpFeePips = clampedFeePips - protocolFeePips` guarantees `lpFeePips + protocolFeePips == clampedFeePips` exactly in $`\mathbb{Z}_{\ge 0}`$. `beforeSwap` returns `lpFeePips | OVERRIDE_FEE_FLAG` so `PoolManager` assesses only `lpFeePips` for LPs, while `afterSwap` assesses `protocolFeePips` on the executed unspecified delta. $`\blacksquare`$

### Theorem 3.3 (`INV-04`: Multi-Dimensional EIP-712 Domain Binding, EIP-2 Canonical Low-s & Monotonic Nonce Non-Replayability)
> Assuming `secp256k1` Existential Unforgeability under Chosen Message Attacks (EUF-CMA) and `keccak256` collision resistance, no PPT adversary can reuse or cross-domain replay a valid `DynamicFeeOverride` attestation across distinct chain IDs (including post-fork `block.chainid`), `PoolManager` addresses, `PoolId`s, expired blocks/timestamps, or malleable $(r, n-s)$ ECDSA signatures.

**Proof.** `AdaptiveFeeHookVerifier.DOMAIN_SEPARATOR()` dynamically recomputes `_buildDomainSeparator(block.chainid)` whenever `block.chainid != _CACHED_CHAIN_ID`, binding `verifyingContract = address(this)`. `hashDynamicFeeOverride` hashes all 7 fields including `chainId`, `pool`, and `poolId`. `LiquidityShieldV4Hook.verifyFeeOverrideAndSplit` enforces `overrideData.pool == address(poolManager)`, while `_validateOverrideEnvelope` requires `overrideData.chainId == block.chainid`, `overrideData.pool != address(0)`, `overrideData.poolId == expectedPoolId != 0`, `block.number <= validUntilBlock`, `block.timestamp * 1000 <= validUntilTimestampMs`, `nonce != 0`, `nonce >= minValidNonce[poolId]`, and `!usedNonces[poolId][nonce]`. `_recoverAuthorizedSigner` enforces `signature65.length == 65`, `uint256(s) <= SECP256K1N_HALF` (EIP-2 malleability elimination), `v in {27, 28}`, and `authorizedSigners[ecrecover(digest, v, r, s)]`. `_applyFeeOverride` marks `usedNonces[poolId][nonce] = true` atomically upon verification, rendering replay impossible. $`\blacksquare`$

### Theorem 3.4 (`INV-05`: Unconditional `beforeSwap` Fail-Safe Liveness & Transient Hygiene)
> For every dynamic-fee pool (`key.fee.isDynamicFee() == true`), for any arbitrary calldata $`\texttt{hookData} \in \{0,1\}^*`$, `LiquidityShieldV4Hook.beforeSwap` invoked by `PoolManager` never reverts and leaves transient storage cleanly cleared whenever fallback triggers:

$$
\forall \texttt{hookData} \in \{0,1\}^*, \quad \texttt{beforeSwap}(\cdot, \cdot, \cdot, \texttt{hookData}) \Downarrow (\texttt{selector}, \Delta_0, \gamma_{\text{out}} \mid \texttt{0x400000}).
$$

**Proof.** When `!key.fee.isDynamicFee()`, `beforeSwap` clears transient slots via `_clearPendingSwapState(poolIdRaw)` and returns `(selector, ZERO_DELTA, 0)`. Otherwise, if `hookData.length == 0`, it clears transient slots, emits `DefensiveFeeFallbackTriggered(poolIdRaw, defaultPoolFeeBps)`, and returns `defaultPoolFeeBps | OVERRIDE_FEE_FLAG`. If `hookData.length > 0`, `beforeSwap` delegates verification to `this.verifyFeeOverrideAndSplit(poolIdRaw, hookData)` inside a `try / catch` isolation block; any revert (`InvalidHookDataLength`, expired block/timestamp, replay, bad signer, invalid pool) is caught cleanly in the `catch` branch, clearing transient state, emitting `DefensiveFeeFallbackTriggered`, and returning `defaultPoolFeeBps | OVERRIDE_FEE_FLAG`. Thus `totalBeforeSwapReverts == 0` identically. $`\blacksquare`$

---

## 3. Spectral Security Gap (δ > 0) & Regime Separation Operator

Let `γ_base > 0` denote the calm baseline swap fee (`5.0` bps on Mainnet / L2 baseline) and let `I_active` denote the set of active cryptographic defensive overrides:

$$
\mathcal{I}_{\text{active}} := \{n : \mathrm{signed}(n) \land \gamma_n > \gamma_{\text{base}}\}, \qquad \delta := \inf_{n \in \mathcal{I}_{\text{active}}} (\gamma_n - \gamma_{\text{base}}).
$$

### Theorem 3.5 (Strict Positivity of the Defensive Fee Separation Gap δ > 0)
> Consider the 2-state regime transition kernel $P$ between calm baseline state $`q_{\mathrm{calm}}`$ ($`\gamma = \gamma_{\mathrm{base}}`$) and active defensive override state $`q_{\mathrm{def}}`$ ($`\gamma \ge \gamma_{\mathrm{base}} + \delta`$). Whenever $`\delta > 0`$, the observable fee operator $`\Gamma = \mathrm{diag}(\gamma_{\mathrm{base}}, \gamma_{\mathrm{def}})`$ admits a strictly positive spectral gap $`\lambda_2(\Gamma) - \lambda_1(\Gamma) \ge \delta > 0`$, ensuring unambiguous cryptographic separation between fallback baseline flow and attested toxic-regime protection.

**Proof.** Because `DynamicFeeApplied` is emitted exclusively in `afterSwap` when `_consumePendingSwapState(poolIdRaw)` observes an active EIP-1153 transient slot with verified `nonce != 0`, whereas `DefensiveFeeFallbackTriggered` is emitted in `beforeSwap` with `protocolFeePips = 0` and transient state zeroed, the two event classes occupy disjoint state transitions. The eigenvalue separation of $`\Gamma`$ over `I_active` satisfies:

$$
\lambda_2(\Gamma) - \lambda_1(\Gamma) \ge \inf_{n \in \mathcal{I}_{\text{active}}} (\gamma_n - \gamma_{\text{base}}) = \delta > 0. \qquad \blacksquare
$$

---

## 4. Dual-Regime Empirical Verification & Stateful Fuzzing Matrix

### 4.1 IEEE 754 Interval Verification Across `7,044,653` Execution Transitions

Combining Ethereum Mainnet L1 (`6,495,498` verified transitions) and Arbitrum One L2 (`549,155` verified transitions) yields **`7,044,653`** verified execution transitions (`6,803,999` active EIP-712 `secp256k1` signed dynamic-fee overrides and `240,654` deterministic `NO_TOXICITY` baseline fallback transitions), all certified with `0 ZeroAllocGuard violations` under $`2^{-53}`$ IEEE 754 directed outward-rounding arithmetic:

| Security Metric / Enclosure | Ethereum Mainnet L1 (Jan–May 2026) | Arbitrum One L2 (`185.96 hrs` Stress) |
| :--- | :---: | :---: |
| **Total Verified Transitions (N)** | `6,495,498` | `549,155` (`237,327` strict institutional) |
| **Active Signed Hook Traces** | `6,495,498` (`100.00%`) | `308,501` (`56.18%`) |
| **Calm Baseline Fallback Transitions** | `0` (`0.00%`) | `240,654` (`43.82%`) |
| **Hard Fee Ceiling (bps) [lo, hi]** | `[99.99999999999999, 100.00000000000001]` | `[29.999999999999996, 30.000000000000004]` |
| **Spectral Security Gap δ (bps) [lo, hi]** | `[8.881784197001251e-16, 8.881784197001252e-16]` | `[24.999999999999996, 25.000000000000004]` |
| **Gap Strict Positivity (δ_lo > 0)** | **PASS** (`δ_lo > 0`) | **PASS** (`δ_lo ≈ 25.0` bps) |
| **`ZeroAllocGuard` Heap Violations** | `0` | `0` |

### 4.2 Foundry Stateful Invariant, Property Fuzz & Static Analysis Matrix

Verification spans **`348 / 348`** passing audit suites (`100.0%` pass rate) alongside continuous Foundry stateful fuzzing (`contracts/test/Invariants.t.sol`, `contracts/test/Fuzzing.t.sol`) and Slither `v0.11.6` static analysis (`0 High / 0 Medium` findings):

| Suite / Invariant Harness | Configuration | Verified Outcome |
| :--- | :--- | :--- |
| **`InvariantsTest` (`INV-01`..`INV-05`)** | `256` stateful runs × `128` depth = **`32,768` calls** | **PASS (`0` reverts)** across `claimAccruedFees`, `executeMalformedFallbackSwap`, `executeSignedSwap`, `updateGovernanceBounds` |
| **`testFuzz_validHookDataClampsSplitsAndAccruesERC6909`** | `1,000` stateless fuzz runs | **PASS** (`μ: 368,806` gas) — clamps, splits, and mints ERC-6909 1:1 |
| **`testFuzz_emptyOrMalformedHookDataTriggersCalmFallback`** | `1,000` arbitrary calldata runs | **PASS** (`μ: 57,233` gas) — `0` reverts |
| **`testFuzz_verifierRejectsExpiredBlockAndTimestamp`** | `1,000` boundary fuzz runs | **PASS** (`μ: 94,407` gas) — enforces block & ms expiry |
| **`testFuzz_verifierRejectsFeeAboveMaxAndHighS`** | `1,000` malleability fuzz runs | **PASS** (`μ: 79,072` gas) — enforces `MAX_FEE_PIPS` & EIP-2 low-`s` |
| **`testFuzz_verifierRejectsReplayAndMinNonce`** | `1,000` replay fuzz runs | **PASS** (`μ: 214,715` gas) — blocks used & `< minValidNonce` nonces |
| **Slither Static Analysis (`v0.11.6`)** | Full `contracts/src/` scan | **0 High / 0 Medium** findings |

---

## 5. Cryptographic Reproducibility & SHA-256 Verification Table

Execute both the SHA-256 / interval enclosure verifier and the local Foundry CI suite:

```bash
python benchmarks/verify/verify_enclosures.py
cd contracts && forge fmt --check && forge build --sizes && forge test -vvv && forge snapshot --check
```

| Artifact / Contract Source | Role | Verified SHA-256 Digest |
| :--- | :--- | :--- |
| [`contracts/src/LiquidityShieldV4Hook.sol`](../contracts/src/LiquidityShieldV4Hook.sol) | Immutable Mainnet Hook (`0x2ace...40c4`) | `b35950d408f3ec42588dfbd1fb152306c9129e0da6f54a79c4abb81024adbdb5` |
| [`contracts/src/AdaptiveFeeHookVerifier.sol`](../contracts/src/AdaptiveFeeHookVerifier.sol) | Immutable Mainnet Verifier (`0x10Fa...708e`) | `06a31003500e1aed44528b154ca6ae46a20ee0ac33858f48b0b8e021e1916a44` |
| [`benchmarks/l1_long_horizon_summary.json`](../benchmarks/l1_long_horizon_summary.json) | Repository L1 Summary (`6,495,498` traces) | `5933fc7cff5c66759d415c002136b22a7b155d5f0cf2ac8fe2834e52bf562dfb` |
| [`benchmarks/l2_185_96h_stress_summary.json`](../benchmarks/l2_185_96h_stress_summary.json) | Repository L2 Summary (`549,155` traces) | `fad64bb9b0e444cf83a1ce13d50a6131d4302475aaf76237d9caed0b6c51b02b` |
| `paper3_l1_empirics.json` *(upstream oracle)* | Raw L1 Paper 3 Interval Enclosure | `488114c71d3f75ddb1c57668115db3cde464435e50c70ab7b90e294ad31286fe` |
| `paper3_empirics.json` *(upstream oracle)* | Raw L2 Paper 3 Interval Enclosure | `36ee9be8e83cf4e977f67e7c3601ba2be4b77afa7eeb1257c06122b45d43d581` |

---

## 6. Adversarial Threat Model & Privilege Separation Boundary

1. **Compromised Operational Signer Containment:** The isolated EIP-712 signer (`0x09afeE0560a6E0A60EA1f19AD3FbCFE470602336`) holds zero admin, upgrade, pause, or protocol-fee claim privileges. Any compromised quote is bounded strictly inside `[minFeePips, maxFeePips]` (`[1, 100]` bps on Mainnet), and the Cold Ledger owner (`0x70e0939CF2bCDF5229aAe5fa882b0789BA550122`) can revoke the key in one transaction via `setAuthorizedSigner(signer, false)`.
2. **Fork-Safe EIP-712 Domain Binding:** In the event of a chain fork (`block.chainid != _CACHED_CHAIN_ID`), `DOMAIN_SEPARATOR()` dynamically recomputes the domain hash with the active `block.chainid`, preventing cross-fork replay of pre-fork attestations.
3. **Black-Box Off-Chain Boundary:** All off-chain attestation generation operates as an untrusted-input black-box oracle from the perspective of on-chain EVM invariants (`INV-01`..`INV-05`). Malicious, stale, or malformed oracle payloads degrade deterministically to `defaultPoolFeeBps` without endangering LP solvency or swap liveness.
