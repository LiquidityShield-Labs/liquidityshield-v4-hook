# Reproducibility & Verification Guide — Paper V

> **Wealth Ergodicity Bounds and Entropic Volatility Drag: An Impossibility Theorem for Promised Cumulative Returns in Algorithmic Asset Management**

This directory provides a self-contained, zero-dependency verification suite enabling any independent referee to validate all theorem invariants, 80-digit `Decimal` / 256-bit multi-horizon drag tables, IEEE 754 (`$2^{-53}$ ULP`) outward-rounded enclosures, and SHA-256 cryptographic digests for **Paper V** across **7,281,940 certified events**.

---

## 1. Artifact Inventory

| File | Purpose |
| :--- | :--- |
| `paper5.tex` | Full LaTeX monograph with complete step-by-step proofs |
| `paper5.md` | Markdown/KaTeX monograph edition |
| `enclosures_paper5.json` | Certified `256`-bit outward-rounded IEEE 754 `[lo, hi]` interval corpus |
| `zenodo_metadata.json` | Open-science archival metadata descriptor |
| `verify/verify_paper5.py` | Zero-dependency Python 3 mathematical & cryptographic verifier |
| `integrity_hashes.sha256` | SHA-256 manifest covering all Paper V artifacts |

---

## 2. One-Command Independent Verification

Run from the repository root (Python 3.10+ standard library only):

```bash
python research/paper-5/verify/verify_paper5.py
```

The verifier validates:
1. **`HASH-P5-*`**: SHA-256 digests against `integrity_hashes.sha256`.
2. **`BRAND-P5`**: Strict purity scan ensuring zero commercial, brand, or proprietary identifiers.
3. **`CORPUS-P5`**: Exact event reconciliation (`6,495,498 + 549,155 + 237,287 = 7,281,940`).
4. **`IEEE-P5`**: Finite ordering (`lo < hi`) and $`2^{-53}`$ ULP enclosure tightness across all `35` certified intervals.
5. **`THM1-DERG`**: 80-digit `Decimal` verification of $`\mathcal{D}_{\text{erg}} = g_{\text{ens}} - g_{\text{time}} > 0`$.
6. **`THM1-JUMP`**: Jump-variance dominance ($`\sigma_{\text{jump}}^2 > \sigma_{\text{diff}}^2`$ across `7,169` jumps) and orthogonal quadratic-variation additivity.
7. **`THM2-HORIZ`**: Independent 80-digit recomputation of $`\Phi_1(\tau, \bar{c})`$, $`\Phi_{13/48}(\tau, \bar{c})`$, exact TradFi excess drag $`\frac{35}{26}\sigma_{\text{tot}}^2\tau`$, and impossibility margin $`\mathcal{M}(\tau, \bar{c})`$ across `1s`, `12s`, `1m`, `1h`, `1d`, `7d`, and `30d`.
8. **`THM2-CONV`**: Strict convexity minimum $`\tau_* \in (60\text{ s}, 3600\text{ s})`$ and `30d` divergence (`1.663%` 24/7 vs. `6.140%` TradFi).
9. **`SYNC-P5`**: Verbatim digit-for-digit presence of all `35` `[lo, hi]` intervals in both `paper5.md` and `paper5.tex`.

---

## 3. Standalone Checksum Verification

```bash
cd research/paper-5 && sha256sum -c integrity_hashes.sha256
```
