# LiquidityShield Quantitative Research

> **Empirical Market Microstructure, LVR Mitigation & Non-Custodial Hook Invariants**

This directory serves as the publication hub for **LiquidityShield Labs'** quantitative research series on discrete-time AMM execution, concentrated-liquidity boundary depletion, and cryptographically bounded Uniswap v4 hooks.

---

## Empirical & Reproducibility Standards

1. **Computer-Assisted Interval Verification**: All empirical metrics are computed via IEEE 754 directed outward-rounding interval arithmetic (`[lo, hi]` enclosures at $`2^{-53}`$ machine precision) with `0` dynamic memory allocations (`0 ZeroAllocGuard violations`) across `7,044,653` verified real-world state transitions (`6,495,498` Ethereum Mainnet L1 swaps + `549,155` Arbitrum One L2 stress-audit swaps).
2. **Cryptographic Dataset Binding & Archival DOI**: Every benchmark summary, research manuscript, and immutable contract source is anchored to deterministic SHA-256 digests in [`benchmarks/integrity_hashes.sha256`](../benchmarks/integrity_hashes.sha256), archived under Zenodo DOI [`10.5281/zenodo.24729226`](https://doi.org/10.5281/zenodo.24729226), and verified programmatically via `python benchmarks/verify/verify_enclosures.py`.
3. **Production Alignment**: Theoretical bounds and formal invariants correspond directly to the live Ethereum Mainnet contracts (`LiquidityShieldV4Hook` at `0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4` and `AdaptiveFeeHookVerifier` at `0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e`), verified across `348 / 348` cross-stack verification suites (`13` standalone public Foundry suites in `contracts/test/`, `32,768` stateful invariant calls, `0` reverts).
4. **Black-Box Oracle Boundary**: This repository publishes formal mathematical proofs, `[lo, hi]` empirical bounds, and on-chain verification suites without exposing proprietary off-chain pricing kernels or internal oracle source code.

---

## Publication Index

| # | Manuscript | Focus Area | Status |
| :---: | :--- | :--- | :---: |
| **01** | [Sub-Block Execution Latency, Continuous-Time CEX-DEX Divergence, and Banach Contraction (k < 1) via Atomic `beforeSwap` Attestations](paper1_execution_latency_and_contraction.md) | Block-time latency asymmetry, adjoint MEV bounds & $k < 1$ contraction | `Published (Verified)` |
| **02** | [Non-Linear Continuum Mechanics of Concentrated Liquidity, Tick-Edge Manifold Collapse (ν_c, α), and Onsager Anomalous Dissipation Regularization (β_c)](paper2_boundary_depletion_and_onsager_dissipation.md) | Tick-edge depletion ($`\nu_c`$, $`\alpha`$), Onsager LVR dissipation & $`\beta_c`$ regularization | `Published (Verified)` |
| **03** | [Formal Security Invariants, Spectral Security Gap (δ > 0), Bounded Dynamic Fee Envelopes, and Non-Custodial Liveness Guarantees for Institutional Uniswap v4 Hooks](paper3_formal_hook_security_and_invariants.md) | Zero-custody invariants (`INV-01`..`INV-05`), spectral gap $`\delta > 0`$ & Foundry proofs | `Published (Verified)` |
| **04** | [Causal Rupture Geometry, Homotopy Coherence Obstructions, and Quantized Information Flux on Multi-Scale Discrete Spaces](paper-4/paper4.md) | Čech holonomy ($`\Omega_H`$), Self-Closure Impossibility ($`\Theta_{\mathrm{closure}}`$) & $`\kappa_{\mathrm{info}}`$ phase transition | `Published (DOI: 10.5281/zenodo.24789599)` |
| **05** | [Wealth Ergodicity Bounds and Entropic Volatility Drag: An Impossibility Theorem for Promised Cumulative Returns in Algorithmic Asset Management](paper-5/paper5.md) | Pathwise ergodicity deficit ($`\mathcal{D}_{\mathrm{erg}}`$), jump-variance dominance & discrete rebalancing drag $`\Phi(\tau, c)`$ | `Published (DOI: 10.5281/zenodo.24790595)` |

---

## Independent Verification & Reproducibility (`Papers I–V`)

Every monograph in this series is paired with zero-dependency Python 3 verification scripts and SHA-256 integrity manifests so external referees can independently verify every theorem bound and `[lo, hi]` enclosure:

```bash
# Papers I–III (7,044,653 L1+L2 swaps & SHA-256 manifest)
python benchmarks/verify/verify_enclosures.py

# Paper IV (7,281,940 events: Čech holonomy, Self-Closure Impossibility & κ_info phase)
python research/paper-4/verify/verify_paper4.py

# Paper V (7,281,940 events: D_erg, jump-variance dominance & 1s–30d rebalancing drag)
python research/paper-5/verify/verify_paper5.py
```

See [Paper IV Reproducibility Guide](paper-4/REPRODUCIBILITY.md) and [Paper V Reproducibility Guide](paper-5/REPRODUCIBILITY.md) for standalone SHA-256 checksum instructions (`sha256sum -c`).
