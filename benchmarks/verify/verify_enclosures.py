#!/usr/bin/env python3
"""Programmatic SHA-256 integrity and IEEE 754 interval enclosure verifier.

Zero external dependencies (Python standard library only). Verifies:
1. Canonical SHA-256 digests in benchmarks/integrity_hashes.sha256.
2. Exact upstream oracle provenance digests in L1/L2 summary JSONs.
3. IEEE 754 interval ordering (lo <= hi, finite) for every enclosure.
4. Mathematical bounds: k < 1, nu_c > 0, 0 < alpha < 1, beta_c > 0, delta > 0,
   fee ceilings, governance lattice, and zero_alloc_violations == 0.
5. Dataset & hygiene invariants across L1 (6,495,498) and L2 (549,155) regimes.
"""

from __future__ import annotations

import hashlib
import json
import math
import sys
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[2]
BENCHMARKS_DIR = REPO_ROOT / "benchmarks"
HASHES_PATH = BENCHMARKS_DIR / "integrity_hashes.sha256"

EXPECTED_UPSTREAM_L1_HASHES = {
    "paper1_l1_empirics.json": "04c14f4f7f7048c4786eecd6b9f1a15ced02785b6e02337f16e02486e5a6f9fb",
    "paper2_l1_empirics.json": "eef52eaa82ac834da789fbfca0e79f5c8cc86d1361485399929be4fcbc976276",
    "paper3_l1_empirics.json": "488114c71d3f75ddb1c57668115db3cde464435e50c70ab7b90e294ad31286fe",
}

EXPECTED_UPSTREAM_L2_HASHES = {
    "paper1_empirics.json": "e44b4b20007bb5580c34755c2f18c4db1e84e2e025739914e771c7ee90224ac8",
    "paper2_empirics.json": "14463707c5a4530703d38f4687744904dbb0686b4a75e5b90758dbb6ef9d3210",
    "paper3_empirics.json": "36ee9be8e83cf4e977f67e7c3601ba2be4b77afa7eeb1257c06122b45d43d581",
}


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def collect_intervals(obj: Any, prefix: str = "") -> list[tuple[str, float, float]]:
    found: list[tuple[str, float, float]] = []
    if isinstance(obj, dict):
        if set(obj.keys()) == {"lo", "hi"}:
            lo = float(obj["lo"])
            hi = float(obj["hi"])
            found.append((prefix, lo, hi))
        else:
            for k, v in obj.items():
                child = f"{prefix}.{k}" if prefix else k
                found.extend(collect_intervals(v, child))
    elif isinstance(obj, list):
        for idx, item in enumerate(obj):
            found.extend(collect_intervals(item, f"{prefix}[{idx}]"))
    return found


def record(results: list[tuple[str, str, str, bool]], check_id: str, domain: str, desc: str, ok: bool) -> None:
    results.append((check_id, domain, desc, ok))


