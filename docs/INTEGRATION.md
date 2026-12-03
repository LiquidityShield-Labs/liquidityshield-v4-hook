# Institutional Integration Specification: LiquidityShield v4

> **Audience:** Institutional Liquidity Managers, Market Makers, Active LP Vaults, and Uniswap v4 Protocol Integrators  
> **Scope:** Security Invariants, Zero-Principal Custody Proof, Pool Attachment, `EIP-712` / `hookData` Schema, Failure-Mode Liveness, and Gas Benchmarks  
> **Off-Chain Architecture Model:** Authenticated Black-Box Cryptographic Oracle (`16.51 μs` P50 / `39.02 μs` P99 signing latency) communicating exclusively via `384`-byte `EIP-712` typed payloads passed in `hookData`.

---

## 1. Security Model & Formal Guarantees

### 1.1 Zero-Principal Custody Proof

`LiquidityShieldV4Hook` is structurally incapable of custodying, locking, diverting, or rehypothecating LP principal or swapper funds:

1. **Singleton Custody Isolation:** 100% of LP liquidity reserves and swap balances remain inside the canonical Uniswap v4 `PoolManager` (`0x000000000004444c5dc75cB358380D2e3dE08A90` on Ethereum Mainnet).
2. **Restricted Hook Bitmask (`0x00C4`):** `LiquidityShieldV4Hook` encodes only `BEFORE_SWAP_FLAG` (`0x0080`), `AFTER_SWAP_FLAG` (`0x0040`), and `AFTER_SWAP_RETURNS_DELTA_FLAG` (`0x0004`), validated at deployment by `Hooks.validateHookPermissions(IHooks(address(this)), getHookPermissions())`. All liquidity, initialization, and donation hooks (`beforeInitialize`, `afterInitialize`, `beforeAddLiquidity`, `afterAddLiquidity`, `beforeRemoveLiquidity`, `afterRemoveLiquidity`, `beforeDonate`, `afterDonate`) are disabled and explicitly revert with `HookNotImplemented()`.
3. **No Native ETH or ERC-20 Custody Surface:** `LiquidityShieldV4Hook` defines neither `receive()` nor `fallback()`, contains zero `ERC20.transfer`, `transferFrom`, or `approve` calls, and has no arbitrary external sweep function.
4. **Transiently Gated Fee-Only Claims:** Protocol fee shares accrue exclusively on executed `unspecified` swap deltas in `afterSwap` via `poolManager.mint(address(this), unspecifiedCurrency.toId(), protocolFeeAmount)` (ERC-6909 claims). Claims via `claimProtocolFees(currency, amount)` are gated by `nonReentrant`, `msg.sender == protocolFeeRecipient || msg.sender == owner`, available balance checks (`accruedProtocolFeesByCurrency[currency]`), and an EIP-1153 transient authorization slot (`_UNLOCK_AUTHORIZED_SLOT`) verified and immediately cleared inside `unlockCallback`. `unlockCallback` executes only `poolManager.burn(...)` + `poolManager.take(...)` up to the accrued protocol fee balance—never touching pool liquidity.
5. **Strict Role Separation:** The off-chain `EIP-712` signer holds zero governance, upgrade, pause, or withdrawal privileges. Only the Cold Owner (`0x70e0939CF2bCDF5229aAe5fa882b0789BA550122` on Ethereum Mainnet) can update fee bounds, rotate signers/callers, or claim accrued protocol fees.

### 1.2 Hardcoded & Governance Safety Invariants

