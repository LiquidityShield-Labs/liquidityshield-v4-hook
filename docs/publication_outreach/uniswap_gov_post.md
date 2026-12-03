# Uniswap Governance Forum Post Draft: Non-Custodial Dynamic Fee Defense (`LiquidityShieldV4Hook`)

**Target Forum:** `gov.uniswap.org` — *Uniswap v4 Hooks / Research & Technical Discussion*  
**Archival DOI:** `10.5281/zenodo.24729226` ([https://doi.org/10.5281/zenodo.24729226](https://doi.org/10.5281/zenodo.24729226))  
**SSRN Preprints:** [Paper 1 (`7775082`)](https://papers.ssrn.com/sol3/papers.cfm?abstract_id=7775082) · [Paper 2 (`7775118`)](https://papers.ssrn.com/sol3/papers.cfm?abstract_id=7775118) · [Paper 3 (`7775158`)](https://papers.ssrn.com/sol3/papers.cfm?abstract_id=7775158)  
**Repository:** [https://github.com/LiquidityShield-Labs/liquidityshield-v4-hook](https://github.com/LiquidityShield-Labs/liquidityshield-v4-hook)

---

### Post Body

We are sharing the open-source verification suite, live Ethereum Mainnet deployment, and three formal research papers for **LiquidityShield v4**, a non-custodial, cryptographically bounded dynamic-fee defense hook for Uniswap v4 pools.

#### Mainnet Registry (Chain ID `1`, Deployment Block `26,523,286`)
- **`LiquidityShieldV4Hook` (`0x00C4`)**: [`0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4`](https://etherscan.io/address/0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4#code)
- **`AdaptiveFeeHookVerifier`**: [`0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e`](https://etherscan.io/address/0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e#code)
- **Canonical `PoolManager`**: `0x000000000004444c5dc75cB358380D2e3dE08A90`
- **Configured Mainnet Bounds**: `minFeePips = 100` (`1 bps`), `defaultPoolFeeBps = 500` (`5 bps`), `maxFeePips = 10_000` (`100 bps`), `protocolFeeShareBps = 1_500` (`15.00%`).

#### Five Hard Safety & Liveness Invariants (`INV-01`–`INV-05`)
1. **Zero LP Principal Custody (`INV-01`)**: All LP capital remains strictly inside `PoolManager`. The `0x00C4` mask enables only `beforeSwap`, `afterSwap`, and `afterSwapReturnDelta`; all liquidity and donation callbacks revert `HookNotImplemented()`.
2. **Hard Fee Ceilings (`INV-02`)**: All signed quotes are clamped on-chain to `[minFeePips, maxFeePips] <= MAX_FEE_PIPS (1_000_000)`.
3. **Zero Double-Charge Split (`INV-03`)**: `beforeSwap` charges LPs only `lpFeePips = clampedFeePips - protocolFeePips`, while `afterSwap` accrues `protocolFeePips` via ERC-6909 claims.
4. **Replay & Malleability Protection (`INV-04`)**: Enforces `chainId`, `pool`, `poolId`, `validUntilBlock`, `validUntilTimestampMs`, unordered `usedNonces`, `minValidNonce`, and EIP-2 low-`s`.
5. **Non-Reverting Liveness (`INV-05`)**: Empty, malformed (`!= 384` bytes), or expired `hookData` never reverts user swaps—falling back cleanly to `defaultPoolFeeBps` via `DefensiveFeeFallbackTriggered`.

#### Empirical & Formal Verification Summary
- **`7,044,653` Real-World Swaps Verified** under IEEE 754 outward-rounding intervals ($`2^{-53}`$ ULP, `0` `ZeroAllocGuard` violations): `6,495,498` Ethereum Mainnet L1 swaps (Jan–May 2026) + `549,155` Arbitrum One L2 stress swaps (`185.96 hours`, `$39,110.52` pre-impact LVR prevented, `$186,190.88` post-impact fee capture).
- **`348 / 348` Verification Suites** (`32,768` stateful Foundry invariant calls, `0` reverts; Slither `v0.11.6` `0 High / 0 Medium`).
- **One-Command Audit**: `python benchmarks/verify/verify_enclosures.py` (`27/27 PASS`).
