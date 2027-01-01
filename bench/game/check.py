#!/usr/bin/env python3
"""Check game code generation and compare against a fixed Marvin compiler."""
import argparse
import csv
import math
import os
from pathlib import Path
import platform
import re
from statistics import median
import subprocess
import sys
import tempfile
from time import monotonic_ns

from measure import CHECKSUMS, HERE, ROOT, measure

# First version with --cpu. Change deliberately after reviewing the full comparison.
REFERENCE = "743b0dd74f6894837440f3211e8a78e745dcbb63"
METRICS = [*CHECKSUMS, "geomean", "compile", "bytes"]
MODES = ("generic", "native")


def budgets(path):
    limits = {}
    for line in path.read_text().splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        name, value = line.split()
        ratio = float(value)
        if name in limits or name not in METRICS or not math.isfinite(ratio) or ratio < 1:
            raise ValueError(f"invalid budget {line!r}")
        limits[name] = ratio
    if limits.keys() != set(METRICS):
        raise ValueError(f"missing budgets {sorted(set(METRICS) - limits.keys())}")
    return limits


def reference(tmp):
    # Isolate the baseline's embedded stdlib and seed from the working tree.
    tree = tmp / "reference"
    tree.mkdir()
    archive = tmp / "reference.tar"
    subprocess.run(["git", "archive", "-o", archive, REFERENCE], cwd=ROOT, check=True)
    subprocess.run(["tar", "-xf", archive], cwd=tree, check=True)
    subprocess.run(["./build.sh"], cwd=tree, check=True, timeout=300)
    return tree / "build/marvin"


def build(compiler, mode, output, explain=False):
    cmd = [compiler, "build", HERE / "kernels.marv", "-O2", "--cpu", mode, "-o", output]
    if explain:
        cmd.append("--report-vectorization")
    start = monotonic_ns()
    result = subprocess.run(cmd, stderr=subprocess.PIPE, text=True, timeout=60)
    elapsed = monotonic_ns() - start
    if result.returncode:
        raise ValueError(f"{compiler} {mode} build failed\n{result.stderr}")
    return elapsed, result.stderr


def verify_width(report, width):
    for kernel in CHECKSUMS:
        if not re.search(rf"\s{kernel} b\d+: vectorized {width} bits,", report):
            raise ValueError(f"{kernel} lost {width}-bit vectorisation\n{report}")


def codegen(compiler, tmp):
    for mode, width in (("generic", 128), ("avx", 256), ("avx2", 256)):
        binary = tmp / mode
        _, report = build(compiler, mode, binary, True)
        verify_width(report, width)
        if mode == "generic":
            measure(binary)
        print(f"{mode}: all five kernels vectorised at {width} bits")
    # Only execute levels known to run on this machine.
    build(compiler, "native", tmp / "native")
    measure(tmp / "native")


def sample(compiler, mode, output):
    elapsed, _ = build(compiler, mode, output)
    times = measure(output)
    times["geomean"] = math.prod(times.values()) ** (1 / len(CHECKSUMS))
    return dict(times, compile=elapsed, bytes=output.stat().st_size)


def compare(before, after, limit):
    # Paired ratios cancel much of the effect of changing clock speeds.
    ratios = [a / b for b, a in zip(before, after)]
    ratio = median(ratios)
    if ratio <= limit:
        return ratio, "pass"
    votes = sum(x > limit for x in ratios)
    return ratio, "over" if 4 * votes >= 3 * len(ratios) else "noisy"


def batch(compilers, tmp, runs, limits, writer, attempt):
    samples = {(m, c): [] for m in MODES for c in compilers}
    for r in range(runs + 1):  # one discarded warmup per mode and compiler
        for i, mode in enumerate(MODES):
            order = list(compilers)
            if (r + i + attempt) % 2:
                order.reverse()
            for name in order:
                row = sample(compilers[name], mode, tmp / (mode + "-" + name))
                if r:
                    samples[mode, name].append(row)
                    writer.writerow([attempt, r, mode, name, *(row[k] for k in METRICS)])
    issues = {}
    print("CPU       metric         reference    candidate    ratio    limit    result")
    for mode in MODES:
        for key in METRICS:
            before, after = [[row[key] for row in samples[mode, c]] for c in compilers]
            ratio, verdict = compare(before, after, limits[key])
            if verdict != "pass":
                issues[mode, key] = verdict
            unit = 1 if key == "bytes" else 1e6
            print(f"{mode:9} {key:12} {median(before)/unit:11.3f} {median(after)/unit:12.3f}"
                  f" {ratio:8.3f} {limits[key]:8.2f}    {verdict}")
    return issues


def verdict(first, second):
    confirmed = [k for k, status in first.items() if status == second.get(k) == "over"]
    if confirmed:
        print("REGRESSION", ", ".join(f"{m}/{k}" for m, k in confirmed))
        return 3
    if second:
        print("INCONCLUSIVE: inconsistent or noisy measurements, rerun on an idle machine")
        return 4
    print("PASS: all budgets met" if not first else "PASS: initial slowdown did not repeat")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--marvin", type=Path, default=ROOT / "build/marvin")
    parser.add_argument("--baseline", type=Path, help="use an existing --cpu capable compiler")
    parser.add_argument("--budgets", type=Path, default=HERE / "budgets.tsv")
    parser.add_argument("--runs", type=int, default=9)
    parser.add_argument("--codegen-only", action="store_true")
    parser.add_argument("--allow-missing-reference", action="store_true",
                        help="skip timings if the reference commit is absent in a source snapshot")
    parser.add_argument("--samples", type=Path, default=ROOT / "bench/bin/game-samples.tsv")
    args = parser.parse_args()
    if args.runs < 7:
        parser.error("use at least seven runs per batch")
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        parser.error("requires Linux x86-64")
    limits = budgets(args.budgets)
    with tempfile.TemporaryDirectory() as work:
        tmp = Path(work)
        codegen(args.marvin, tmp)
        if args.codegen_only:
            return 0
        if args.baseline is None and args.allow_missing_reference:
            found = subprocess.run(["git", "cat-file", "-e", REFERENCE], cwd=ROOT,
                                   stderr=subprocess.DEVNULL)
            if found.returncode:
                print("SKIP timed game budgets: missing reference commit", REFERENCE)
                return 0
        print("Reference", args.baseline or REFERENCE, flush=True)
        compilers = {"reference": args.baseline or reference(tmp), "candidate": args.marvin}
        # Pin only after bootstrapping the reference. Both compiler timings are single-core.
        cpu = min(os.sched_getaffinity(0))
        os.environ["MARVIN_JOBS"] = "1"
        os.sched_setaffinity(0, {cpu})
        print(f"CPU {cpu}, {args.runs} paired runs. Medians in ms or bytes, ratios per pair.")
        args.samples.parent.mkdir(parents=True, exist_ok=True)
        with args.samples.open("w", newline="") as stream:
            writer = csv.writer(stream, delimiter="\t", lineterminator="\n")
            writer.writerow(["batch", "run", "mode", "compiler", *METRICS])
            first = batch(compilers, tmp, args.runs, limits, writer, 1)
            second = {}
            if first:
                print("Rechecking with the starting order reversed")
                second = batch(compilers, tmp, args.runs, limits, writer, 2)
        print("Raw nanoseconds and bytes", args.samples)
        return verdict(first, second)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        sys.exit(1)
