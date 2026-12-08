from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest


CHECKER = Path(__file__).resolve().parents[1] / "src" / "check_opentype_features.py"


class OpenTypeFeatureTests(unittest.TestCase):
    def check(self, features, setting, *options, plan_contents=None):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            # Minimal sfnt containing the GSUB feature records consumed by the checker.
            records = b"".join(tag.encode("ascii") + b"\0\0" for tag in features)
            gsub = struct.pack(">5H", 1, 0, 0, 10, 0) + struct.pack(">H", len(features)) + records
            font = root / "font.ttf"
            font.write_bytes(
                struct.pack(">I4H", 0x10000, 1, 0, 0, 0)
                + struct.pack(">4sIII", b"GSUB", 0, 28, len(gsub)) + gsub
            )
            plan = root / "plan.toml"
            plan.write_text(plan_contents if plan_contents is not None
                            else f"[buildPlans.custom]\n{setting}\n")
            return subprocess.run(
                [sys.executable, str(CHECKER), "--build-plan", str(plan),
                 "--plan", "custom", *options, str(font)],
                capture_output=True, text=True,
            )

    def test_disabled_variants_allow_ligatures(self):
        result = self.check(["calt", "liga"], "noCvSs = true")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_disabled_variants_reject_any_cv_or_ss_tag(self):
        for tag in ["cv01", "ss20"]:
            with self.subTest(tag=tag):
                result = self.check(["calt", tag], "noCvSs = true")
                self.assertEqual(result.returncode, 1)
                self.assertIn(f"unexpected GSUB feature(s) with noCvSs=true: {tag}", result.stderr)

    def test_enabled_variants_require_default_tags(self):
        for setting in ["noCvSs = false", ""]:
            with self.subTest(setting=setting):
                result = self.check(["cv42", "ss05"], setting)
                self.assertEqual(result.returncode, 0, result.stderr)
                result = self.check(["cv42"], setting)
                self.assertEqual(result.returncode, 1)
                self.assertIn("missing GSUB feature(s): ss05", result.stderr)

    def test_explicit_required_features_still_checked(self):
        result = self.check(["calt"], "noCvSs = true", "--feature", "liga")
        self.assertEqual(result.returncode, 1)
        self.assertIn("missing GSUB feature(s): liga", result.stderr)

    def test_invalid_plan_fails(self):
        result = self.check([], 'noCvSs = "true"')
        self.assertEqual(result.returncode, 1)
        self.assertIn("noCvSs must be a boolean", result.stderr)

    def test_selected_plan_must_be_a_table(self):
        result = self.check([], "", plan_contents="[buildPlans]\ncustom = true\n")
        self.assertEqual(result.returncode, 1)
        self.assertIn("buildPlans.custom must be a table", result.stderr)
        self.assertNotIn("Traceback", result.stderr)


def sfnt(tables):
    """Minimal sfnt with the given {tag: bytes} tables."""
    header_size = 12 + 16 * len(tables)
    directory, body = b"", b""
    for tag, data in tables.items():
        directory += struct.pack(">4sIII", tag.encode("ascii"), 0, header_size + len(body), len(data))
        body += data
    return struct.pack(">I4H", 0x10000, len(tables), 0, 0, 0) + directory + body


def gsub(features):
    records = b"".join(tag.encode("ascii") + b"\0\0" for tag in features)
    return struct.pack(">5H", 1, 0, 0, 10, 0) + struct.pack(">H", len(features)) + records


def cmap_format4(ranges, glyphs=None, deltas=None):
    """Format 4 cmap. glyphs maps a range index to the glyph IDs of its codepoints;
    those ranges use idRangeOffset and glyphIdArray. deltas maps a range index to
    its idDelta (default 0)."""
    glyphs, deltas = glyphs or {}, deltas or {}
    segments = [*ranges, (0xFFFF, 0xFFFF)]
    n = len(segments)
    range_offsets, glyph_array = [], []
    for index in range(n):
        if index in glyphs:
            # Byte distance from this idRangeOffset entry to its first glyphIdArray entry.
            range_offsets.append((n - index + len(glyph_array)) * 2)
            glyph_array += glyphs[index]
        else:
            range_offsets.append(0)
    subtable = (
        struct.pack(">7H", 4, 16 + 8 * n + 2 * len(glyph_array), 0, 2 * n, 0, 0, 0)
        + b"".join(struct.pack(">H", end) for _, end in segments)
        + b"\0\0"
        + b"".join(struct.pack(">H", start) for start, _ in segments)
        + b"".join(struct.pack(">H", deltas.get(index, 0) & 0xFFFF) for index in range(n))
        + b"".join(struct.pack(">H", offset) for offset in range_offsets)
        + b"".join(struct.pack(">H", glyph) for glyph in glyph_array)
    )
    return struct.pack(">HHHHI", 0, 1, 3, 1, 12) + subtable


