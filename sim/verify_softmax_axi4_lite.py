"""Run the wrapper with the real softmax core using Verilator."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def main():
    files = [
        "axi4_lite_interface", "axi4_lite_slave", "softmax_axi4_lite",
        "softmax", "softmax_exp_sum", "softmax_exp", "softmax_row_max",
        "int33_to_bf16", "vexp", "softmax_sum", "fp32_add_positive",
        "fp32_div_positive", "fp32_to_int8",
    ]
    with tempfile.TemporaryDirectory() as build:
        subprocess.run([
            "verilator", "--binary", "--timing", "-Wno-fatal",
            "--top-module", "tb_softmax_axi4_lite", "--Mdir", build,
            *(f"rtl/{name}.sv" for name in files), "tb/tb_softmax_axi4_lite.sv",
        ], cwd=ROOT, check=True)
        subprocess.run([Path(build) / "Vtb_softmax_axi4_lite"], check=True, timeout=60)


if __name__ == "__main__":
    main()
