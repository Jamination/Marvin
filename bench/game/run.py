#!/usr/bin/env python3
"""Compare game kernels on Linux x86-64. Always check results before timing."""
import argparse
from pathlib import Path
import statistics
import subprocess
import tempfile

from measure import CHECKSUMS, HERE as here, measure

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--runs", type=int, default=9)
parser.add_argument("--marvin", default=here.parents[1] / "build/marvin")
parser.add_argument("--baseline", help="optional earlier Marvin compiler")
args = parser.parse_args()
if args.runs < 1:
    parser.error("--runs must be positive")

builds = {}
if args.baseline:
    builds["previous"] = [args.baseline, "build", here / "kernels.marv", "-O2"]
for cpu in ("generic", "native"):
    builds["marvin-" + cpu] = [args.marvin, "build", here / "kernels.marv", "-O2", "--cpu", cpu]
for cpu in ("x86-64", "native"):
    builds["clang-" + cpu] = ["clang", "-O3", "-march=" + cpu, "-ffp-contract=off", here / "kernels.c"]

names = list(builds)
kernels = list(CHECKSUMS)
samples = {k: {n: [] for n in names} for k in kernels}
with tempfile.TemporaryDirectory() as tmp:
    for name, cmd in builds.items():
        subprocess.run([*cmd, "-o", Path(tmp) / name], check=True)
    for r in range(args.runs + 1):
        first = r % len(names)
        for name in names[first:] + names[:first]:
            for kernel, ns in measure(Path(tmp) / name).items():
                if r:
                    samples[kernel][name].append(ns / 1e6)

print(f"Median milliseconds over {args.runs} runs after warmup")
print(f"{'kernel':12}" + "".join(f"{n:>16}" for n in names) + "         checksum")
for k in kernels:
    print(f"{k:12}" + "".join(f"{statistics.median(samples[k][n]):16.3f}" for n in names)
          + f" {CHECKSUMS[k]:>16}")