| Invariant / Constant | Contract | Hard Bound / Enforcement | Verified By |
| :--- | :--- | :--- | :--- |
| **`MAX_FEE_PIPS`** | `LiquidityShieldV4Hook` / `AdaptiveFeeHookVerifier` | `1_000_000` (`100%` pips ceiling; immutable constant) | `FuzzingTest`, `InvariantsTest` |
| **Governance Fee Ordering** | `LiquidityShieldV4Hook` | `minFeePips <= defaultPoolFeeBps <= maxFeePips <= MAX_FEE_PIPS` enforced in `constructor` and setters; Mainnet config: `[100, 500, 10_000]` (`1`, `5`, `100` bps) | `InvariantsTest.invariant_feeOrderingAndHardCeilings` |
| **On-Chain Fee Clamping** | `LiquidityShieldV4Hook` | Every verified `feePips` is clamped to `[minFeePips, maxFeePips]` prior to split | `FuzzingTest.testFuzz_validHookDataClampsSplitsAndAccruesERC6909` |
| **`MAX_PROTOCOL_SHARE_BPS`** | `LiquidityShieldV4Hook` | `5_000` (`50.00%` of dynamic fee, denominator `BPS_DENOMINATOR = 10_000`; Mainnet config: `1_500` = `15.00%`) | `FuzzingTest.test_accessControlAndGovernanceCeilings` |
| **Zero Double-Charging** | `LiquidityShieldV4Hook` | `protocolFeePips = (clampedFeePips * protocolFeeShareBps) / 10_000`; `lpFeePips = clampedFeePips - protocolFeePips`. `beforeSwap` returns `lpFeePips \| OVERRIDE_FEE_FLAG` (`0x400000`) | `FuzzingTest.testFuzz_validHookDataClampsSplitsAndAccruesERC6909` |
| **Canonical Payload Length** | `LiquidityShieldV4Hook` | `CANONICAL_HOOK_DATA_LENGTH == 384` bytes (`12` ABI words); any other non-zero length reverts inside `try/catch` and triggers calm fallback | `FuzzingTest.testFuzz_emptyOrMalformedHookDataTriggersCalmFallback` |
| **Signature TTL / Expiry** | `AdaptiveFeeHookVerifier` | Dual expiry: `block.number <= validUntilBlock` and `block.timestamp * 1000 <= validUntilTimestampMs` | `FuzzingTest.testFuzz_verifierRejectsExpiredBlockAndTimestamp` |
| **Domain, Pool & Replay Binding** | `AdaptiveFeeHookVerifier` | Enforces `overrideData.chainId == block.chainid`, `overrideData.pool == address(poolManager)`, `overrideData.poolId == expectedPoolId != 0`, `nonce != 0`, `nonce >= minValidNonce[poolId]`, and `!usedNonces[poolId][nonce]` | `FuzzingTest.testFuzz_verifierRejectsReplayAndMinNonce`, `InvariantsTest.invariant_noNonceReplay` |
| **EIP-2 Malleability Guard** | `AdaptiveFeeHookVerifier` | Rejects non-65-byte signatures, invalid `v` (normalizes `0/1` to `27/28`), and high-`s` values (`uint256(s) > SECP256K1N_HALF`), plus `ecrecover != address(0)` and `authorizedSigners[signer]` | `FuzzingTest.testFuzz_verifierRejectsFeeAboveMaxAndHighS` |
| **Caller Gating** | Both Contracts | `beforeSwap`, `afterSwap`, `unlockCallback` require `onlyPoolManager`; `verifyAndApplyFeeOverride` / `consumeFeeOverride` require `onlyAuthorizedCaller` | `FuzzingTest.test_accessControlAndGovernanceCeilings` |
| **Permissionless Liveness** | `LiquidityShieldV4Hook` | `beforeSwap` wraps `this.verifyFeeOverrideAndSplit(...)` in `try/catch`; empty or invalid `hookData` emits `DefensiveFeeFallbackTriggered` and applies `defaultPoolFeeBps` | `InvariantsTest.invariant_failSafeLiveness` |

### 1.3 Auditor & Integrator Edge-Case Notes

- **Canonical Low-`s` + `v` Normalization:** `_recoverAuthorizedSigner` normalizes `v in {0, 1}` to `{27, 28}` and enforces `uint256(s) <= SECP256K1N_HALF`. Combined with single-use `usedNonces[poolId][nonce]`, signature malleability cannot produce a second valid execution.
- **Public Mempool Front-Running Resilience:** Because `beforeSwap` wraps verification in `try/catch` and falls back to `defaultPoolFeeBps` rather than reverting, if a signed `hookData` payload's `(poolId, nonce)` is consumed first in a public mempool race, subsequent swaps still settle permissionlessly without DoS. Institutional orderflow should route via private RPCs or L2 FIFO sequencers to avoid public mempool nonce contention.
- **Multi-Hop Transient Slot Isolation:** Pending swap metadata (`signer`, `clampedFeePips`, `lpFeePips`, `protocolFeePips`, `active`, `nonce`) is stored in EIP-1153 transient storage keyed by `keccak256(abi.encodePacked(poolIdRaw, seed))` and immediately zeroed in `_consumePendingSwapState` during `afterSwap`, isolating concurrent/nested swaps across distinct `PoolId`s within the same `PoolManager.unlock` transaction.
- **Exact-Input vs. Exact-Output Accounting:** `afterSwap` computes `unspecifiedIsCurrency1 = (params.amountSpecified < 0) == params.zeroForOne`, ensuring `protocolFeeAmount` is always taken from the swap's *unspecified* side (`currency1` for exact-in `zeroForOne` or exact-out `!zeroForOne`; `currency0` for exact-in `!zeroForOne` or exact-out `zeroForOne`).
- **Claimable vs. Telemetry Balances:** Integrators and treasury monitors should read `accruedProtocolFeesByCurrency(currency)` as the authoritative claimable ERC-6909 balance (`1:1` with `poolManager.balanceOf(address(hook), currency.toId())`). Note that `accruedProtocolFees(poolId)` and `accruedProtocolFeesByPoolAndCurrency(poolId, currency)` are cumulative lifetime telemetry counters (not decremented on claim).

