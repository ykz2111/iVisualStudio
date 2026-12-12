"""Compatibility entry point: all hosts publish the same static artifact."""
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
subprocess.run(["node", "scripts/build-preview.mjs"], cwd=ROOT, check=True)
