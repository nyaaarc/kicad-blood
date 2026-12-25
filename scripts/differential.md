# Differential checks and timing

Use Python 3.11 or later from the kicad-blood checkout. The first two commands need only the standard library and a built executable. CI runs these checks on Windows and Linux.

```powershell
python -B -m unittest discover -s scripts -p test_differential.py
python -B scripts/differential.py --blood .\kicad-blood.exe --json frozen.json
$cli = Join-Path $env:KICAD_BIN 'kicad-cli.exe'
python -B scripts/differential.py --blood .\kicad-blood.exe --kicad $cli --json live.json
python -B scripts/differential.py --measure --kicad $cli --json timings.json
```

Use the actual executable paths on other platforms. Set `KICAD_BIN` to the KiCad 9.0.7 binary directory for live runs. The live check compares KiCad to the [recorded reports](fixtures/differential/kicad-9.0.7.json) and Blood to live KiCad. To reproduce the references, run `kicad-cli pcb drc` or `kicad-cli sch erc` with `--severity-all --format json -o REPORT INPUT` on each [input](fixtures/differential). The reference file includes the SHA-256 of each input. Review any reference change against the live output and the intended fault.

| Fixture | Expected outcome |
| --- | --- |
| Saved PCB | Two connected copper loops, clean |
| Broken PCB | Bridge shortened by 5 mm, one dangling track warning and one open on SIG with an endpoint in each loop's copper group |
| Saved schematic | Empty root sheet, clean |
| Broken schematic | One isolated SIG label, one dangling label error |

The checker compares multisets of rule codes, sections, severities, exclusions, affected UUIDs and dangling track/via nets. An absent exclusion means false. Different items can represent the same disconnected groups, so opens compare by net, rule, severity, exclusion and multiplicity. The JSON retains both sets of endpoint IDs and lists missing and extra findings separately. A successful process must also produce a parseable report. Any mismatch, missing output, failed command or wrong KiCad version fails the run.

`--measure` requires Git and the pinned Blood compiler. It builds an archive of committed HEAD in a temporary directory, excluding local changes. Each case gets three pairs of fresh CLI processes in alternating order. Timing includes startup and file I/O. The report identifies the source commit, tool versions, executable hashes, inputs, tested properties and gaps. Any difference in any round suppresses the entire performance section. These small cases measure checker startup and execution only. They do not estimate the GazeKVM workload or validate fabrication, exports, global libraries or arbitrary designs.

## GazeKVM replay

The project-specific replay needs the separate hardware-projects history and its scripts. It is optional for public CI. From that checkout, set `KICAD_BLOOD_ROOT` to this checkout if they are not siblings. Use the matching KiCad Python with pcbnew and wx, defaulting to Python in `KICAD_BIN`. The full workload also needs the libraries, fonts and models used by the original project.

```powershell
$scripts = 'custom-kvm/hardware/scripts'
uv run "$scripts/check_replay_reports.py" --kicad $cli --json checks.json
uv run "$scripts/test_compare_replay_exports.py"
uv run "$scripts/check_replay_exports.py"
uv run "$scripts/check_replay_exports.py" a22a184-mirror c388341-mirror e57086e-mirror f9c982f-mirror
uv run "$scripts/replay_session_benchmark.py" --measure --out new.json --csv new.csv
```

For offline diagnosis, replace `--kicad $cli` with `--reports DIR` containing the 14 official `<revision>-<operation>.json` files. Only live reports qualify for new measurements. Eight DRC cases include schematic parity. Six ERC cases include missing project footprints and a seeded label and pin fault. The altered Rev 2.0 board must have the four specific point-contact opens as well as the audited net counts. The saved and altered Rev 1.01 boards must retain both [measured clearance shortfalls](https://github.com/nyaaarc/kicad-blood/issues/5). KiCad 9.0.7 accepts both, so strict checks currently fail on those two fixtures.

A fresh measurement builds committed HEAD and writes `new.checks.json` before timing. Any checker discrepancy stops the replay before generating timing JSON or CSV. Each successful timed pair must also pass its checker or export comparator before the next round. The export scope covers 34 jobs with limits recorded per format. The four fill jobs check nonempty output only. KiCad-only work, rejected commands and the historical crash remain outside the comparison. Reconstructed call weights and representative inputs do not recreate every intermediate edit.

Omit `--measure` and `--out` to verify and replot the original e3ead69 archive. Only that pinned dataset can use the historical chart and captions. Current measurements require fresh output paths and include the measured commit and binary hashes. The historical 41.5× estimate predates this gate.

### Export audit

Set `BLOOD` to the executable under test for the standalone export checks. The [ca5eaa0](https://github.com/nyaaarc/kicad-blood/commit/ca5eaa0) build passed 13 of 34 comparisons against KiCad 9.0.7. The checks cover netlist membership, placements, plated and unplated drill hits and slots, and DSN routing data. The DSN audit includes 1,777 pad shapes, 4,444 outlines, 3,228 segments and 1,018 vias. It records which vertices match only at KiCad's output precision. It does not run a downstream router.

Gerbonara and Clipper compose dark and clear exposures before comparing geometry on a 1 nm grid with a 100 nm curve approximation target. All 16 copper, eight mask and eight paste images had zero symmetric difference. All four Gerber sets failed because [the eight finished legends differ](https://github.com/nyaaarc/kicad-blood/issues/27). All 17 standard SVG pairs and four additional mirrored pairs still have [coverage differences](https://github.com/nyaaarc/kicad-blood/issues/28) when rasterized at 20 pixels/mm. This test can detect missing artwork but cannot distinguish every geometric difference from font rendering or antialiasing.