---

## 2. Uniswap v4 Pool Initialization & Hook Attachment

### 2.1 Hook Permission Bitmask (`0x00C4`) & `CREATE2` Salt Mining

Uniswap v4 determines active callbacks from the lowest 14 bits (`Hooks.ALL_HOOK_MASK = 0x3FFF`) of the deployed hook address:

| Flag Constant | Bit Shift | Hex Value | `LiquidityShieldV4Hook` |
| :--- | :---: | :---: | :---: |
| `BEFORE_SWAP_FLAG` | `1 << 7` | `0x0080` | **Enabled (`true`)** |
| `AFTER_SWAP_FLAG` | `1 << 6` | `0x0040` | **Enabled (`true`)** |
| `AFTER_SWAP_RETURNS_DELTA_FLAG` | `1 << 2` | `0x0004` | **Enabled (`true`)** |
| All other 11 flags (`beforeInitialize`, liquidity, donate, etc.) | — | `0x0000` | **Disabled (`false`)** |
| **Combined Permission Mask** | — | **`0x00C4`** | **Validated in Constructor** |

When deploying a dedicated hook instance via the canonical deterministic `CREATE2` deployer (`0x4e59b44847b379578588920cA78FbF26c0B4956C`), mine a `bytes32 salt` satisfying `(uint160(predicted) & Hooks.ALL_HOOK_MASK) == 0x00C4`:

```solidity
address constant CREATE2_FACTORY = 0x4e59b44847b379578588920cA78FbF26c0B4956C;
uint160 constant TARGET_FLAGS =
    Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG; // 0x00C4

bytes memory creationCode = abi.encodePacked(
    type(LiquidityShieldV4Hook).creationCode,
    abi.encode(poolManager, verifier, owner, feeRecipient, defaultFeeBps, minFeePips, maxFeePips, protocolShareBps)
);
bytes32 initCodeHash = keccak256(creationCode);

bytes32 salt;
address predictedHook;
for (uint256 s = 0;; ++s) {
    bytes32 candidate = bytes32(s);
    address addr = address(
        uint160(uint256(keccak256(abi.encodePacked(bytes1(0xff), CREATE2_FACTORY, candidate, initCodeHash))))
    );
    if ((uint160(addr) & Hooks.ALL_HOOK_MASK) == TARGET_FLAGS && addr.code.length == 0) {
        salt = candidate;
        predictedHook = addr;
        break;
    }
}
```

### 2.2 Canonical Multi-Chain Registry

| Network | Chain ID | Canonical `Uniswap v4 PoolManager` | Hook / Verifier |
| :--- | :---: | :--- | :--- |
| **Ethereum Mainnet** | `1` | `0x000000000004444c5dc75cB358380D2e3dE08A90` | Hook: `0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4`<br>Verifier: `0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e` |
| **Base Sepolia** (Testnet Primary) | `84532` | `0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408` | Deployed per run via [`DeployAndVerifyTestnet.s.sol`](../contracts/script/DeployAndVerifyTestnet.s.sol) |
| **Arbitrum Sepolia** (Testnet Secondary) | `421614` | `0xFB3e0C6F74eB1a21CC1Da29aeC80D2Dfe6C9a317` | Deployed per run via [`DeployAndVerifyTestnet.s.sol`](../contracts/script/DeployAndVerifyTestnet.s.sol) |

