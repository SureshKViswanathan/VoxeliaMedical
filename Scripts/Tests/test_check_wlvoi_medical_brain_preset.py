# SPDX-License-Identifier: MIT

import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_wlvoi_medical_brain_preset as check


class WLVOIMedicalBrainPresetCheckTests(unittest.TestCase):
    def test_current_static_contract_is_exact(self) -> None:
        self.assertEqual(check.governance_errors(), [])
        self.assertEqual(check.base_errors(), [])
        # Repinned to VoxeliaCore 2184b6b0 (iOS Simulator development-surface
        # successor, 2026-09-02): the exact-pin check replaces the former
        # base-commit freeze on the dependency manifests.
        self.assertEqual(check.core_pin_errors(), [])
        self.assertEqual(check.inventory_errors(), [])
        self.assertEqual(check.source_errors(), [])
        self.assertEqual(check.script_errors(), [])

    def test_governance_mutation_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            destination = root / check.GOVERNANCE
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(check.ROOT / check.GOVERNANCE, destination)
            payload = json.loads(destination.read_text(encoding="utf-8"))
            payload["preset"]["material"] = {"borrowed": True}
            destination.write_text(json.dumps(payload), encoding="utf-8")
            self.assertTrue(
                any("governance differs" in error for error in check.governance_errors(root))
            )

    def test_source_material_substitution_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for relative in (check.SOURCE, check.TEST):
                destination = root / relative
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(check.ROOT / relative, destination)
            source = root / check.SOURCE
            source.write_text(
                source.read_text(encoding="utf-8").replace("material: nil", "material: material", 1),
                encoding="utf-8",
            )
            self.assertTrue(
                any("material: nil" in error for error in check.source_errors(root))
            )

    def test_core_pin_drift_fails_closed(self) -> None:
        # Repinned to VoxeliaCore 2184b6b0 (iOS Simulator development-surface
        # successor, 2026-09-02): a manifest pinning any other Core revision
        # must be refused.
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for relative in ("Package.swift", "Package.resolved"):
                shutil.copy2(check.ROOT / relative, root / relative)
            package = root / "Package.swift"
            package.write_text(
                package.read_text(encoding="utf-8").replace(
                    check.CORE_COMMIT, "0" * 40, 1
                ),
                encoding="utf-8",
            )
            self.assertTrue(
                any("Package.swift" in error for error in check.core_pin_errors(root))
            )

    def test_inventory_substitution_fails_closed(self) -> None:
        substituted = set(check.EXPECTED_INVENTORY)
        substituted.remove(("M", check.SOURCE))
        substituted.add(("A", "Sources/VoxeliaMedical/Unauthorized.swift"))
        with patch.object(check, "effective_inventory", return_value=(substituted, [])):
            errors = check.inventory_errors()
        self.assertTrue(any("inventory missing" in error for error in errors))
        self.assertTrue(any("inventory unexpected" in error for error in errors))

    def test_predecessor_replay_is_exact_and_disposable(self) -> None:
        checker = Path(check.__file__).read_text(encoding="utf-8")
        for token in (
            'TemporaryDirectory(prefix="voxelia-medical-brain-predecessor-")',
            '"--no-local"',
            '"--no-checkout"',
            '"--detach", BASE_COMMIT',
            '"Scripts/check_wlvoi_medical_core_repin.py", "conformance"',
        ):
            self.assertIn(token, checker)


if __name__ == "__main__":
    unittest.main()
