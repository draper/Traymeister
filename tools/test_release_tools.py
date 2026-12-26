#!/usr/bin/env python3
"""Checks for Traymeister release helpers: toc Interface parsing and CurseForge metadata.

Run from the repository root:  python3 tools/test_release_tools.py
No network and no CurseForge token. Exit code 1 when any check fails.
"""
import json
import os
import pathlib
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import release_tools as rt  # noqa: E402


FOREVER_ROWS = [
    {"id": 17053, "name": "1.60.1", "gameVersionTypeID": 88568},
    {"id": 17629, "name": "1.60.2", "gameVersionTypeId": 88568},
    {"id": 51701, "name": "1.60.1", "gameVersionTypeID": 517},
    {"id": 99999, "name": "12.2.0", "gameVersionTypeID": 517},
]


class InterfaceParsingTests(unittest.TestCase):
    def test_single_interface(self):
        self.assertEqual(rt.toc_interfaces("## Interface: 16001\n## Title: Traymeister\n"), [16001])

    def test_comma_separated_interfaces_keep_order(self):
        text = "## Interface: 16001, 16002\n## Title: Traymeister\n"
        self.assertEqual(rt.toc_interfaces(text), [16001, 16002])

    def test_comma_separated_without_spaces(self):
        self.assertEqual(rt.toc_interfaces("## Interface: 16001,16002\n"), [16001, 16002])

    def test_repo_toc_lists_both_forever_interfaces(self):
        toc = (ROOT / "Traymeister" / "Traymeister.toc").read_text(encoding="utf-8")
        self.assertEqual(rt.toc_interfaces(toc), [16001, 16002])

    def test_missing_interface_line_exits(self):
        with self.assertRaises(SystemExit):
            rt.toc_interfaces("## Title: Traymeister\n")

    def test_non_numeric_interface_exits(self):
        with self.assertRaises(SystemExit):
            rt.toc_interfaces("## Interface: 16001, abc\n")


class GameVersionIdParsingTests(unittest.TestCase):
    def test_single_id_stays_supported(self):
        self.assertEqual(rt.parse_game_version_ids("17053"), [17053])

    def test_comma_separated_ids(self):
        self.assertEqual(rt.parse_game_version_ids("17053,17629"), [17053, 17629])

    def test_spaces_around_commas(self):
        self.assertEqual(rt.parse_game_version_ids("17053, 17629"), [17053, 17629])

    def test_empty_list_exits(self):
        with self.assertRaises(SystemExit):
            rt.parse_game_version_ids("")

    def test_repeated_id_exits(self):
        with self.assertRaises(SystemExit):
            rt.parse_game_version_ids("17053,17053")


class ForeverLookupTests(unittest.TestCase):
    def test_live_toc_resolves_both_forever_ids(self):
        ids = rt.resolve_forever_game_versions([16001, 16002], FOREVER_ROWS)
        self.assertEqual(ids, [17053, 17629])

    def test_old_single_interface_still_resolves_16001(self):
        ids = rt.resolve_forever_game_versions([16001], FOREVER_ROWS)
        self.assertEqual(ids, [17053])

    def test_wrong_forever_id_exits(self):
        rows = [
            {"id": 1, "name": "1.60.1", "gameVersionTypeID": 88568},
            {"id": 17629, "name": "1.60.2", "gameVersionTypeID": 88568},
        ]
        with self.assertRaises(SystemExit):
            rt.resolve_forever_game_versions([16001, 16002], rows)

    def test_retail_only_row_exits(self):
        rows = [{"id": 17053, "name": "1.60.1", "gameVersionTypeID": 517}]
        with self.assertRaises(SystemExit):
            rt.resolve_forever_game_versions([16001], rows)

    def test_unknown_interface_exits(self):
        with self.assertRaises(SystemExit):
            rt.resolve_forever_game_versions([110002], FOREVER_ROWS)

    def test_retail_interface_exits(self):
        with self.assertRaises(SystemExit):
            rt.resolve_forever_game_versions([120200], FOREVER_ROWS)


class MetadataPayloadTests(unittest.TestCase):
    def write_changelog(self, folder):
        path = pathlib.Path(folder) / "changelog.md"
        path.write_text("## Traymeister 0.2.5\n\n- Support notes.\n", encoding="utf-8")
        return path

    def test_payload_lists_both_forever_ids(self):
        with tempfile.TemporaryDirectory() as folder:
            changelog = self.write_changelog(folder)
            out = pathlib.Path(folder) / "cf-metadata.json"
            rt.cmd_cf_metadata("0.2.5", "17053,17629", str(changelog), "release", str(out))
            meta = json.loads(out.read_text(encoding="utf-8"))
        self.assertEqual(meta["gameVersions"], [17053, 17629])
        self.assertEqual(meta["displayName"], "Traymeister 0.2.5")
        self.assertEqual(meta["releaseType"], "release")
        self.assertEqual(meta["changelogType"], "markdown")

    def test_payload_still_accepts_one_id(self):
        with tempfile.TemporaryDirectory() as folder:
            changelog = self.write_changelog(folder)
            out = pathlib.Path(folder) / "cf-metadata.json"
            rt.cmd_cf_metadata("0.2.4", "17053", str(changelog), "release", str(out))
            meta = json.loads(out.read_text(encoding="utf-8"))
        self.assertEqual(meta["gameVersions"], [17053])

    def test_cli_writes_the_same_payload(self):
        with tempfile.TemporaryDirectory() as folder:
            changelog = self.write_changelog(folder)
            out = pathlib.Path(folder) / "cf-metadata.json"
            cwd = os.getcwd()
            try:
                os.chdir(ROOT)
                rt.main(["release_tools.py", "cf-metadata", "0.2.5", "17053,17629", str(changelog), "release", str(out)])
            finally:
                os.chdir(cwd)
            meta = json.loads(out.read_text(encoding="utf-8"))
        self.assertEqual(meta["gameVersions"], [17053, 17629])


if __name__ == "__main__":
    unittest.main(verbosity=2)
