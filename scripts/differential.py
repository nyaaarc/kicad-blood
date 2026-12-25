"""Compare saved and deliberately broken designs with KiCad 9.0.7."""
import argparse
import hashlib
import json
import os
import platform
import re
import shutil
import statistics
import subprocess
import tempfile
import time
import zipfile
from collections import Counter
from pathlib import Path
from typing import NamedTuple

VERSION = "9.0.7"
FIXTURES = Path(__file__).resolve().parent / "fixtures" / "differential"
SCOPE = [
    "DRC and ERC with all severities, clean versus findings",
    "Section, rule, severity, exclusion, multiplicity and affected UUIDs",
    "Net names for dangling tracks, dangling vias and opens. Opens counted per net.",
    "Both endpoints must belong to distinct known copper groups on the broken PCB.",
]
UNTESTED = [
    "Equivalent representative endpoints for arbitrary opens",
    "General measurement, coordinate, message text and ERC sheet attribution equivalence",
    "Rules and libraries outside the fixtures",
]


def sha256(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def build_release(root, temp):
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root, text=True).strip()
    archive = temp / "source.zip"
    subprocess.run(["git", "archive", "-o", archive, revision], cwd=root, check=True)
    with zipfile.ZipFile(archive) as source:
        source.extractall(temp / "source")
    binary = temp / ("kicad-blood.exe" if os.name == "nt" else "kicad-blood")
    subprocess.run(["blood", "build", "--release", "-o", binary], cwd=temp / "source", check=True)
    return revision, binary


def identity(tool, official=False):
    version = subprocess.check_output([tool, "version" if official else "--version"],
                                      text=True, timeout=30).strip()
    if official and version != VERSION:
        raise ValueError(f"Expected KiCad {VERSION}, got {version}")
    if not official and not version.startswith("kicad-blood "):
        raise ValueError(f"Expected kicad-blood, got {version}")
    return {"version": version, "sha256": sha256(tool)}


class Finding(NamedTuple):
    section: str
    code: str
    severity: str
    excluded: bool
    net: str
    ids: tuple


def finding(section, item, official):
    code = item["type"]
    severity = item["severity"]
    excluded = item.get("excluded", False)
    objects = item["items"]
    ids = tuple(sorted(obj["uuid"] for obj in objects))
    if not all(isinstance(v, str) and v for v in (code, severity, *ids)) or type(excluded) is not bool:
        raise ValueError(f"Invalid finding: {item}")
    net = ""
    if section == "unconnected_items" or code in ("track_dangling", "via_dangling"):
        if section == "unconnected_items" and len(ids) != 2:
            raise ValueError("Expected two endpoints for an open")
        if official:
            names = [re.search(r"\[(.+?)\]", obj["description"]) for obj in objects]
        elif section == "unconnected_items":
            names = [re.fullmatch(r"Missing connection on (.+)", item["description"])]
        else:
            names = [re.search(r"\((.+)\)$", item["description"])]
        if not names or not all(names) or len({m[1] for m in names}) != 1:
            raise ValueError(f"Ambiguous or absent net: {item}")
        net = names[0][1]
    return Finding(section, code, severity, excluded, net, ids)


def findings(report, drc, official, parity):
    if official and report["kicad_version"] != VERSION:
        raise ValueError(f"Expected KiCad {VERSION} report")
    if drc:
        sections = [("violations", report["violations"]), ("unconnected_items", report["unconnected_items"])]
        if parity or "schematic_parity" in report:
            sections.append(("schematic_parity", report["schematic_parity"]))
    else:
        if not report["sheets"]:
            raise ValueError("Missing ERC sheets")
        sections = [("erc", sheet["violations"]) for sheet in report["sheets"]]
    if any(not isinstance(items, list) for _, items in sections):
        raise ValueError("Expected arrays of findings")
    return sorted(finding(key, item, official) for key, items in sections for item in items)


def compare(name, reference, candidate, *, parity=False, required_pairs=(), candidate_is_kicad=False,
            copper_groups=()):
    groups = {uid: index for index, group in enumerate(copper_groups) for uid in group}
    def keys(items):
        return Counter(f._replace(ids=()) if f.section == "unconnected_items" and f.ids not in required_pairs
                       else f for f in items)

    result = {"case": name, "errors": []}
    sides = []
    for side, report, official in (("reference", reference, True), ("candidate", candidate, candidate_is_kicad)):
        items = findings(report, name.endswith("drc"), official, parity)
        sides.append(keys(items))
        result[side] = {"version": report["kicad_version"], "outcome": "findings" if items else "clean",
                        "findings": [i._asdict() for i in items]}
        opens = Counter(f.ids for f in items if f.section == "unconnected_items")
        if groups:
            for a, b in opens:
                if a not in groups or b not in groups or groups[a] == groups[b]:
                    result["errors"].append(f"{side}: open does not span the two copper groups: {a}, {b}")
        for pair in sorted(required_pairs):
            if opens[pair] != 1:
                result["errors"].append(f"{side}: expected one open for {pair}, found {opens[pair]}")
    expected, actual = sides
    result["missing"] = [f._asdict() for f in (expected - actual).elements()]
    result["extra"] = [f._asdict() for f in (actual - expected).elements()]
    return result