### 2.3 Pool Initialization, Liquidity Provisioning & Swap Execution (Solidity)

Pools using `LiquidityShieldV4Hook` **must** set `fee: LPFeeLibrary.DYNAMIC_FEE_FLAG` (`0x800000`) and strictly sort `currency0 < currency1`. Note that Uniswap v4 `PoolManager` requires all liquidity modifications and swaps to execute inside `IUnlockCallback.unlockCallback` and requires non-zero `sqrtPriceLimitX96` bounds on swaps:

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20Minimal} from "@uniswap/v4-core/src/interfaces/external/IERC20Minimal.sol";
import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "@uniswap/v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {ModifyLiquidityParams, SwapParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";

contract InstitutionalV4Router is IUnlockCallback {
    uint160 internal constant MIN_SQRT_PRICE_LIMIT = 4_295_128_740; // MIN_SQRT_PRICE + 1
    uint160 internal constant MAX_SQRT_PRICE_LIMIT =
        1_461_446_703_485_210_103_287_273_052_203_988_822_378_723_970_341; // MAX_SQRT_PRICE - 1

    IPoolManager public immutable poolManager;

    constructor(IPoolManager _poolManager) {
        poolManager = _poolManager;
    }

    function buildPoolKey(address tokenA, address tokenB, int24 tickSpacing, IHooks hook)
        public
        pure
        returns (PoolKey memory key)
    {
        (address t0, address t1) = tokenA < tokenB ? (tokenA, tokenB) : (tokenB, tokenA);
        key = PoolKey({
            currency0: Currency.wrap(t0),
            currency1: Currency.wrap(t1),
            fee: LPFeeLibrary.DYNAMIC_FEE_FLAG, // 0x800000
            tickSpacing: tickSpacing,
            hooks: hook
        });
    }

    function initializePool(PoolKey calldata key, uint160 sqrtPriceX96) external returns (int24) {
        return poolManager.initialize(key, sqrtPriceX96);
    }

    function addLiquidity(PoolKey calldata key, int24 tickLower, int24 tickUpper, int256 liquidityDelta)
        external
    {
        poolManager.unlock(abi.encode(uint8(0), key, tickLower, tickUpper, liquidityDelta, false, int256(0), bytes("")));
    }

    function swapExactIn(PoolKey calldata key, bool zeroForOne, uint256 amountIn, bytes calldata hookData)
        external
    {
        poolManager.unlock(abi.encode(uint8(1), key, int24(0), int24(0), int256(0), zeroForOne, -int256(amountIn), hookData));
    }

    function unlockCallback(bytes calldata data) external override returns (bytes memory) {
        require(msg.sender == address(poolManager), "ONLY_POOL_MANAGER");
        (
            uint8 mode,
            PoolKey memory key,
            int24 tickLower,
            int24 tickUpper,
            int256 liquidityDelta,
            bool zeroForOne,
            int256 amountSpecified,
            bytes memory hookData
        ) = abi.decode(data, (uint8, PoolKey, int24, int24, int256, bool, int256, bytes));

        BalanceDelta delta;
        if (mode == 0) {
            (delta,) = poolManager.modifyLiquidity(
                key,
                ModifyLiquidityParams({
                    tickLower: tickLower,
                    tickUpper: tickUpper,
                    liquidityDelta: liquidityDelta,
                    salt: bytes32(0)
                }),
                ""
            );
        } else {
            delta = poolManager.swap(
                key,
                SwapParams({
                    zeroForOne: zeroForOne,
                    amountSpecified: amountSpecified,
                    sqrtPriceLimitX96: zeroForOne ? MIN_SQRT_PRICE_LIMIT : MAX_SQRT_PRICE_LIMIT
                }),
                hookData
            );
        }

        _settle(key.currency0, delta.amount0());
        _settle(key.currency1, delta.amount1());
        return "";
    }

    function _settle(Currency currency, int128 amountDelta) internal {
        if (amountDelta < 0) {
            uint256 owed = uint256(int256(-amountDelta));
            poolManager.sync(currency);
            require(IERC20Minimal(Currency.unwrap(currency)).transfer(address(poolManager), owed));
            poolManager.settle();
        } else if (amountDelta > 0) {
            poolManager.take(currency, address(this), uint256(int256(amountDelta)));
        }
    }
}
```

---

## 3. Cryptographic Signal Interface (`hookData` & `EIP-712` Spec)

### 3.1 `EIP-712` Domain Separator & Typed Struct

All signed fee overrides are verified by `AdaptiveFeeHookVerifier` using EIP-712 typed structured data (`\x19\x01 || DOMAIN_SEPARATOR() || structHash`):

- **Domain Typehash:** `keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)")`
- **Domain Name:** `"LiquidityShieldV4Hook"` (`DOMAIN_NAME_HASH = keccak256("LiquidityShieldV4Hook")`)
- **Domain Version:** `"1"` (`DOMAIN_VERSION_HASH = keccak256("1")`)
- **`chainId`:** `block.chainid` (recomputed dynamically if the chain forks)
- **`verifyingContract`:** `address(verifier)` (`0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e` on Ethereum Mainnet)

