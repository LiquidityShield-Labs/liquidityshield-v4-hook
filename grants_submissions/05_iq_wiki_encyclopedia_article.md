# LiquidityShield (LiquidityShield Labs)

**LiquidityShield** is a non-custodial, cryptographically bounded dynamic fee protocol and quantitative market microstructure research initiative developed by **LiquidityShield Labs** (`Quantitative Mathematics & Market Microstructure Research Group`).[^1] Deployed on Ethereum Mainnet for Uniswap v4 pools (`LiquidityShieldV4Hook` at `0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4`), the architecture pairs sub-40-microsecond off-chain EIP-712 fee attestations with deterministic on-chain clamping and non-reverting swap liveness guarantees.[^2]

---

## Architecture & Safety Invariants

LiquidityShield separates off-chain microstructure inference from on-chain cryptographic verification and fee accounting:
1. **Swap-Only Permission Mask (`0x00C4`):** `LiquidityShieldV4Hook` enables only `beforeSwap`, `afterSwap`, and `afterSwapReturnDelta`, reverting on all liquidity addition, removal, and donation hooks (`INV-01`). Pool reserves remain exclusively inside the canonical Uniswap v4 `PoolManager`.[^2]
2. **EIP-712 Bounded Overrides (`INV-02`, `INV-04`):** `AdaptiveFeeHookVerifier` (`0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e`) validates a `384`-byte `DynamicFeeOverride` payload enforcing `chainId`, `poolId`, block/millisecond expiry, EIP-2 canonical low-`s` `secp256k1` signatures, and replay-resistant nonces before clamping fees within governance bounds (`[minFeePips, maxFeePips]`).[^2]
3. **Fail-Safe Liveness (`INV-05`):** Missing, expired, or invalid `hookData` never causes swap reverts; `beforeSwap` catches verification faults and falls back deterministically to `defaultPoolFeeBps`.[^2]

---

## Quantitative Research Series (`Papers I–V`)

LiquidityShield Labs publishes a five-part research series certified via 256-bit arithmetic and IEEE 754 $`2^{-53}`$ ULP directed outward-rounding interval bounds across `7,281,940` empirical events:[^1]

- **Paper I (Banach Contraction, $k < 1$):** Proves that Proposer-Builder Separation subordinates post-facto keeper rebalances behind arbitrageurs, while atomic `beforeSwap` attestations contract Arbitrum One L2 toxic basis by `99.638%` ($`k_{\mathrm{L2}} \in [0.003616337056431174, 0.003616337056813516]`$).[^3]
- **Paper II (Boundary Depletion & Onsager Dissipation):** Models concentrated tick-edge shockwaves and demonstrates an `81.96%` compression in the collapse exponent $`\alpha`$ (`0.9927 → 0.1791`) across `7,044,653` L1/L2 swaps.[^3]
- **Paper III (Formal Hook Security & Spectral Gap):** Verifies `INV-01`..`INV-05` across `348 / 348` Foundry suites (`32,768` stateful invariant calls, `0` reverts) and Slither `v0.11.6` (`0 High / 0 Medium`).[^3]
- **Paper IV (Causal Rupture Geometry & Self-Closure Impossibility):** Formalizes Čech $1$-cocycle holonomy ($`\Omega_H`$) and proves the Self-Closure Impossibility Theorem ($`\Theta_{\text{closure}} > 0`$), certifying `56.20%` dominance of the `HomotopyRupture` phase.[^4]
- **Paper V (Wealth Ergodicity Bounds & Volatility Drag):** Proves jump-variance dominance across `7,169` jumps (`59.54%` of quadratic variation) and quantifies discrete rebalancing drag (`1.663%` over 30 days in 24/7 digital markets vs. `6.140%` in discrete-session traditional markets).[^5]

---

## References
[^1]: LiquidityShield Labs Quantitative Research Portal: https://liquidityshield.io/research/ (Contact: `research@liquidityshield.io`).
[^2]: LiquidityShield v4 Hook Repository & Mainnet Contracts: https://github.com/LiquidityShield-Labs/liquidityshield-v4-hook.
[^3]: Papers I–III Archival Deposit, Zenodo DOI: [`10.5281/zenodo.24729226`](https://doi.org/10.5281/zenodo.24729226).
[^4]: Paper IV (*Causal Rupture Geometry, Homotopy Coherence Obstructions, and Quantized Information Flux*), Zenodo DOI: [`10.5281/zenodo.24789599`](https://doi.org/10.5281/zenodo.24789599).
[^5]: Paper V (*Wealth Ergodicity Bounds and Entropic Volatility Drag*), Zenodo DOI: [`10.5281/zenodo.24790595`](https://doi.org/10.5281/zenodo.24790595).
