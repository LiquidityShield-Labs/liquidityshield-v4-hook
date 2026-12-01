# LiquidityShield Quantitative Research

> **Empirical Market Microstructure, LVR Mitigation & Non-Custodial Hook Invariants**

This directory serves as the publication hub for **LiquidityShield Labs'** quantitative research series on discrete-time AMM execution, toxic adverse selection, and cryptographically bounded Uniswap v4 hooks.

---

## Empirical & Reproducibility Standards

1. **Cryptographic Dataset Binding**: All empirical claims, stress-test benchmarks, and static analysis summaries are anchored to deterministic SHA-256 digests in [`benchmarks/integrity_hashes.sha256`](../benchmarks/integrity_hashes.sha256).
2. **Production Alignment**: Theoretical bounds and invariants correspond directly to the live Ethereum Mainnet contracts (`LiquidityShieldV4Hook` at `0x2aceC20899F7C7a75d4a9950912B41c5Fb3640c4` and `AdaptiveFeeHookVerifier` at `0x10FaEd56CB65f126932E8daEBC6Af459a0C9708e`).
3. **Public Scope**: This repository publishes formal specifications, empirical telemetry summaries, and on-chain verification suites without exposing proprietary off-chain pricing models or internal engine source code.

---

## Publication Index

| # | Manuscript | Focus Area | Status |
| :---: | :--- | :--- | :--- |
| **01** | [Execution-Layer Latency Asymmetry: Why Off-Chain Vault Rebalancing Fails Without Pre-Swap Dynamic Fee Gating](01_latency_asymmetry_vault_gating.md) | Block-time latency asymmetry & dynamic fee gating | `Scheduled for Publication` |
| **02** | [Critical Boundary Depletion & Tick-Edge Fragility in Concentrated Liquidity Market Makers](02_tick_edge_boundary_depletion.md) | Concentrated liquidity tick-edge depletion & toxic flow | `Scheduled for Publication` |
| **03** | [Formal Safety Invariants for Non-Custodial, Cryptographically Bounded Uniswap v4 Hooks](03_non_custodial_hook_invariants.md) | Zero-custody invariants, EIP-712 bounding & liveness | `Scheduled for Publication` |