```solidity
bytes32 public constant DYNAMIC_FEE_TYPEHASH = keccak256(
    "DynamicFeeOverride(uint256 chainId,address pool,bytes32 poolId,uint24 feePips,uint64 validUntilBlock,uint64 validUntilTimestampMs,uint64 nonce)"
);

struct DynamicFeeOverride {
    uint256 chainId;               // Must match block.chainid
    address pool;                  // Must match address(poolManager)
    bytes32 poolId;                // Must match PoolId.unwrap(key.toId()) != 0
    uint24 feePips;                // Total fee in 1e-6 pips (<= 1_000_000)
    uint64 validUntilBlock;        // Must satisfy block.number <= validUntilBlock
    uint64 validUntilTimestampMs;  // Must satisfy block.timestamp * 1000 <= validUntilTimestampMs
    uint64 nonce;                  // Non-zero, >= minValidNonce[poolId], and unconsumed
}
```

### 3.2 Canonical `384`-Byte `hookData` ABI Schema

When attaching a signed oracle payload, `hookData` **must** equal `abi.encode(DynamicFeeOverride, bytes)` with a `65`-byte `signature65` (`r || s || v`), yielding exactly **`384` bytes (`12` 32-byte ABI words)**:

| Byte Range | Word | Field | Solidity Type / Constraint |
| :--- | :---: | :--- | :--- |
| `0x000`–`0x01F` | `0` | `overrideData.chainId` | `uint256` (`block.chainid`) |
| `0x020`–`0x03F` | `1` | `overrideData.pool` | `address` (`address(poolManager)`) |
| `0x040`–`0x05F` | `2` | `overrideData.poolId` | `bytes32` (`PoolId.unwrap(key.toId())`) |
| `0x060`–`0x07F` | `3` | `overrideData.feePips` | `uint24` (`0 .. 1_000_000` pips) |
| `0x080`–`0x09F` | `4` | `overrideData.validUntilBlock` | `uint64` (block deadline) |
| `0x0A0`–`0x0BF` | `5` | `overrideData.validUntilTimestampMs` | `uint64` (millisecond Unix timestamp deadline) |
| `0x0C0`–`0x0DF` | `6` | `overrideData.nonce` | `uint64` (unordered single-use nonce `> 0`) |
| `0x0E0`–`0x0FF` | `7` | `signature65` offset | `0x00...0100` (`256`) |
| `0x100`–`0x11F` | `8` | `signature65.length` | `0x00...0041` (`65`) |
| `0x120`–`0x13F` | `9` | `r` | `bytes32` |
| `0x140`–`0x15F` | `10` | `s` | `bytes32` (`uint256(s) <= SECP256K1N_HALF`) |
| `0x160`–`0x17F` | `11` | `v` + 31 zero pad bytes | `uint8` (`27`/`28` or `0`/`1`) |

#### Solidity Attestation Encoding Example

```solidity
import {IAdaptiveFeeHookVerifier} from "../contracts/src/interfaces/IAdaptiveFeeHookVerifier.sol";

bytes memory hookData = abi.encode(
    IAdaptiveFeeHookVerifier.DynamicFeeOverride({
        chainId: block.chainid,
        pool: 0x000000000004444c5dc75cB358380D2e3dE08A90, // Canonical PoolManager
        poolId: PoolId.unwrap(key.toId()),
        feePips: feePips,                   // 1e-6 units (e.g., 500 = 5 bps, 10_000 = 100 bps)
        validUntilBlock: validUntilBlock,
        validUntilTimestampMs: validUntilTimestampMs,
        nonce: nonce                        // Unique non-zero uint64 >= minValidNonce[poolId]
    }),
    signature65                             // 65-byte EIP-712 signature (r || s || v)
);
require(hookData.length == 384, "NON_CANONICAL_HOOK_DATA");
```

