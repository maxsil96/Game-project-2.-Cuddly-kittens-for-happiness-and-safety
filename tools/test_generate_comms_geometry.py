"""Regression tests for the COMMS geometry validator used by CI."""
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
VALIDATOR = Path("tools/generate_comms_geometry.py")
ART = Path("the-bunker-game/assets/illustrations")
GEOMETRY = Path("the-bunker-game/ui/comms_asset_geometry.gd")


class GeometryValidatorTests(unittest.TestCase):
    def setUp(self):
        sandbox = tempfile.TemporaryDirectory()
        self.addCleanup(sandbox.cleanup)
        self.root = Path(sandbox.name)
        assets = (ROOT / ART).glob("comms_*.svg")
        for path in [VALIDATOR, GEOMETRY, *(asset.relative_to(ROOT) for asset in assets)]:
            target = self.root / path
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / path, target)

    def run_validator(self, *args):
        return subprocess.run(
            [sys.executable, str(self.root / VALIDATOR), *args],
            capture_output=True,
            text=True,
        )

    def test_check_rejects_valid_svg_drift_without_writing(self):
        clean = self.run_validator("--check")
        self.assertEqual(clean.returncode, 0, clean.stderr)
        generated = self.root / GEOMETRY
        before = generated.read_bytes()
        asset = self.root / ART / "comms_processor.svg"
        svg = ET.parse(asset)
        metadata = svg.getroot().find("{*}metadata[@id='meridian-comms']")
        data = json.loads(metadata.text)
        port = data["anchors"]["data_port"]
        width = float(svg.getroot().get("viewBox").split()[2])
        port[0] = width if port[0] == 0 else 0
        metadata.text = json.dumps(data)
        svg.write(asset, encoding="utf-8")

        stale = self.run_validator("--check")
        self.assertEqual(stale.returncode, 1, stale.stderr)
        self.assertIn("COMMS geometry is stale", stale.stderr)
        self.assertEqual(generated.read_bytes(), before)
        rebuilt = self.run_validator()
        self.assertEqual(rebuilt.returncode, 0, rebuilt.stderr)
        self.assertNotEqual(generated.read_bytes(), before)
        clean = self.run_validator("--check")
        self.assertEqual(clean.returncode, 0, clean.stderr)

    def test_invalid_source_names_asset_and_field(self):
        asset = self.root / ART / "comms_hf.svg"
        source = """<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">
  <metadata id="meridian-comms">
    {"version": 1, "kind": "hf", "anchors": {"data_port": [128, 228], "rf_origin": [32, 64]}, "regions": {}}
  </metadata>
</svg>"""
        cases = [
            (source.replace("</svg>", "</invalid>"), "invalid SVG XML"),
            (source.replace('viewBox="0 0 256 256"', 'viewBox="0 0 256"'), "viewBox"),
            (source.replace('width="256"', 'width="auto"'), "width and height"),
            (source.replace('"version": 1,', '"version": [1,'), "invalid meridian-comms JSON"),
            (re.sub(r'(<metadata id="meridian-comms">).*?(</metadata>)', r'\1[]\2', source, flags=re.DOTALL),
             "meridian-comms metadata must be a JSON object"),
            (source.replace("[128, 228]", "[128, 300]"), "invalid anchor"),
        ]
        for invalid, field in cases:
            with self.subTest(field=field):
                self.assertNotEqual(invalid, source)
                asset.write_text(invalid, encoding="utf-8")
                result = self.run_validator("--check")
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertTrue(result.stderr.startswith(f"{asset.name}: "), result.stderr)
                self.assertIn(field, result.stderr)
                self.assertNotIn("Traceback", result.stderr)


if __name__ == "__main__":
    unittest.main()
