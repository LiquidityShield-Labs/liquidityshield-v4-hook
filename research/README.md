# LiquidityShield Quantitative Research

> **Empirical Market Microstructure, LVR Mitigation & Non-Custodial Hook Invariants**

This directory serves as the publication hub for **LiquidityShield Labs'** quantitative research series on discrete-time AMM execution, concentrated-liquidity boundary depletion, and cryptographically bounded Uniswap v4 hooks.

---

## Empirical & Reproducibility Standards

1. **Computer-Assisted Interval Verification**: All empirical metrics are computed via IEEE 754 directed outward-rounding interval arithmetic (`[lo, hi]` enclosures at `2⁻⁵³` machine precision) with `0` dynamic memory allocations (`0 ZeroAllocGuard violations`) across `7,044,653` verified real-world state transitions (`6,495,498` Ethereum Mainnet L1 swaps + `549,155` Arbitrum One L2 stress-audit swaps).
2. **Cryptographic Dataset Binding & Archival DOI**: Every benchmark summary, research manuscript, and immutable contract source is anchored to deterministic SHA-256 digests in [`benchmarks/integrity_hashes.sha256`](../benchmarks/integrity_hashes.sha256), archived under Zenodo DOI [`10.5281/zenodo.24729226`](https://doi.org/10.5281/zenodo.24729226), and verified programmatically via `python benchmarks/verify/verify_enclosures.py`.
3. **Production Alignment**: Theoretical bounds and formal invariants correspond directly to the live Ethereum Mainnet contracts (`LiquidityShieldV4Hook` at `0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4` and `AdaptiveFeeHookVerifier` at `0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e`), verified across `348 / 348` audit suites (`32,768` stateful property-based Foundry invariant calls, `0` reverts).
4. **Black-Box Oracle Boundary**: This repository publishes formal mathematical proofs, `[lo, hi]` empirical bounds, and on-chain verification suites without exposing proprietary off-chain pricing kernels or internal oracle source code.

---

## Publication Index

| # | Manuscript | Focus Area | Status |
| :---: | :--- | :--- | :---: |
| **01** | [Sub-Block Execution Latency, Continuous-Time CEX-DEX Divergence, and Banach Contraction (k < 1) via Atomic `beforeSwap` Attestations](paper1_execution_latency_and_contraction.md) | Block-time latency asymmetry, adjoint MEV bounds & `k < 1` contraction | `Published (Verified)` |
| **02** | [Non-Linear Continuum Mechanics of Concentrated Liquidity, Tick-Edge Manifold Collapse (ν_c, α), and Onsager Anomalous Dissipation Regularization (β_c)](paper2_boundary_depletion_and_onsager_dissipation.md) | Tick-edge depletion (`ν_c`, `α`), Onsager LVR dissipation & `β_c` regularization | `Published (Verified)` |
| **03** | [Formal Security Invariants, Spectral Security Gap (δ > 0), Bounded Dynamic Fee Envelopes, and Non-Custodial Liveness Guarantees for Institutional Uniswap v4 Hooks](paper3_formal_hook_security_and_invariants.md) | Zero-custody invariants (`INV-01`..`INV-05`), spectral gap `δ > 0` & Foundry proofs | `Published (Verified)` |
