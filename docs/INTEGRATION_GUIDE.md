# Integration Guide: Active LP Vaults, Market Makers & Routers

This manual specifies how to integrate Uniswap v4 pools, routers, and automated LP vaults with the live Ethereum Mainnet **LiquidityShield v4** contracts.

---

## 1. Canonical Mainnet Addresses (Chain ID `1`)

| Component | Address | Notes |
| :--- | :--- | :--- |
| **`Uniswap v4 PoolManager`** | `0x000000000004444c5dc75cB358380D2e3dE08A90` | Canonical Uniswap v4 Core singleton |
| **`LiquidityShieldV4Hook`** | `0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4` | Permission mask `0x00C4` (`beforeSwap`, `afterSwap`, `afterSwapReturnDelta`) |
| **`AdaptiveFeeHookVerifier`** | `0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e` | EIP-712 `verifyingContract` |

---

## 2. Pool Initialization

To attach LiquidityShield v4 to a Uniswap v4 pool, initialize the `PoolKey` with `LPFeeLibrary.DYNAMIC_FEE_FLAG` (`0x800000`) and the Mainnet hook address:

```solidity
import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";

PoolKey memory key = PoolKey({
    currency0: Currency.wrap(token0), // sorted: token0 < token1
    currency1: Currency.wrap(token1),
    fee: LPFeeLibrary.DYNAMIC_FEE_FLAG, // 0x800000
    tickSpacing: 10,                    // e.g. 10 for 5 bps tier
    hooks: IHooks(0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4)
});

poolManager.initialize(key, initialSqrtPriceX96);
```

> **Note:** `LiquidityShieldV4Hook` does **not** restrict pool initialization or liquidity modification (`beforeInitialize`, `beforeAddLiquidity`, and `beforeRemoveLiquidity` are disabled in the `0x00C4` permission mask). Static-fee pools (`!key.fee.isDynamicFee()`) pointing to the hook safely bypass dynamic fee overrides and return `0`.

---

## 3. Constructing Canonical `hookData` (`384` Bytes)

When routing swaps with a signed attestation from the off-chain LiquidityShield attestor (`0x09afeE0560a6E0A60EA1f19AD3FbCFE470602336`), pass the exact **384-byte** ABI-encoded tuple `(DynamicFeeOverride, bytes)` as `hookData`:

### Solidity Encoding
```solidity
import {IAdaptiveFeeHookVerifier} from "../contracts/src/interfaces/IAdaptiveFeeHookVerifier.sol";

bytes memory hookData = abi.encode(
    IAdaptiveFeeHookVerifier.DynamicFeeOverride({
        chainId: block.chainid,
        pool: 0x000000000004444c5dc75cB358380D2e3dE08A90, // PoolManager
        poolId: PoolId.unwrap(key.toId()),
        feePips: feePips,                   // 1e-6 units (e.g., 500 = 5 bps, 10_000 = 100 bps)
        validUntilBlock: validUntilBlock,
        validUntilTimestampMs: validUntilTimestampMs,
        nonce: nonce                        // Unique non-zero uint64 >= minValidNonce[poolId]
    }),
    signature65                             // 65-byte EIP-712 signature (r || s || v)
);
```

### TypeScript (`viem`) Encoding
```ts
import { encodeAbiParameters } from "viem";

const hookData = encodeAbiParameters(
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
// Assert hookData.length === 2 + 384 * 2 (384 bytes)
```

### Calm Fallback Behavior (`hookData = "0x"`)
- If a router or aggregator submits a swap with empty `hookData` (`0x`), or if an attestation has expired (`block.number > validUntilBlock` or `block.timestamp * 1000 > validUntilTimestampMs`), `LiquidityShieldV4Hook.beforeSwap` **never reverts**.
- Instead, it emits `DefensiveFeeFallbackTriggered(poolId, defaultPoolFeeBps)` and charges `defaultPoolFeeBps` (`500` pips = `5 bps` on Ethereum Mainnet), returning `100%` of the baseline fee to LPs with `0` protocol fee delta in `afterSwap`.

---

## 4. Event Indexing Specification

Indexers, LP vaults, and analytics pipelines should subscribe to the following canonical events:

| Contract | Event | Key Indexed Fields & Meaning |
| :--- | :--- | :--- |
| `LiquidityShieldV4Hook` | `DynamicFeeApplied(bytes32 indexed poolId, address indexed pool, uint24 totalFeePips, uint24 lpFeePips, uint24 protocolFeePips, uint64 nonce, address indexed signer)` | Emitted in `afterSwap` when a signed override was applied; confirms exact LP vs. protocol fee split. |
| `LiquidityShieldV4Hook` | `DefensiveFeeFallbackTriggered(bytes32 indexed poolId, uint24 fallbackFeePips)` | Emitted in `beforeSwap` whenever `hookData` is empty, malformed (`!= 384` bytes), expired, replayed, or invalid. |
| `LiquidityShieldV4Hook` | `ProtocolFeeAccrued(bytes32 indexed poolId, address indexed currency, address indexed recipient, uint256 amount)` | Emitted in `afterSwap` when `protocolFeeAmount > 0` is minted as ERC-6909 claims on `PoolManager`. |
| `LiquidityShieldV4Hook` | `ProtocolFeesClaimed(address indexed recipient, address indexed currency, uint256 amount)` | Emitted when `claimProtocolFees` burns ERC-6909 claims and transfers underlying tokens to `protocolFeeRecipient`. |
| `AdaptiveFeeHookVerifier` | `DynamicFeeOverrideVerified(address indexed pool, address indexed signer, uint24 feePips, uint64 nonce, bytes32 digest)` | Emitted upon valid signature verification and nonce consumption. |

---

## 5. Production Operational Checklist

- [ ] **Pool Configuration**: Verify `key.fee == 0x800000` (`DYNAMIC_FEE_FLAG`) and `key.hooks == 0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4`.
- [ ] **Payload Length Check**: Confirm router `hookData` is exactly `384` bytes when attaching an attestation, or `0` bytes for calm fallback.
- [ ] **Dedicated Private RPC / IPC**: Connect partner attestor ingestion to a dedicated private node (`wss://` / `https://` or co-located `Reth`/`Erigon` IPC) to eliminate public RPC rate-limit gaps (upgrading capture from `95.68%` to `100%` continuous uptime).
- [ ] **On-Chain Telemetry Verification**: Verify `VerifyDeployment.s.sol` checks pass against Ethereum Mainnet RPC before enabling institutional LP vault allocations.
