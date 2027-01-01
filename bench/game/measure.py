"""Shared game workload protocol. Reject wrong results even if both builds agree."""
from pathlib import Path
import subprocess

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CHECKSUMS = {
    "particles": "407970006517619",
    "collision": "18815361254645",
    "transform": "427712488231646",
    "skin": "667534656560198",
    "raster": "275741174733248",
}


def parse_output(output):
    times = {}
    for line in output.splitlines():
        name, ns, checksum = line.split()
        if name not in CHECKSUMS or name in times:
            raise ValueError(f"unexpected or duplicate kernel {name}")
        if CHECKSUMS[name] != checksum:
            raise ValueError(f"{name} got {checksum}, expected {CHECKSUMS[name]}")
        if not ns.isdecimal() or int(ns) <= 0:
            raise ValueError(f"invalid {name} duration {ns}")
        times[name] = int(ns)
    if times.keys() != CHECKSUMS.keys():
        raise ValueError(f"missing kernels {sorted(CHECKSUMS.keys() - times.keys())}")
    return times


def measure(binary):
    output = subprocess.check_output([binary], text=True, timeout=60)
    try:
        return parse_output(output)
    except ValueError as error:
        raise ValueError(f"{binary}: {error}") from error