def cmap_format12(ranges, start_glyph=1):
    groups = b"".join(struct.pack(">III", start, end, start_glyph) for start, end in ranges)
    subtable = struct.pack(">HHIII", 12, 0, 16 + len(groups), 0, len(ranges)) + groups
    return struct.pack(">HHHHI", 0, 1, 3, 10, 12) + subtable


class CmapCodepointTests(unittest.TestCase):
    def check(self, cmap, *codepoints):
        with tempfile.TemporaryDirectory() as temporary:
            font = Path(temporary) / "font.ttf"
            font.write_bytes(sfnt({"GSUB": gsub(["cv42", "ss05"]), "cmap": cmap}))
            options = [arg for cp in codepoints for arg in ("--require-codepoint", cp)]
            return subprocess.run(
                [sys.executable, str(CHECKER), *options, str(font)],
                capture_output=True, text=True,
            )

    def test_format12_groups_cover_required_codepoints(self):
        result = self.check(cmap_format12([(0x41, 0x5A), (0xE0A0, 0xE0A3)]), "E0A0", "U+0041")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_format4_segments_cover_required_codepoints(self):
        result = self.check(cmap_format4([(0x41, 0x5A), (0xE700, 0xE7FF)]), "E700")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_missing_codepoint_fails(self):
        result = self.check(cmap_format12([(0xE0A0, 0xE0A3)]), "E0A0", "F001")
        self.assertEqual(result.returncode, 1)
        self.assertIn("missing cmap codepoint(s): U+F001", result.stderr)

    def test_format4_terminal_segment_is_not_coverage(self):
        result = self.check(cmap_format4([(0x41, 0x5A)]), "FFFF")
        self.assertEqual(result.returncode, 1)
        self.assertIn("U+FFFF", result.stderr)

    def test_format4_glyph_array_resolves_required_codepoints(self):
        result = self.check(cmap_format4([(0xE0A0, 0xE0A2)], {0: [5, 6, 7]}), "E0A0", "E0A2")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_format4_notdef_inside_segment_fails(self):
        result = self.check(cmap_format4([(0xE0A0, 0xE0A2)], {0: [5, 0, 7]}), "E0A0", "E0A1")
        self.assertEqual(result.returncode, 1)
        self.assertIn("missing cmap codepoint(s): U+E0A1", result.stderr)
        self.assertNotIn("U+E0A0", result.stderr)

    def test_format4_delta_wraps_to_notdef(self):
        # idDelta -0xE0A0: U+E0A0 maps to glyph 0, U+E0A1 to glyph 1 (mod 65536).
        result = self.check(cmap_format4([(0xE0A0, 0xE0A1)], deltas={0: -0xE0A0}), "E0A0", "E0A1")
        self.assertEqual(result.returncode, 1)
        self.assertIn("missing cmap codepoint(s): U+E0A0", result.stderr)
        self.assertNotIn("U+E0A1", result.stderr)

    def test_format4_glyph_array_with_delta(self):
        # idDelta -5 applies to nonzero glyphIdArray entries only:
        # 5 -> 0 (.notdef), 0 stays 0, 7 -> 2.
        result = self.check(
            cmap_format4([(0xE0A0, 0xE0A2)], {0: [5, 0, 7]}, deltas={0: -5}), "E0A0", "E0A1", "E0A2"
        )
        self.assertEqual(result.returncode, 1)
        self.assertIn("missing cmap codepoint(s): U+E0A0, U+E0A1", result.stderr)
        self.assertNotIn("U+E0A2", result.stderr)

    def test_format12_notdef_glyph_fails(self):
        result = self.check(cmap_format12([(0xF001, 0xF002)], start_glyph=0), "F001", "F002")
        self.assertEqual(result.returncode, 1)
        self.assertIn("missing cmap codepoint(s): U+F001", result.stderr)
        self.assertNotIn("U+F002", result.stderr)

    def test_missing_cmap_table_fails_cleanly(self):
        with tempfile.TemporaryDirectory() as temporary:
            font = Path(temporary) / "font.ttf"
            font.write_bytes(sfnt({"GSUB": gsub(["cv42", "ss05"])}))
            result = subprocess.run(
                [sys.executable, str(CHECKER), "--require-codepoint", "E0A0", str(font)],
                capture_output=True, text=True,
            )
        self.assertEqual(result.returncode, 1)
        self.assertIn("cmap table is missing", result.stderr)
        self.assertNotIn("Traceback", result.stderr)


if __name__ == "__main__":
    unittest.main()
