# Security Policy

## Scope & Deployed Mainnet Contracts (Ethereum Mainnet — Chain ID `1`)

| Contract | Address | Verification |
| :--- | :--- | :--- |
| **`LiquidityShieldV4Hook`** (`0x00C4`) | [`0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4`](https://etherscan.io/address/0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4#code) | Etherscan & Sourcify Exact Match |
| **`AdaptiveFeeHookVerifier`** | [`0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e`](https://etherscan.io/address/0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e#code) | Etherscan & Sourcify Exact Match |
| **`Uniswap v4 PoolManager`** | `0x000000000004444c5dc75cB358380D2e3dE08A90` | Canonical Uniswap v4 Core |

## Trust Boundaries & Key Separation

1. **Zero LP Custody (`PoolManager` Isolation)**:
   - LP principal and swapper funds remain strictly inside Uniswap v4 `PoolManager` (`0x000000000004444c5dc75cB358380D2e3dE08A90`).
   - `LiquidityShieldV4Hook` implements only `beforeSwap`, `afterSwap`, and `afterSwapReturnDelta` (`0x00C4` bitmask). All liquidity and donation callbacks (`beforeInitialize`, `afterInitialize`, `beforeAddLiquidity`, `afterAddLiquidity`, `beforeRemoveLiquidity`, `afterRemoveLiquidity`, `beforeDonate`, `afterDonate`) revert with `HookNotImplemented()`.
   - Protocol fee shares accrue exclusively on executed `unspecified` swap deltas in `afterSwap` via ERC-6909 `poolManager.mint(...)` and are claimed via `claimProtocolFees` using an EIP-1153 transient lock (`_UNLOCK_AUTHORIZED_SLOT`) inside `unlockCallback`.

2. **Privilege Separation (`Cold Owner` vs. `Isolated Signer`)**:
   - **Cold Owner & Fee Recipient (Ledger)**: `0x70e0939CF2bCDF5229aAe5fa882b0789BA550122` — sole authority for governance bounds (`setMinFeePips`, `setDefaultPoolFeeBps`, `setMaxFeePips`, `setProtocolFeeConfig`), signer/caller authorization (`setAuthorizedSigner`, `setAuthorizedCaller`, `setMinValidNonce`), and protocol fee claims.
   - **Isolated EIP-712 Operational Signer**: `0x09afeE0560a6E0A60EA1f19AD3FbCFE470602336` — zero admin, governance, or fund-sweep privileges. Can only sign short-lived `DynamicFeeOverride` attestations bounded on-chain by `[minFeePips, maxFeePips]`.

3. **Immutable On-Chain Safety Bounds**:
   - `MAX_FEE_PIPS = 1_000_000` (`100%`; Mainnet configured bounds `[minFeePips = 100, defaultPoolFeeBps = 500, maxFeePips = 10_000]` = `[1 bps, 5 bps, 100 bps]`).
   - `MAX_PROTOCOL_SHARE_BPS = 5_000` (`50.00%` hard ceiling; Mainnet configured `protocolFeeShareBps = 1_500` = `15.00%`).
   - `CANONICAL_HOOK_DATA_LENGTH = 384` bytes.
   - Non-reverting `beforeSwap` boundary: invalid, malformed, expired, or replayed `hookData` emits `DefensiveFeeFallbackTriggered(poolId, defaultPoolFeeBps)` without reverting user swaps.

## Static & Automated Audit Posture

- **Static Analysis (`Slither v0.11.6`)**: `0 High` and `0 Medium` findings across `LiquidityShieldV4Hook.sol` and `AdaptiveFeeHookVerifier.sol` (disposition in [`docs/SECURITY_MODEL.md`](docs/SECURITY_MODEL.md); contract source digests in [`benchmarks/integrity_hashes.sha256`](benchmarks/integrity_hashes.sha256)).
- **Automated Verification**: Public standalone Foundry suite in `contracts/test/` (`15` suites: `5` stateful invariants × `256` runs = `32,768` calls with `0` reverts, `6` stateless fuzz suites × `1,000` runs = `6,000` runs, and `4` deterministic unit suites) within `348 / 348` total cross-stack verification suites (`123` Solidity/Foundry/FFI + `225` off-chain Rust engine suites), verified alongside deterministic SHA-256 and IEEE 754 enclosure checks via `python benchmarks/verify/verify_enclosures.py` (`41/41 PASS`) and `.github/workflows/ci.yml`.
- **Ownership Rotation Hygiene**: When rotating `owner`, execute `transferOwnership(newOwner)` on both contracts, explicitly revoke `verifier.setAuthorizedCaller(previousOwner, false)`, and update `hook.setProtocolFeeConfig(newRecipient, shareBps)`.

## Out of Scope

- Third-party upstream Uniswap v4 Core (`lib/v4-core`) or OpenZeppelin (`lib/openzeppelin-contracts`) contracts.
- Off-chain proprietary infrastructure, RPC node operations, or denial-of-service against public endpoints.
- Theoretical vulnerabilities without a reproducible proof-of-concept or concrete impact on on-chain invariants.

## Responsible Disclosure

Security researchers who identify a potential vulnerability in `LiquidityShieldV4Hook`, `AdaptiveFeeHookVerifier`, or our verification tooling are asked to report it confidentially to:

- **Email**: `research@liquidityshield.io`
- **Website**: [https://liquidityshield.io](https://liquidityshield.io)

Please include a clear technical description, affected contract/function, reproduction steps (Foundry PoC preferred), and impact assessment. Do not publicly disclose vulnerabilities or test against Mainnet state prior to coordinated remediation.
