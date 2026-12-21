# Architecture Specification: LiquidityShield v4

**Audit ID:** `LS-MAINNET-V4-2026`  
**Network:** Ethereum Mainnet (`Chain ID: 1`) — compatible with any Uniswap v4 `PoolManager` deployment

---

## 1. Separation of Powers

LiquidityShield v4 isolates real-time market microstructure inference (off-chain) from deterministic cryptographic verification, fee clamping, and ERC-6909 accounting (on-chain):

| Layer | Address / Component | Authority & Hard Boundaries |
| :--- | :--- | :--- |
| **Off-Chain Attestor** | Isolated EIP-712 Signer (`0x09afeE0560a6E0A60EA1f19AD3FbCFE470602336`) | Signs short-lived 7-field `DynamicFeeOverride` attestations (`16.51 µs` P50 / `39.02 µs` P99). Holds **zero** admin, upgrade, pause, or fund-sweep privileges. |
| **Cryptographic Verifier** | `AdaptiveFeeHookVerifier` ([`0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e`](https://etherscan.io/address/0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e#code)) | Enforces EIP-712 domain separation, `chainId` & `poolId` binding, block/timestamp expiry, unordered nonce uniqueness (`usedNonces`), monotonic `minValidNonce`, and EIP-2 low-`s` canonical signatures. |
| **Execution Hook (`0x00C4`)** | `LiquidityShieldV4Hook` ([`0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4`](https://etherscan.io/address/0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4#code)) | Enforces `onlyPoolManager`, non-reverting `beforeSwap` `try/catch` fallback, `[minFeePips, maxFeePips]` clamping, atomic LP/protocol fee split, and ERC-6909 accrual in `afterSwap`. |
| **Settlement & Custody** | `Uniswap v4 PoolManager` (`0x000000000004444c5dc75cB358380D2e3dE08A90`) | Holds 100% of LP liquidity and swapper balances. Hook never holds LP principal or ERC-20 custody. |
| **Cold Governance** | Ledger Owner & Fee Recipient (`0x70e0939CF2bCDF5229aAe5fa882b0789BA550122`) | Sole authority to rotate signers/callers, adjust `[minFeePips, defaultPoolFeeBps, maxFeePips]`, set `protocolFeeShareBps` (`<= 5_000`), and claim accrued ERC-6909 fees. |

---

## 2. Hook Permission Bitmask (`0x00C4`)

Uniswap v4 encodes active hook callbacks directly into the least-significant 14 bits (`Hooks.ALL_HOOK_MASK = 0x3FFF`) of the hook contract address, validated in `LiquidityShieldV4Hook.constructor` via `Hooks.validateHookPermissions`:

- `BEFORE_SWAP_FLAG` (`1 << 7 = 0x0080`): **Enabled** (`true`)
- `AFTER_SWAP_FLAG` (`1 << 6 = 0x0040`): **Enabled** (`true`)
- `AFTER_SWAP_RETURNS_DELTA_FLAG` (`1 << 2 = 0x0004`): **Enabled** (`true`)
- **Total Bitmask**: `0x0080 | 0x0040 | 0x0004 = 0x00C4` (matching `0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4`)

All other 11 callbacks (`beforeInitialize`, `afterInitialize`, `beforeAddLiquidity`, `afterAddLiquidity`, `beforeRemoveLiquidity`, `afterRemoveLiquidity`, `beforeDonate`, `afterDonate`, `beforeSwapReturnDelta`, `afterAddLiquidityReturnDelta`, `afterRemoveLiquidityReturnDelta`) are disabled and explicitly revert with `HookNotImplemented()`.

---

## 3. EIP-712 Typed Data Schema (`AdaptiveFeeHookVerifier`)

### Domain Separator
```solidity
EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)
```
- `name`: `"LiquidityShieldV4Hook"` (`DOMAIN_NAME_HASH = keccak256("LiquidityShieldV4Hook")`)
- `version`: `"1"` (`DOMAIN_VERSION_HASH = keccak256("1")`)
- `chainId`: `block.chainid` (`1` on Ethereum Mainnet; dynamically recomputed on chain fork)
- `verifyingContract`: `0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e` (`AdaptiveFeeHookVerifier`)

### `DynamicFeeOverride` Struct (7 Fields)
```solidity
bytes32 public constant DYNAMIC_FEE_TYPEHASH = keccak256(
    "DynamicFeeOverride(uint256 chainId,address pool,bytes32 poolId,uint24 feePips,uint64 validUntilBlock,uint64 validUntilTimestampMs,uint64 nonce)"
);

struct DynamicFeeOverride {
    uint256 chainId;               // Must match block.chainid
    address pool;                  // Must match address(poolManager)
    bytes32 poolId;                // Must match PoolId.unwrap(key.toId()) != 0
    uint24 feePips;                // 1e-6 units (<= MAX_FEE_PIPS = 1_000_000)
    uint64 validUntilBlock;        // Must satisfy block.number <= validUntilBlock
    uint64 validUntilTimestampMs;  // Must satisfy block.timestamp * 1000 <= validUntilTimestampMs
    uint64 nonce;                  // Non-zero, >= minValidNonce[poolId], and unconsumed
}
```

---

## 4. Canonical `hookData` Byte Layout (`384` Bytes)

`LiquidityShieldV4Hook.verifyFeeOverrideAndSplit` enforces `hookData.length == CANONICAL_HOOK_DATA_LENGTH` (`384` bytes = `12` ABI words) produced by `abi.encode(DynamicFeeOverride, bytes)` where `bytes.length == 65`:

| Byte Offset | Word Index | Field | ABI Type / Value |
| :--- | :---: | :--- | :--- |
| `0x000` – `0x01F` | `0` | `overrideData.chainId` | `uint256` |
| `0x020` – `0x03F` | `1` | `overrideData.pool` | `address` (left-padded, binds to `PoolManager`) |
| `0x040` – `0x05F` | `2` | `overrideData.poolId` | `bytes32` (`PoolId.unwrap(key.toId())`) |
| `0x060` – `0x07F` | `3` | `overrideData.feePips` | `uint24` (in `1e-6` pips) |
| `0x080` – `0x09F` | `4` | `overrideData.validUntilBlock` | `uint64` |
| `0x0A0` – `0x0BF` | `5` | `overrideData.validUntilTimestampMs` | `uint64` |
| `0x0C0` – `0x0DF` | `6` | `overrideData.nonce` | `uint64` |
| `0x0E0` – `0x0FF` | `7` | `signature65` offset | `0x100` (`256`) |
| `0x100` – `0x11F` | `8` | `signature65.length` | `65` (`0x41`) |
| `0x120` – `0x13F` | `9` | `signature65[0:32]` (`r`) | `bytes32` |
| `0x140` – `0x15F` | `10` | `signature65[32:64]` (`s`) | `bytes32` (`uint256(s) <= SECP256K1N_HALF`) |
| `0x160` – `0x17F` | `11` | `signature65[64]` (`v`) + 31 zero pad bytes | `uint8` (`27`/`28` or `0`/`1`) |

---

## 5. Swap Execution State Machine & EIP-1153 Transient Storage

```mermaid
stateDiagram-v2
    [*] --> beforeSwap: "PoolManager invokes beforeSwap(key, hookData)"
    beforeSwap --> StaticBypass: "!key.fee.isDynamicFee()"
    StaticBypass --> [*]: "Clear transient slot, return (selector, ZERO_DELTA, 0)"

    beforeSwap --> CalmFallback: "hookData.length == 0"
    beforeSwap --> VerifyEnvelope: "hookData.length > 0 (try this.verifyFeeOverrideAndSplit)"

    VerifyEnvelope --> CalmFallback: "catch (len != 384, expired, replay, bad sig, bad pool)"
    CalmFallback --> [*]: "Clear transient slot, emit DefensiveFeeFallbackTriggered, return defaultPoolFeeBps | OVERRIDE_FEE_FLAG"

    VerifyEnvelope --> ClampedSplit: "Verifier passes -> clamp to [minFeePips, maxFeePips]"
    ClampedSplit --> TransientStore: "tstore metaSlot & nonceSlot; return lpFeePips | OVERRIDE_FEE_FLAG"
    TransientStore --> afterSwap: "PoolManager executes swap with lpFeePips"

    afterSwap --> AccrueERC6909: "protocolFeeAmount > 0 on unspecified delta"
    afterSwap --> EmitZeroProtocolDelta: "protocolFeeAmount == 0"
    AccrueERC6909 --> [*]: "poolManager.mint(hook, currencyId, protocolFeeAmount), emit ProtocolFeeAccrued & DynamicFeeApplied"
    EmitZeroProtocolDelta --> [*]: "emit DynamicFeeApplied, return (selector, 0)"
```

### Atomic Fee Split & Zero Double-Charging
1. `clampedFeePips = clamp(rawFeePips, minFeePips, maxFeePips)`
2. `protocolFeePips = (clampedFeePips * protocolFeeShareBps) / 10_000` (with `protocolFeeShareBps <= MAX_PROTOCOL_SHARE_BPS = 5_000`)
3. `lpFeePips = clampedFeePips - protocolFeePips`
4. `beforeSwap` returns `lpFeePips | OVERRIDE_FEE_FLAG` (`0x400000`), so the Uniswap v4 pool charges **only** `lpFeePips` to the swapper for LPs.
5. `beforeSwap` packs `(signer, clampedFeePips, lpFeePips, protocolFeePips, active=1)` and `nonce` into EIP-1153 transient storage (`_TRANSIENT_META_SLOT_SEED`, `_TRANSIENT_NONCE_SLOT_SEED`, keyed by `poolIdRaw`).
6. `afterSwap` atomically consumes and zeros those transient slots, computes `protocolFeeAmount = FullMath.mulDiv(abs(unspecifiedDelta), protocolFeePips, 1_000_000)`, mints ERC-6909 claims to `address(this)` on `PoolManager`, and returns `SafeCast.toInt128(protocolFeeAmount)` as `hookDeltaUnspecified`. Fee rates split additively (`lpFeePips + protocolFeePips == clampedFeePips`) without charging the full `clampedFeePips` twice (`lpFeePips` applies in `Pool.swap` on the specified leg; `protocolFeePips` applies in `afterSwap` on the executed unspecified delta).
