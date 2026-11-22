"""Build and run the AXI4-Lite integration test with Verilator 5."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def main():
    with tempfile.TemporaryDirectory() as build:
        subprocess.run([
            "verilator", "--binary", "--timing", "--top-module", "tb_axi4_lite",
            "--Mdir", build, "rtl/axi4_lite_interface.sv", "rtl/axi4_lite_master.sv",
            "rtl/axi4_lite_slave.sv", "tb/tb_axi4_lite.sv",
        ], cwd=ROOT, check=True)
        subprocess.run([Path(build) / "Vtb_axi4_lite"], check=True)


if __name__ == "__main__":
    main()
