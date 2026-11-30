"""Verify master -> AXI wrapper -> softmax against the existing Python model."""
from pathlib import Path
import random
import subprocess
import tempfile

from verify_softmax import reference, real
from softmax_bf16_int8 import quantize_int8

ROOT = Path(__file__).resolve().parents[1]


def main():
    rng = random.Random(20261130)
    rows = [[0], [2, 1, 0], [7]*4, [0]*32, [5, -8], [0]*31,
            [-(1 << 31), (1 << 31)-1], [0, -1000, 0, -1000]]
    for length in (1, 2, 3, 7, 16, 31, 32):
        rows.extend([[rng.randint(-16, 16) for _ in range(length)] for _ in range(3)])
    files = [
        "axi4_lite_interface", "axi4_lite_master", "axi4_lite_slave",
        "softmax_axi4_lite", "softmax", "softmax_exp_sum", "softmax_exp",
        "softmax_row_max", "int33_to_bf16", "vexp", "softmax_sum",
        "fp32_add_positive", "fp32_div_positive", "fp32_to_int8",
    ]
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        vectors = work / "vectors.txt"
        records = [str(len(rows))]
        for row in rows:
            _, outputs = reference(row)
            records.append(str(len(row)))
            records.extend(f"{value & 0xffffffff:08x} {quantize_int8(real(result))}"
                           for value, result in zip(row, outputs))
        vectors.write_text("\n".join(records) + "\n")
        subprocess.run([
            "verilator", "--binary", "--timing", "-Wno-fatal",
            "--top-module", "tb_softmax_axi_master", "--Mdir", str(work / "build"),
            *(f"rtl/{name}.sv" for name in files), "tb/tb_softmax_axi_master.sv",
        ], cwd=ROOT, check=True)
        subprocess.run([work / "build/Vtb_softmax_axi_master", f"+VECTORS={vectors}"],
                       check=True, timeout=120)


if __name__ == "__main__":
    main()