#### TypeScript (`viem`) Attestation Encoding Example

```ts
import { encodeAbiParameters, Hex } from "viem";

export interface DynamicFeeOverride {
  chainId: bigint;
  pool: `0x${string}`;
  poolId: `0x${string}`;
  feePips: number;
  validUntilBlock: bigint;
  validUntilTimestampMs: bigint;
  nonce: bigint;
}

export function encodeHookData(overridePayload: DynamicFeeOverride, signature65: Hex): Hex {
  const encoded = encodeAbiParameters(
    [
      {
        type: "tuple",
        components: [
          { name: "chainId", type: "uint256" },
          { name: "pool", type: "address" },
          { name: "poolId", type: "bytes32" },
          { name: "feePips", type: "uint24" },
          { name: "validUntilBlock", type: "uint64" },
          { name: "validUntilTimestampMs", type: "uint64" },
          { name: "nonce", type: "uint64" },
        ],
      },
      { type: "bytes" },
    ],
    [overridePayload, signature65]
  );
  if ((encoded.length - 2) / 2 !== 384) {
    throw new Error("Non-canonical hookData length (expected 384 bytes)");
  }
  return encoded;
}
```

### 3.3 End-to-End Verification Flow

```mermaid
flowchart LR
    O["Authenticated Black-Box Cryptographic Oracle (16.51 µs P50)"] -->|"384B hookData"| R["Router / Integrator"]
    R -->|"PoolManager.swap(key, params, hookData)"| B["LiquidityShieldV4Hook.beforeSwap()"]
    B -->|"hookData.length == 0"| F["DefensiveFeeFallbackTriggered(poolId, defaultPoolFeeBps)"]
    B -->|"try this.verifyFeeOverrideAndSplit()"| V["AdaptiveFeeHookVerifier.verifyAndApplyFeeOverride()"]
    V -->|"Revert (expired / replay / bad sig)"| F
    V -->|"Valid EIP-712 + Low-s + Unused Nonce"| C["Clamp [minFeePips, maxFeePips] & Split LP/Protocol"]
    C -->|"tstore state; return lpFeePips | 0x400000"| A["LiquidityShieldV4Hook.afterSwap()"]
    A -->|"mint ERC-6909 protocol fee + emit DynamicFeeApplied"| E["Pool Settles Swap"]
```

1. **Oracle Payload Acquisition:** The integrator receives a `384`-byte `hookData` payload from the authenticated off-chain oracle (`16.51 μs` P50 signing latency), or leaves `hookData = 0x` if unavailable.
2. **PoolManager Dispatch:** The integrator invokes `poolManager.swap(key, params, hookData)` inside `unlockCallback`.
3. **Caller & Pool Type Check (`beforeSwap`):** `LiquidityShieldV4Hook` verifies `msg.sender == address(poolManager)`. If `!key.fee.isDynamicFee()`, it clears transient swap state and returns `(beforeSwap.selector, ZERO_DELTA, 0)`.
4. **Non-Reverting Verification Boundary (`beforeSwap`):**
   - If `hookData.length == 0`, it emits `DefensiveFeeFallbackTriggered(poolId, defaultPoolFeeBps)` and returns `defaultPoolFeeBps | OVERRIDE_FEE_FLAG`.
   - Otherwise, it calls `this.verifyFeeOverrideAndSplit(poolIdRaw, hookData)` inside `try/catch`.