def main() -> int:
    results: list[tuple[str, str, str, bool]] = []

    # 1. Verify integrity_hashes.sha256 entries
    if not HASHES_PATH.is_file():
        record(results, "HASH-00", "Manifest", "benchmarks/integrity_hashes.sha256 exists", False)
    else:
        lines = [ln.strip() for ln in HASHES_PATH.read_text(encoding="utf-8").splitlines() if ln.strip()]
        record(results, "HASH-00", "Manifest", f"Tracked artifact count ({len(lines)} >= 8)", len(lines) >= 8)
        for idx, line in enumerate(lines, start=1):
            parts = line.split()
            if len(parts) != 2:
                record(results, f"HASH-{idx:02d}", "Manifest", f"Malformed manifest line {idx}", False)
                continue
            expected_hex, rel_path = parts[0].lower(), parts[1]
            target = REPO_ROOT / rel_path
            if not target.is_file():
                record(results, f"HASH-{idx:02d}", "SHA-256", f"{rel_path} exists", False)
                continue
            actual_hex = sha256_file(target)
            record(
                results,
                f"HASH-{idx:02d}",
                "SHA-256",
                f"{rel_path} ({actual_hex[:12]}...)",
                actual_hex == expected_hex,
            )

    # 2. Verify clean benchmark JSON inventory
    json_names = {p.name for p in BENCHMARKS_DIR.glob("*.json")}
    expected_jsons = {"l1_long_horizon_summary.json", "l2_185_96h_stress_summary.json"}
    record(
        results,
        "INVENT-01",
        "Hygiene",
        f"Benchmark JSON inventory == {sorted(expected_jsons)}",
        json_names == expected_jsons,
    )

    l1 = json.loads((BENCHMARKS_DIR / "l1_long_horizon_summary.json").read_text(encoding="utf-8"))
    l2 = json.loads((BENCHMARKS_DIR / "l2_185_96h_stress_summary.json").read_text(encoding="utf-8"))

    # 3. Upstream oracle provenance digests
    record(
        results,
        "PROV-L1",
        "Provenance",
        "L1 upstream oracle SHA-256 bindings match",
        l1.get("upstream_oracle_sha256") == EXPECTED_UPSTREAM_L1_HASHES,
    )
    record(
        results,
        "PROV-L2",
        "Provenance",
        "L2 upstream oracle SHA-256 bindings match",
        l2.get("upstream_oracle_sha256") == EXPECTED_UPSTREAM_L2_HASHES,
    )

    # 4. Recursive IEEE 754 interval validity (finite and lo <= hi)
    for label, payload in [("L1", l1), ("L2", l2)]:
        intervals = collect_intervals(payload["ieee754_enclosures"])
        all_valid = bool(intervals) and all(
            math.isfinite(lo) and math.isfinite(hi) and lo <= hi for _, lo, hi in intervals
        )
        record(
            results,
            f"IEEE-{label}",
            "Interval",
            f"{label} all {len(intervals)} enclosures finite & lo <= hi",
            all_valid,
        )

    # 5. Mathematical bounds & ZeroAllocGuard invariants
    l1_enc = l1["ieee754_enclosures"]
    l2_enc = l2["ieee754_enclosures"]

    record(
        results,
        "ZALLOC-01",
        "Memory",
        "ZeroAllocGuard violations == 0 (L1 & L2)",
        l1_enc["zero_alloc_violations"] == 0 and l2_enc["zero_alloc_violations"] == 0,
    )

    k1 = l1_enc["paper1"]["contraction_factor_k"]
    k2 = l2_enc["paper1"]["contraction_factor_k"]
    record(
        results,
        "MATH-K1",
        "Paper 1",
        f"L1 contraction k in [0, 1): [{k1['lo']:.6f}, {k1['hi']:.6f}]",
        0.0 <= k1["lo"] <= k1["hi"] < 1.0,
    )
    record(
        results,
        "MATH-K2",
        "Paper 1",
        f"L2 contraction k in [0, 1): [{k2['lo']:.6f}, {k2['hi']:.6f}]",
        0.0 <= k2["lo"] <= k2["hi"] < 1.0,
    )

    nu1 = l1_enc["paper2"]["critical_boundary_depletion_nu_c"]
    nu2 = l2_enc["paper2"]["critical_boundary_depletion_nu_c"]
    a1 = l1_enc["paper2"]["power_law_exponent_alpha"]
    a2 = l2_enc["paper2"]["power_law_exponent_alpha"]
    b1 = l1_enc["paper2"]["dynamic_fee_regularization_beta_c"]
    b2 = l2_enc["paper2"]["dynamic_fee_regularization_beta_c"]

    record(results, "MATH-NU", "Paper 2", "Critical depletion nu_c > 0 (L1 & L2)", nu1["lo"] > 0.0 and nu2["lo"] > 0.0)
    record(
        results,
        "MATH-AL",
        "Paper 2",
        "Collapse exponent alpha in (0, 1) (L1 & L2)",
        0.0 < a1["lo"] <= a1["hi"] < 1.0 and 0.0 < a2["lo"] <= a2["hi"] < 1.0,
    )
    record(results, "MATH-BC", "Paper 2", "Regularization beta_c > 0 (L1 & L2)", b1["lo"] > 0.0 and b2["lo"] > 0.0)
    record(
        results,
        "EXCL-L1",
        "Paper 2",
        "L1 summary excludes raw unscaled LVR USD field",
        "onsager_lvr_prevented_usd" not in l1_enc["paper2"]
        and l1_enc["paper2"]["post_impact_fee_capture_usd"]["lo"] > 0.0
        and l2_enc["paper2"]["onsager_lvr_prevented_usd"]["lo"] > 0.0,
    )

    d1 = l1_enc["paper3"]["spectral_security_gap_delta"]
    d2 = l2_enc["paper3"]["spectral_security_gap_delta"]
    c1 = l1_enc["paper3"]["hard_fee_ceiling_bps"]
    c2 = l2_enc["paper3"]["hard_fee_ceiling_bps"]
    bounds = l1["mainnet_deployment"]["configured_fee_bounds_pips"]

    record(
        results,
        "MATH-DG",
        "Paper 3",
        "Spectral security gap delta > 0 (L1 & L2)",
        d1["lo"] > 0.0 and d2["lo"] > 0.0,
    )
    record(
        results,
        "MATH-FC",
        "Paper 3",
        "Hard fee ceilings bounded & governance lattice ordered",
        0.0 < c1["lo"] <= c1["hi"] <= 100.000001
        and 0.0 < c2["lo"] <= c2["hi"] <= 100.000001
        and bounds["min_fee_pips"] <= bounds["default_pool_fee_bps"] <= bounds["max_fee_pips"] <= bounds["max_fee_pips_cap"]
        and bounds["protocol_fee_share_bps"] <= bounds["max_protocol_share_bps_cap"],
    )

    # 6. Dataset & suite synchronization invariants
    l1_ok = (
        l1["block_range"] == [24136053, 25218797]
        and l1["data_hygiene"]["raw_swaps_scanned"] == 27111105
        and l1["data_hygiene"]["verified_target_swaps"] == 6495498
        and l1["data_hygiene"]["eof_magic_gate"] == "PAR1"
        and l1_enc["paper2"]["manifold_collapse_events"] == 2758541
    )
    l2_ok = (
        l2["block_range"] == [526265264, 528594154]
        and l2["exact_block_derived_duration_hours"] == 185.96
        and l2["total_swaps"] == 549155
        and l2["strict_institutional_swaps"] == 237327
        and l2_enc["paper3"]["signed_hook_traces"] + l2_enc["paper3"]["calm_fallback_transitions"] == 549155
        and l2["verification_suite"]["total_test_suites"] == 348
        and l2["verification_suite"]["stateful_property_fuzz_calls"] == 32768
        and l2["verification_suite"]["stateful_reverts"] == 0
    )
    record(results, "SYNC-L1", "Dataset", "L1 block span, PAR1 gate & 6,495,498 swap count", l1_ok)
    record(results, "SYNC-L2", "Dataset", "L2 185.96h, 549,155/237,327 swaps, 348 suites, 32,768 calls", l2_ok)
    record(
        results,
        "SYNC-TOT",
        "Dataset",
        "Combined state transitions == 7,044,653",
        l1["data_hygiene"]["verified_target_swaps"] + l2["total_swaps"] == 7044653,
    )

    # Print formatted audit table
    print(f"{'CHECK ID':<10} | {'DOMAIN':<10} | {'STATUS':<6} | INVARIANT / ARTIFACT")
    print("-" * 92)
    passed = 0
    for check_id, domain, desc, ok in results:
        status = "PASS" if ok else "FAIL"
        if ok:
            passed += 1
        print(f"{check_id:<10} | {domain:<10} | {status:<6} | {desc}")
    print("-" * 92)
    print(f"SUMMARY: {passed}/{len(results)} checks PASSED")

    return 0 if passed == len(results) else 1


if __name__ == "__main__":
    sys.exit(main())
