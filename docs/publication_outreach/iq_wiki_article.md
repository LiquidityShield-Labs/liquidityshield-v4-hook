# IQ.wiki Article Draft: LiquidityShield v4

**Title:** LiquidityShield v4  
**Category:** DeFi / Decentralized Exchanges / Uniswap v4 Hooks  
**Official Website:** [https://liquidityshield.io](https://liquidityshield.io)  
**GitHub Repository:** [https://github.com/LiquidityShield-Labs/liquidityshield-v4-hook](https://github.com/LiquidityShield-Labs/liquidityshield-v4-hook)  
**Zenodo Archival DOI:** `10.5281/zenodo.24729226` ([https://doi.org/10.5281/zenodo.24729226](https://doi.org/10.5281/zenodo.24729226))  
**SSRN Preprints:** [Paper 1 (`7775082`)](https://papers.ssrn.com/sol3/papers.cfm?abstract_id=7775082) · [Paper 2 (`7775118`)](https://papers.ssrn.com/sol3/papers.cfm?abstract_id=7775118) · [Paper 3 (`7775158`)](https://papers.ssrn.com/sol3/papers.cfm?abstract_id=7775158)

---

## Overview
**LiquidityShield v4** is a non-custodial, cryptographically bounded dynamic-fee liquidity defense layer built for **Uniswap v4** on Ethereum Mainnet (`Chain ID: 1`). Designed by **LiquidityShield Labs**, the protocol mitigates **Loss-Versus-Rebalancing (LVR)** and toxic adverse selection by pairing an isolated sub-40-microsecond off-chain execution oracle with deterministic on-chain EIP-712 verification and fee clamping.

## Deployed Ethereum Mainnet Architecture
Deployed at Ethereum Mainnet block `26,523,286`, the system separates off-chain inference from on-chain custody and enforcement:
- **`LiquidityShieldV4Hook` (`0x00C4`)**: `0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4`
- **`AdaptiveFeeHookVerifier`**: `0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e`
- **`Uniswap v4 PoolManager`**: `0x000000000004444c5dc75cB358380D2e3dE08A90`

Liquidity remains strictly inside the canonical Uniswap v4 `PoolManager`. The hook implements only `beforeSwap`, `afterSwap`, and `afterSwapReturnDelta` (`0x00C4`), reverting on all liquidity and donation callbacks. If `hookData` is empty, malformed (`!= 384` bytes), expired, or replayed, `beforeSwap` never reverts—falling back deterministically to `defaultPoolFeeBps` (`5 bps` on Mainnet).

## Quantitative Research & Formal Verification
LiquidityShield Labs published three formal research manuscripts archived under Zenodo DOI `10.5281/zenodo.24729226`, validated via IEEE 754 directed outward-rounding interval arithmetic (`0` dynamic memory allocations) across `7,044,653` real-world swaps (`6,495,498` Ethereum Mainnet L1 swaps from Jan–May 2026 and `549,155` Arbitrum One L2 stress-audit swaps over `185.96 hours`). Smart-contract invariants (`INV-01`–`INV-05`) are verified across `348 / 348` audit suites (`32,768` stateful Foundry invariant calls with `0` reverts) and Slither `v0.11.6` (`0 High / 0 Medium` findings).
