"""Compatibility entry point for the shared native icon generator."""
from pathlib import Path
import runpy

runpy.run_path(str(Path(__file__).resolve().parents[2] / "scripts/gen_icons.py"),
               run_name="__main__")