def passed(case):
    return not (case["missing"] or case["extra"] or case["errors"])


def display(case):
    print("PASS" if passed(case) else "FAIL", case["case"],
          f"{len(case['missing'])} missing, {len(case['extra'])} extra", flush=True)
    for kind in ("missing", "extra", "errors"):
        for detail in case[kind]:
            print(f"  {kind}: {detail}")


def run(tool, design, output, *, schematic=None, official=False, samples=None):
    drc = design.suffix == ".kicad_pcb"
    args = [tool, "pcb" if drc else "sch", "drc" if drc else "erc", "--severity-all",
            "--format", "json", "-o", output]
    if schematic:
        args.append("--schematic-parity")
        if not official:
            args.extend(["--sch", schematic])
    output.unlink(missing_ok=True)
    start = time.perf_counter_ns()
    subprocess.run([*args, design], check=True, stdout=subprocess.DEVNULL, timeout=600)
    if samples is not None:
        samples.append(time.perf_counter_ns() - start)
    return json.loads(output.read_bytes())


def portable(blood, kicad, revision=None):
    frozen = FIXTURES / f"kicad-{VERSION}.json"
    references = json.loads(frozen.read_bytes())
    cases = []
    result = {"blood": identity(blood), "frozen": {"version": VERSION, "sha256": sha256(frozen)},
              "tested": SCOPE, "untested": UNTESTED + ["Schematic parity, exports, fills and GazeKVM"],
              "cases": cases}
    if kicad:
        result["live"] = identity(kicad, True)
    samples = {}
    with tempfile.TemporaryDirectory() as temp:
        for variant in ("saved", "broken"):
            for op, suffix in (("drc", "pcb"), ("erc", "sch")):
                name = f"{variant}-{op}"
                saved = references[name]
                design = Path(temp) / f"{variant}.kicad_{suffix}"
                shutil.copyfile(FIXTURES / design.name, design)
                if sha256(design) != saved["sha256"] or saved["report"]["source"] != design.name:
                    raise ValueError(f"{name}: reference does not match fixture")
                samples[name] = {"kicad": [], "blood": []}
                tools = [("kicad", kicad), ("blood", blood)] if kicad else [("blood", blood)]
                for i in range(3 if revision else 1):
                    reports = {"kicad": saved["report"]}
                    for side, tool in tools:
                        reports[side] = run(tool, design, Path(temp) / f"{name}-{side}.json",
                                            official=side == "kicad", samples=samples[name][side])
                    if kicad:
                        check = compare("reference-" + name, saved["report"], reports["kicad"],
                                        candidate_is_kicad=True)
                        check["round"] = i + 1
                        cases.append(check)
                    case = compare(name, reports["kicad"], reports["blood"],
                                   copper_groups=saved["copper_groups"] if name == "broken-drc" else ())
                    case["input_sha256"] = saved["sha256"]
                    case["round"] = i + 1
                    cases.append(case)
                    tools.reverse()
    if revision:
        result["blood"]["commit"] = revision
        if result["blood"]["sha256"] != sha256(blood) or result["live"]["sha256"] != sha256(kicad):
            raise ValueError("Executable changed during comparison")
        if all(map(passed, cases)):
            result["performance"] = {
                "platform": platform.platform(), "processor": platform.processor(),
                "method": "Fresh CLI processes in KiCad/Blood, Blood/KiCad, KiCad/Blood order. Includes file I/O.",
                "samples_ns": samples,
                "median_ns": {name: {side: statistics.median(times) for side, times in pair.items()}
                              for name, pair in samples.items()},
            }
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--blood", type=Path)
    mode.add_argument("--measure", action="store_true", help="Build committed HEAD and time three live pairs")
    parser.add_argument("--kicad", type=Path, help="Recheck frozen reports and compare with this kicad-cli")
    parser.add_argument("--json", type=Path)
    args = parser.parse_args()
    if args.measure:
        if not args.kicad or not args.json or args.json.exists():
            parser.error("--measure requires --kicad and a fresh --json path")
        with tempfile.TemporaryDirectory() as root:
            revision, binary = build_release(FIXTURES.parents[2], Path(root))
            result = portable(binary, args.kicad.resolve(), revision)
    else:
        result = portable(args.blood.resolve(), args.kicad.resolve() if args.kicad else None)
    for case in result["cases"]:
        display(case)
    print("Untested:", *result["untested"], sep="\n  ")
    result["passed"] = all(map(passed, result["cases"]))
    if args.json:
        args.json.write_text(json.dumps(result, indent=2) + "\n", encoding="utf8")
    return int(not result["passed"])


if __name__ == "__main__":
    raise SystemExit(main())
