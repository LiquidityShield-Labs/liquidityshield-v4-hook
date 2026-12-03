# Reproducibility & Verification Guide — Paper IV

> **Causal Rupture Geometry, Homotopy Coherence Obstructions, and Quantized Information Flux on Multi-Scale Discrete Spaces**

This directory provides a self-contained, zero-dependency verification suite enabling any independent referee to validate all theorem invariants, IEEE 754 (`$2^{-53}$ ULP`) directed outward-rounded interval bounds, and SHA-256 cryptographic digests for **Paper IV** across **7,281,940 certified events** (`6,495,498` Layer-1 swaps + `549,155` Layer-2 swaps + `237,287` continuous 7-day cross-stratum stream observations).

---

## 1. Artifact Inventory

| File | Purpose |
| :--- | :--- |
| `paper4.tex` | Full LaTeX monograph with complete step-by-step proofs |
| `paper4.md` | Markdown/KaTeX monograph edition |
| `enclosures_paper4.json` | Certified `256`-bit outward-rounded IEEE 754 `[lo, hi]` interval corpus |
| `zenodo_metadata.json` | Open-science archival metadata descriptor |
| `verify/verify_paper4.py` | Zero-dependency Python 3 mathematical & cryptographic verifier |
| `integrity_hashes.sha256` | SHA-256 manifest covering all Paper IV artifacts |

---

## 2. One-Command Independent Verification

Run from the repository root (Python 3.10+ standard library only):

```bash
python research/paper-4/verify/verify_paper4.py
```

The verifier validates:
1. **`HASH-P4-*`**: SHA-256 digests against `integrity_hashes.sha256`.
2. **`BRAND-P4`**: Strict purity scan ensuring zero commercial, brand, or proprietary identifiers.
3. **`CORPUS-P4`**: Exact event reconciliation (`6,495,498 + 549,155 + 237,287 = 7,281,940`).
4. **`IEEE-P4`**: Finite ordering (`lo < hi`) and $`2^{-53}`$ ULP enclosure tightness across all `20` certified intervals.
5. **`LEMMA1-P4`**: Causal lag ($`\Delta t_{\text{mean}}`$, $`\Delta t_{\max}`$) and discrete block cadence ($`\Delta B_{\text{mean}}`$) positivity.
6. **`THM1-P4`**: Independent exact-rational / 80-digit `Decimal` Čech $1$-cocycle holonomy check ($`\Omega_H = 0`$ on contractible loops vs. $`\Omega_H > 0`$ under asynchronous torsion) and empirical $`\mathfrak{R}`$ / $`\Omega_H`$ bounds.
7. **`THM2-P4`**: Self-Closure Impossibility ($`\Theta_{\text{closure}} > 0`$) across $`\mathcal{S}_{7\text{d}}`$, $`\mathcal{L}_1`$, and $`\mathcal{L}_2`$.
8. **`THM3-P4`**: Quantized information flux phase separation (`HomotopyRupture` at `56.20%` dominance).
9. **`SYNC-P4`**: Verbatim digit-for-digit presence of all `20` `[lo, hi]` intervals in both `paper4.md` and `paper4.tex`.

---

## 3. Standalone Checksum Verification

```bash
cd research/paper-4 && sha256sum -c integrity_hashes.sha256
```
