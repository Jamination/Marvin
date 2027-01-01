"""Deterministic tests for the gate, independent of host load and CPU features."""
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from check import METRICS, budgets, compare, verdict, verify_width
from measure import CHECKSUMS, HERE, parse_output


class GateTests(unittest.TestCase):
    def test_limit_and_outliers(self):
        base = [100] * 9
        self.assertEqual(compare(base, [115] * 9, 1.15), (1.15, "pass"))
        self.assertEqual(compare(base, [101] * 7 + [500, 900], 1.15), (1.01, "pass"))
        self.assertEqual(compare(base, [120] * 6 + [100] * 3, 1.15), (1.2, "noisy"))
        self.assertEqual(compare(base, [120] * 7 + [100] * 2, 1.15), (1.2, "over"))

    def test_paired_ratios(self):
        # Independent medians would hide the slowdown.
        self.assertEqual(compare([10, 20, 30], [15, 20, 45], 1.1), (1.5, "noisy"))

    def test_repeat_required_for_same_cpu_and_metric(self):
        a = {("generic", "particles"): "over"}
        b = {("native", "particles"): "over"}
        c = {("generic", "particles"): "noisy"}
        with redirect_stdout(StringIO()):
            self.assertEqual(verdict(a, a), 3)
            self.assertEqual(verdict(a, b), 4)
            self.assertEqual(verdict(a, c), 4)
            self.assertEqual(verdict(c, a), 4)
            self.assertEqual(verdict(a, {}), 0)

    def test_budget_validation(self):
        path = HERE / "budgets.tsv"
        self.assertEqual(set(budgets(path)), set(METRICS))
        text = "".join(f"{key} 1.15\n" for key in METRICS)
        with TemporaryDirectory() as tmp:
            out = Path(tmp) / "limits"
            for bad in ["", text + "bytes 1.1", text + "typo 1.3",
                        text.replace("1.15", "nan"), text.replace("1.15", "0.1")]:
                out.write_text(bad)
                with self.assertRaises(ValueError):
                    budgets(out)

    def test_output_validation(self):
        lines = [f"{k} 10 {v}\n" for k, v in CHECKSUMS.items()]
        valid = "".join(lines)
        self.assertEqual(parse_output(valid), dict.fromkeys(CHECKSUMS, 10))
        for bad in [valid + lines[0], "".join(lines[1:]), valid + "foo 1 2",
                    valid.replace(" 10 ", " 0 "), valid.replace(CHECKSUMS["skin"], "1")]:
            with self.assertRaises(ValueError):
                parse_output(bad)

    def test_vectorisation_is_per_kernel(self):
        lines = [f"[vector] src:3 {k} b42: vectorized 256 bits, 8 iterations\n" for k in CHECKSUMS]
        verify_width("".join(lines), 256)
        with self.assertRaises(ValueError):
            verify_width("".join(lines[:-1] + [lines[-1].replace("256", "128")]), 256)


if __name__ == "__main__":
    unittest.main()