5. **Cryptographic & Envelope Validation (`AdaptiveFeeHookVerifier`):** Checks `hookData.length == 384`, `overrideData.pool == address(poolManager)`, `chainId`, `poolId`, `feePips <= 1_000_000`, `block.number <= validUntilBlock`, `block.timestamp * 1000 <= validUntilTimestampMs`, `nonce != 0 && nonce >= minValidNonce && !usedNonces`, EIP-2 low-`s`, and `authorizedSigners[recovered]`. Marks `usedNonces[poolId][nonce] = true`.
6. **Clamping, Atomic Split & Transient Persistence:** Clamps `rawFeePips` to `[minFeePips, maxFeePips]`, computes `protocolFeePips` and `lpFeePips = clampedFeePips - protocolFeePips`, writes state to EIP-1153 transient storage (`tstore`), and returns `lpFeePips | OVERRIDE_FEE_FLAG`.
7. **Post-Swap Accrual (`afterSwap`):** Atomically loads and clears transient slots (`tload`/`tstore`), computes `protocolFeeAmount = FullMath.mulDiv(absUnspecified, protocolFeePips, 1_000_000)`, mints ERC-6909 claims to `address(this)` on `PoolManager`, emits `ProtocolFeeAccrued` + `DynamicFeeApplied`, and returns `SafeCast.toInt128(protocolFeeAmount)`.

---

## 4. Failure Modes, Liveness & Gas Benchmarks

### 4.1 Deterministic Fallback Matrix

| Failure / Edge Condition | Verifier / Hook Detection | On-Chain Outcome | Swap Reverts? | Protocol Fee Charged |
| :--- | :--- | :--- | :---: | :---: |
| **Empty `hookData` (`0` bytes)** | `hookData.length == 0` fast-path | Emits `DefensiveFeeFallbackTriggered`; applies `defaultPoolFeeBps` | **No** | `0` (`100%` to LPs) |
| **Malformed `hookData` (`!= 384` bytes or bad ABI)** | `InvalidHookDataLength` or ABI decode revert caught in `try/catch` | Emits `DefensiveFeeFallbackTriggered`; applies `defaultPoolFeeBps` | **No** | `0` (`100%` to LPs) |
| **Expired Block or Timestamp** | `SignatureExpiredBlock` / `SignatureExpiredTimestamp` caught in `try/catch` | Emits `DefensiveFeeFallbackTriggered`; applies `defaultPoolFeeBps`; nonce **not** consumed | **No** | `0` (`100%` to LPs) |
| **Replayed or Stale Nonce** | `NonceAlreadyUsed`, `NonceBelowMinimum`, or `InvalidNonceZero` caught | Emits `DefensiveFeeFallbackTriggered`; applies `defaultPoolFeeBps` | **No** | `0` (`100%` to LPs) |
| **Unauthorized Signer or High-`s` Signature** | `SignerNotAuthorized`, `SignatureSNotLow`, `InvalidSignatureV`, `InvalidRecoveredSigner` caught | Emits `DefensiveFeeFallbackTriggered`; applies `defaultPoolFeeBps`; nonce **not** consumed | **No** | `0` (`100%` to LPs) |
| **Wrong `chainId`, `pool`, or `poolId`** | `InvalidChainId`, `InvalidPoolManager`, or `InvalidPoolId` caught | Emits `DefensiveFeeFallbackTriggered`; applies `defaultPoolFeeBps` | **No** | `0` (`100%` to LPs) |
| **Network Congestion / Oracle Outage** | Missing or stale `hookData` in router submission | Deterministic calm baseline `defaultPoolFeeBps` (`500` pips = `5 bps`) | **No** | `0` (`100%` to LPs) |
| **Static-Fee Pool Attached to Hook** | `!key.fee.isDynamicFee()` | Clears transient slot; returns `(beforeSwap.selector, ZERO_DELTA, 0)` | **No** | `0` |

### 4.2 Verified Gas Overhead Metrics

The metrics below are extracted directly from `forge test --gas-report` (Solc `0.8.26`, `via_ir = true`, `optimizer_runs = 200`, `evm_version = "cancun"`) across `9` unit, fuzz (`1,000` runs each), and stateful invariant suites (`256` runs, `32,768` calls, `0` reverts):

#### Hot-Path Contract Function Gas (`forge test --gas-report`)

| Contract | Function | Min Gas | Avg Gas | Median Gas | Max Gas |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **`AdaptiveFeeHookVerifier`** | `verifyAndApplyFeeOverride` | `27,218` | `31,283` | `29,681` | `62,995` |
| **`AdaptiveFeeHookVerifier`** | `hashTypedDataV4` | `1,672` | `1,672` | `1,672` | `1,672` |
| **`LiquidityShieldV4Hook`** | `beforeSwap` (isolated call) | `24,169` | `24,169` | `24,169` | `24,169` |
| **`LiquidityShieldV4Hook`** | `claimProtocolFees` | `60,881` | `61,689` | `60,893` | `78,137` |
| **`MockPoolManager` Dispatch** | `callBeforeSwap` (fallback path) | `30,334` | `35,584` | `35,397` | `37,643` |
| **`MockPoolManager` Dispatch** | `executeSwap` (signed `beforeSwap` + `afterSwap` + ERC-6909) | `57,115` | `86,164` | `89,681` | `204,334` |

