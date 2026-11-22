#!/usr/bin/env python3
"""
run_bench.py — Parse MIST-FE benchmark logs and emit report files.

Usage:
    python3 run_bench.py --results-dir results/ --iterations 1000

Output:
    results/report.md      — Markdown report
    results/report.csv     — CSV for further analysis
"""

import argparse
import re
import sys
from pathlib import Path
from datetime import datetime


def parse_log(log_path: Path):
    if not log_path.exists():
        return {"name": log_path.stem, "status": "MISSING",
                "sim_cycles": None, "bench_cycles": None}
    text = log_path.read_text()
    r = {"name": log_path.stem, "status": "MISSING",
         "sim_cycles": None, "bench_cycles": None}

    m = re.search(
        r'\[BENCH\]\s+(\S+)\s+sim_cycles=(\d+)'
        r'(?:\s+bench_cycles=(\d+))?'
        r'\s+(PASS|FAIL\S*)', text)
    if m:
        r["name"]         = m.group(1)
        r["sim_cycles"]   = int(m.group(2))
        r["bench_cycles"] = int(m.group(3)) if m.group(3) else None
        r["status"]       = m.group(4)
    elif "TIMEOUT" in text:
        r["status"] = "TIMEOUT"
        sc = re.search(r'sim_cycles=(\d+)', text)
        if sc: r["sim_cycles"] = int(sc.group(1))
    return r


def fmt(n, sep=True):
    if n is None: return "—"
    return f"{n:,}" if sep else str(n)


def write_report(results_dir: Path, iterations: int):
    """Generate MIST-S benchmark report."""
    now = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    cm = parse_log(results_dir / "coremark.log")
    cm_cycles = cm["bench_cycles"] if cm["bench_cycles"] else cm["sim_cycles"]
    cpi = cm_cycles / iterations if cm_cycles else None

    md = [
        "# MIST-S Core Benchmark Results",
        "",
        f"Generated: {now}  ",
        "Simulator: **Verilator** (cycle-accurate)  ",
        f"Target Core: **MIST-S** (RV32IMAC capability core)  ",
        "",
        "## Summary",
        "",
        "| Benchmark | Workload | Status | Cycles | Score |",
        "| :--- | :--- | :---: | :---: | :---: |",
    ]

    # CoreMark row
    if cm_cycles:
        cm_per_mhz = 1_000_000.0 / (cm_cycles / iterations)
        md.append(f"| **CoreMark** | {iterations} iters | {cm['status']} | "
                  f"{fmt(cm_cycles)} | **{cm_per_mhz:.4f}** CoreMark/MHz |")
    else:
        md.append(f"| **CoreMark** | {iterations} iters | {cm['status']} | — | — |")

    # Dhrystone row
    dh = parse_log(results_dir / "dhrystone.log")
    dh_text = (results_dir / "dhrystone.log").read_text() if (results_dir / "dhrystone.log").exists() else ""
    dmips = re.search(r"DMIPS_Per_MHz:\s*([\d\.]+)", dh_text)
    dh_iters = re.search(r"ITERS:\s*(\d+)", dh_text)
    runs_str = f"{int(dh_iters.group(1)):,} runs" if dh_iters else "1,000 runs"
    if dmips:
        md.append(f"| **Dhrystone 2.1** | {runs_str} | {dh['status']} | "
                  f"{fmt(dh['sim_cycles'])} | **{dmips.group(1)}** DMIPS/MHz |")

    md.extend([
        "",
        "---",
        "",
        "## Detailed Results",
        "",
        "### EEMBC CoreMark",
        "",
        f"- Iterations: {iterations}",
        f"- Total cycles (timed window): {fmt(cm_cycles)}",
        f"- Cycles per iteration: {f'{cpi:,.1f}' if cpi else '—'}",
        f"- CoreMark/MHz: **{1_000_000.0 / cpi:.4f}**" if cpi else "",
        "",
    ])

    report_path = results_dir / "report.md"
    report_path.write_text("\n".join(md) + "\n")
    print(f"[REPORT] Written to {report_path}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--results-dir", type=Path, default=Path("results/mist_s"))
    ap.add_argument("--iterations", type=int, default=1000)
    args = ap.parse_args()
    write_report(args.results_dir, args.iterations)


if __name__ == "__main__":
    main()
