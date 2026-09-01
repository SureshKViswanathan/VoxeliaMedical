# SPDX-License-Identifier: MIT

import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_wlvoi_medical as check


class WLVOIMedicalCheckTests(unittest.TestCase):
    def sources(self) -> dict[str, str]:
        return {
            relative: (check.ROOT / relative).read_text(encoding="utf-8")
            for relative in check.SOURCE_FILES
        }

    def test_current_static_contract_is_exact(self) -> None:
        self.assertEqual(check.governance_errors(), [])
        self.assertEqual(check.base_and_history_errors(), [])
        self.assertEqual(check.package_errors(), [])
        self.assertEqual(check.source_errors(), [])
        self.assertEqual(check.witness_errors(), [])
        self.assertEqual(check.inventory_errors(), [])
        self.assertEqual(check.authority_and_script_errors(), [])

    def test_governance_mutation_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for relative in check.GOVERNANCE_FILES:
                destination = root / relative
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(check.ROOT / relative, destination)
            path = root / "Governance/POST_PH12_WLVOI_MEDICAL_REQUIREMENTS.json"
            payload = json.loads(path.read_text(encoding="utf-8"))
            payload["requirements"][0]["statement"] = "weakened"
            path.write_text(json.dumps(payload), encoding="utf-8")
            self.assertTrue(
                any("governance differs" in error for error in check.governance_errors(root))
            )

    def test_shared_domain_seed_mutation_fails_closed(self) -> None:
        sources = self.sources()
        path = "Sources/VoxeliaMedical/MedicalPresentationCompatibility.swift"
        sources[path] = sources[path].replace(
            check.DOMAIN_SEED,
            "voxelia.standard.scalar-domain.uncontrolled.v1",
            1,
        )
        self.assertTrue(
            any("source token is missing" in error for error in check.source_contract_errors(sources))
        )

    def test_compatibility_status_removal_fails_closed(self) -> None:
        sources = self.sources()
        path = "Sources/VoxeliaMedical/MedicalPresentationCompatibility.swift"
        sources[path] = sources[path].replace("  case unavailableCalibration\n", "", 1)
        self.assertTrue(
            any("compatibility status cases differ" in error for error in check.source_contract_errors(sources))
        )

    def test_forbidden_source_and_unaccepted_named_preset_fail_closed(self) -> None:
        for mutation in ("// DICOM attribute parser\n", "// Brain preset\n"):
            sources = self.sources()
            path = "Sources/VoxeliaMedical/MedicalPresentationPresets.swift"
            sources[path] += mutation
            self.assertTrue(
                any("forbidden source token" in error for error in check.source_contract_errors(sources))
            )

    def test_display_material_conflation_fails_closed(self) -> None:
        sources = self.sources()
        path = "Sources/VoxeliaMedical/MedicalPresentationPresets.swift"
        sources[path] = sources[path].replace(
            "materialMapping: try material?.coreMapping()",
            "materialMapping: nil",
            1,
        )
        self.assertTrue(
            any("source token is missing" in error for error in check.source_contract_errors(sources))
        )

    def test_inventory_substitution_fails_closed(self) -> None:
        substituted = set(check.EXPECTED_INVENTORY)
        substituted.remove(("A", "Sources/VoxeliaMedical/MedicalPresentationPresets.swift"))
        substituted.add(("A", "Sources/VoxeliaMedical/Unauthorized.swift"))
        with patch.object(check, "effective_inventory", return_value=(substituted, [])):
            errors = check.inventory_errors()
        self.assertTrue(any("inventory missing" in error for error in errors))
        self.assertTrue(any("inventory unexpected" in error for error in errors))

    def test_historical_replay_is_exact_and_disposable(self) -> None:
        checker = Path(check.__file__).read_text(encoding="utf-8")
        for token in (
            'TemporaryDirectory(prefix="voxelia-wlvoi-medical-replay-")',
            '"--no-local"',
            '"--no-checkout"',
            '"--detach",\n            HISTORICAL_D92_COMMIT',
            '"Scripts/check_conformance.py"',
            'HISTORICAL_D92_CHECKER_SHA256',
        ):
            self.assertIn(token, checker)


if __name__ == "__main__":
    unittest.main()
