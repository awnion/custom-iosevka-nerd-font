#!/usr/bin/env python3

import argparse
import re
import struct
import sys
import tomllib
from pathlib import Path


DEFAULT_FEATURES = ("cv42", "ss05")


def read_u16(data, offset):
    return struct.unpack_from(">H", data, offset)[0]


def table_slice(font_data, tag):
    if len(font_data) < 12:
        raise ValueError("file is too small to be a TrueType/OpenType font")

    num_tables = read_u16(font_data, 4)
    directory_end = 12 + num_tables * 16
    if len(font_data) < directory_end:
        raise ValueError("font table directory is truncated")

    for offset in range(12, directory_end, 16):
        table_tag = font_data[offset : offset + 4].decode("ascii", errors="replace")
        table_offset, table_length = struct.unpack_from(">II", font_data, offset + 8)
        if table_tag != tag:
            continue
        table_end = table_offset + table_length
        if table_end > len(font_data):
            raise ValueError(f"{tag} table is truncated")
        return font_data[table_offset:table_end]

    raise ValueError(f"{tag} table is missing")


def gsub_features(font_path):
    font_data = font_path.read_bytes()
    gsub = table_slice(font_data, "GSUB")

    if len(gsub) < 10:
        raise ValueError("GSUB table is truncated")

    major = read_u16(gsub, 0)
    feature_list_offset = read_u16(gsub, 6)
    if major != 1:
        raise ValueError(f"unsupported GSUB major version: {major}")
    if feature_list_offset + 2 > len(gsub):
        raise ValueError("GSUB feature list is truncated")

    feature_count = read_u16(gsub, feature_list_offset)
    records_start = feature_list_offset + 2
    records_end = records_start + feature_count * 6
    if records_end > len(gsub):
        raise ValueError("GSUB feature records are truncated")

    features = set()
    for offset in range(records_start, records_end, 6):
        features.add(gsub[offset : offset + 4].decode("ascii", errors="replace"))
    return features


def cmap_glyph_ids(font_path, codepoints):
    """Map each codepoint to its glyph ID from format 4 and 12 cmap subtables.

    Glyph ID 0 (.notdef) means that the font has no glyph for the codepoint.
    """
    cmap = table_slice(font_path.read_bytes(), "cmap")
    if len(cmap) < 4:
        raise ValueError("cmap table is truncated")

    def u16(offset):
        if offset + 2 > len(cmap):
            raise ValueError("cmap subtable is truncated")
        return read_u16(cmap, offset)

    glyph_ids = dict.fromkeys(codepoints, 0)
    for index in range(read_u16(cmap, 2)):
        record = 4 + index * 8
        if record + 8 > len(cmap):
            raise ValueError("cmap encoding records are truncated")
        offset = struct.unpack_from(">I", cmap, record + 4)[0]
        subtable_format = u16(offset)
        if subtable_format == 4:
            seg_count_x2 = u16(offset + 6)
            ends = offset + 14
            starts = ends + seg_count_x2 + 2
            deltas = starts + seg_count_x2
            range_offsets = deltas + seg_count_x2
            for segment in range(seg_count_x2 // 2):
                start = u16(starts + segment * 2)
                end = u16(ends + segment * 2)
                delta = u16(deltas + segment * 2)
                range_offset_at = range_offsets + segment * 2
                range_offset = u16(range_offset_at)
                # The final 0xFFFF segment only terminates the table.
                if start == 0xFFFF:
                    continue
                for cp in glyph_ids:
                    if glyph_ids[cp] or not start <= cp <= end:
                        continue
                    if range_offset == 0:
                        glyph_ids[cp] = (cp + delta) & 0xFFFF
                    else:
                        glyph = u16(range_offset_at + range_offset + (cp - start) * 2)
                        glyph_ids[cp] = (glyph + delta) & 0xFFFF if glyph else 0
        elif subtable_format == 12:
            group_count = struct.unpack_from(">I", cmap, offset + 12)[0]
            groups = offset + 16
            if groups + group_count * 12 > len(cmap):
                raise ValueError("cmap format 12 subtable is truncated")
            for group in range(group_count):
                start, end, start_glyph = struct.unpack_from(">III", cmap, groups + group * 12)
                for cp in glyph_ids:
                    if not glyph_ids[cp] and start <= cp <= end:
                        glyph_ids[cp] = start_glyph + cp - start
    return glyph_ids


def codepoint(value):
    return int(value.removeprefix("U+").removeprefix("u+"), 16)


def parse_args():
    parser = argparse.ArgumentParser(
        description="Verify TrueType/OpenType GSUB features against a build plan."
    )
    parser.add_argument("fonts", nargs="+", type=Path)
    parser.add_argument("--build-plan", type=Path, help="Iosevka build plan TOML file.")
    parser.add_argument("--plan", default="afio", help="Build plan key (default: afio).")
    parser.add_argument(
        "--feature",
        action="append",
        dest="features",
        default=[],
        help="Required GSUB feature tag. Defaults to cv42 and ss05 unless noCvSs=true.",
    )
    parser.add_argument(
        "--require-codepoint",
        action="append",
        dest="codepoints",
        type=codepoint,
        default=[],
        metavar="HEX",
        help="Codepoint that cmap must map to a glyph other than .notdef, e.g. E0A0 or U+E0A0. Repeatable.",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    no_cv_ss = False
    if args.build_plan:
        try:
            with args.build_plan.open("rb") as source:
                plan = tomllib.load(source)["buildPlans"][args.plan]
            if not isinstance(plan, dict):
                raise ValueError(f"buildPlans.{args.plan} must be a table")
            no_cv_ss = plan.get("noCvSs", False)
            if not isinstance(no_cv_ss, bool):
                raise ValueError("noCvSs must be a boolean")
        except (OSError, ValueError, KeyError) as exc:
            print(f"{args.build_plan}: {exc}", file=sys.stderr)
            return 1
    required_features = set(args.features or (() if no_cv_ss else DEFAULT_FEATURES))
    failed = False

    for font in args.fonts:
        try:
            available_features = gsub_features(font)
        except Exception as exc:
            print(f"{font}: {exc}", file=sys.stderr)
            failed = True
            continue

        if args.codepoints:
            try:
                glyph_ids = cmap_glyph_ids(font, args.codepoints)
            except Exception as exc:
                print(f"{font}: {exc}", file=sys.stderr)
                failed = True
                continue
            missing_codepoints = [f"U+{cp:04X}" for cp, gid in glyph_ids.items() if gid == 0]
            if missing_codepoints:
                print(
                    f"{font}: missing cmap codepoint(s): {', '.join(missing_codepoints)}",
                    file=sys.stderr,
                )
                failed = True

        missing_features = sorted(required_features - available_features)
        if missing_features:
            print(
                f"{font}: missing GSUB feature(s): {', '.join(missing_features)}",
                file=sys.stderr,
            )
            failed = True

        if no_cv_ss:
            unexpected = sorted(
                tag for tag in available_features if re.fullmatch(r"(?:cv|ss)[0-9]{2}", tag)
            )
            if unexpected:
                print(
                    f"{font}: unexpected GSUB feature(s) with noCvSs=true: "
                    + ", ".join(unexpected),
                    file=sys.stderr,
                )
                failed = True

    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
