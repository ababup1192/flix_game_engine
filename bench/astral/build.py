"""Build the WebGPU demo and add a standalone local player with controls."""
import argparse
from pathlib import Path
import subprocess

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUT = ROOT / "build/bench-web/astral"


def player():
    html = (OUT / "index.html").read_text()
    if html.count("</body>") != 1:
        raise ValueError("Unexpected export-web page layout")
    controls = (HERE / "web/controls.html").read_text()
    (OUT / "play.html").write_text(html.replace("</body>", controls + "</body>"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--controls-only", action="store_true")
    args = parser.parse_args()
    if not args.controls_only:
        subprocess.run([ROOT / "bin/fge", "export-web", HERE, "--out", OUT,
                        "--work", ROOT / "build/astral-work"], check=True, cwd=ROOT)
    player()