#### Foundry Snapshot Bounds ([`contracts/.gas-snapshot`](../contracts/.gas-snapshot)) & Deployment Sizes (`forge build --sizes`)

| Artifact / Suite | Metric | Verified Value |
| :--- | :--- | :--- |
| **`LiquidityShieldV4Hook`** | Runtime / Initcode Size | `7,634 B` / `8,919 B` (`16,942 B` EIP-170 margin) |
| **`AdaptiveFeeHookVerifier`** | Runtime / Initcode Size | `4,124 B` / `4,846 B` (`20,452 B` EIP-170 margin) |
| **`testFuzz_emptyOrMalformedHookDataTriggersCalmFallback`** | `1,000` fuzz runs | `μ: 57,233` / `~: 56,991` gas |
| **`testFuzz_validHookDataClampsSplitsAndAccruesERC6909`** | `1,000` fuzz runs (full swap + ERC-6909 claim) | `μ: 368,806` / `~: 366,977` gas |
| **`test_staticFeePoolBypassesHookOverride`** | Static-fee bypass | `44,966` gas |
| **Live / Forked Testnet 5-Scenario Receipts** | End-to-end `PoolManager` + `Hook` receipts | Recorded automatically in [`docs/TESTNET_PROOF.md`](TESTNET_PROOF.md) |

---

## 5. Event Indexing Specification

Indexers, LP vaults, and analytics pipelines should subscribe to the following canonical events:

| Contract | Event | Key Indexed Fields & Meaning |
| :--- | :--- | :--- |
| **`LiquidityShieldV4Hook`** | `DynamicFeeApplied(bytes32 indexed poolId, address indexed pool, uint24 totalFeePips, uint24 lpFeePips, uint24 protocolFeePips, uint64 nonce, address indexed signer)` | Emitted in `afterSwap` when a signed override was applied; confirms exact LP vs. protocol fee split. |
| **`LiquidityShieldV4Hook`** | `DefensiveFeeFallbackTriggered(bytes32 indexed poolId, uint24 fallbackFeePips)` | Emitted in `beforeSwap` whenever `hookData` is empty, malformed (`!= 384` bytes), expired, replayed, or invalid. |
| **`LiquidityShieldV4Hook`** | `ProtocolFeeAccrued(bytes32 indexed poolId, address indexed currency, address indexed recipient, uint256 amount)` | Emitted in `afterSwap` when `protocolFeeAmount > 0` is minted as ERC-6909 claims on `PoolManager`. |
| **`LiquidityShieldV4Hook`** | `ProtocolFeesClaimed(address indexed recipient, address indexed currency, uint256 amount)` | Emitted when `claimProtocolFees` burns ERC-6909 claims and transfers underlying tokens to `protocolFeeRecipient`. |
| **`AdaptiveFeeHookVerifier`** | `DynamicFeeOverrideVerified(address indexed pool, address indexed signer, uint24 feePips, uint64 nonce, bytes32 digest)` | Emitted upon valid signature verification and nonce consumption. |

---

## 6. Production Operational Checklist

- [ ] **Pool Configuration:** Verify `key.fee == 0x800000` (`LPFeeLibrary.DYNAMIC_FEE_FLAG`) and `key.hooks == 0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4` (Ethereum Mainnet).
- [ ] **Payload Length Check:** Confirm router `hookData` is exactly `384` bytes when attaching an oracle attestation, or `0` bytes for calm fallback.
- [ ] **Dedicated Private RPC / IPC:** Connect institutional orderflow and oracle ingestion to a dedicated private node (`wss://` / `https://` or co-located IPC) to eliminate public RPC rate-limit gaps (upgrading capture from `95.68%` to `100%` continuous uptime).
- [ ] **On-Chain Telemetry Verification:** Verify [`VerifyDeployment.s.sol`](../contracts/script/VerifyDeployment.s.sol) checks pass against Ethereum Mainnet RPC before enabling institutional LP vault allocations.

