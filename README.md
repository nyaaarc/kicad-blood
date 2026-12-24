# kicad-blood

A headless toolkit for reading, checking and editing KiCad designs in Blood.

[![Blood 0.0.22](https://img.shields.io/badge/Blood-0.0.22-b42336)](workspace.blood)
![Status: pre-alpha](https://img.shields.io/badge/status-pre--alpha-d97706)
[![License: MITNC-1.1](https://img.shields.io/badge/License-MITNC--1.1-red.svg)](LICENSE)
[![GitHub repository](https://img.shields.io/badge/GitHub-nyaaarc%2Fkicad--blood-24292f?logo=github)](https://github.com/nyaaarc/kicad-blood)

> [!WARNING]
> **Experimental, AI-assisted clean-room rewrite.** This project was built rapidly with Blood 0.0.22, itself an early pre-alpha language with no stability guarantees. Expect breaking changes, unsupported KiCad edge cases and bugs.

> [!CAUTION]
> **Do not manufacture blindly.** Gerber X2, Excellon drill, IPC-D-356, STEP, BOM/CPL, DRC and ERC outputs have not been validated on fabricated hardware or certified for byte-for-byte parity with upstream KiCad across all boards.
> **Before sending a board to a fab**, inspect the fabrication files in an independent CAM viewer. Cross-check the exports and rerun DRC and ERC in official KiCad.

> [!NOTE]
> **No affiliation.** This independent project has no affiliation with or endorsement from the KiCad Project or Anomaly.

## What is kicad-blood?

The [unified CLI](packages/cli) reads KiCad boards, schematics and project settings. Run design rule checks (DRC) and electrical rule checks (ERC), generate fabrication files, or render a preview without starting a GUI. The same executable serves KiCad IPC and Model Context Protocol (MCP) clients over standard I/O.

## Quick start

On Windows x64, install [Blood 0.0.22](https://github.com/anomalyco/blood/releases), [LLVM with Clang](https://github.com/llvm/llvm-project/releases) and the Visual Studio C++ Build Tools with the Windows SDK and linker. Open Developer PowerShell at the repository root. Adjust the paths for your installation.

```powershell
$env:Path = "$env:LOCALAPPDATA\Programs\Blood\bin;$env:LOCALAPPDATA\Programs\LLVM\bin;$env:Path"
blood --version
clang --version
blood check
blood test
blood lint
blood build --release -o kicad-blood.exe
.\kicad-blood.exe --help
```

Replace the example filenames with your own. Use the root sheet for a hierarchical schematic.

```powershell
$board = ".\example.kicad_pcb"
$sheet = ".\example.kicad_sch"
$project = ".\example.kicad_pro"

.\kicad-blood.exe sexpr check $sheet
.\kicad-blood.exe sexpr stats $board
.\kicad-blood.exe pcb info $board
.\kicad-blood.exe pcb drc $board --project $project --format json
.\kicad-blood.exe sch info $sheet
.\kicad-blood.exe sch erc $sheet --project $project
.\kicad-blood.exe pcb export gerbers $board -o .\gerbers
.\kicad-blood.exe pcb export drill $board -o .\drill
.\kicad-blood.exe pcb export png $board --width 1600 --height 1200 -o .\preview.png
.\kicad-blood.exe sch export bom $sheet --format csv -o .\bom.csv
.\kicad-blood.exe bench $board
```

Reports default to standard output. Exports default to files beside the input, and editing commands default to new files. Use `-o` to choose the destination. For custom board rules, add `--dru .\example.kicad_dru` to `pcb drc`.

| Command | Other workflows |
| --- | --- |
| `pcb` | Fill zones, route tracks, import a Specctra SES session, or export IPC-D-356, DSN, STEP, placements, SVG and fabrication ZIPs. |
| `sch` | Annotate symbols, export netlists and SPICE decks, or render an individual sheet to SVG or PNG. |
| `import` | Convert an EAGLE or EasyEDA file with `import eagle .\input.brd -o .\converted.kicad_pcb` or `import easyeda .\input.json -o .\converted.kicad_pcb`. |
| `sexpr` | Use `sexpr check FILE` for syntax only and `sexpr stats FILE` for byte count, node counts and nesting depth. The [kicad_pro](packages/kicad_pro) package handles project JSON. |
| `ipc`, `mcp` | Serve automation clients over standard I/O. See [Automation](#automation). |
| `bench` | Time the board pipeline on a local `.kicad_pcb` file. |

`sexpr stats` counts each list, atom and quoted string as one node. The outer list has depth 1. Syntax errors include the path and one-based line and column.

### Automation

Choose one of these commands for your client session.

```powershell
.\kicad-blood.exe ipc serve --project .\example.kicad_pcb
.\kicad-blood.exe ipc serve --json --project .\example.kicad_pcb
.\kicad-blood.exe mcp serve --output-root .\out
```

- **KiCad IPC** implements a subset of the API using varint-framed protobuf. The optional `--json` mode accepts one command per line. `SaveDocument` writes the open document back to disk.
- **MCP** exposes 25 live tools. Open a design with `kicad_open_project`, inspect nets and items, edit tracks and vias, run checks, render previews or export files. Use `kicad_commit_transaction` to group and commit edits, then `kicad_save_project` to persist them to the open design.
- **File safety** applies separately to exports and saves. Give MCP tools a relative output name such as `preview.svg`. Exports and renders stay under the output root (default `out/` beside the design) and cannot overwrite KiCad design files. Output paths reject `fp-lib-table`, `sym-lib-table`, DOS short names and extensions beginning with `.kic`. An explicit save updates the open source file. Work on a copy when testing edits.

### Optional fixtures

[The independent .NET scanner](scripts/test-real.ps1) compares CLI counts against boards and schematics in a directory. Supply at least one of each. For project JSON round trips, `kicad_pro` checks every regular `*.kicad_pro` file directly inside `KICAD_BLOOD_FIXTURE_DIR`. The CLI smoke test discovers every `*.kicad_pcb`, and the schematic tests round-trip `*.kicad_sch` and `libs/*.kicad_sym` in that directory. The self-contained tests run without this variable.

```powershell
.\scripts\test-real.ps1 -Directory .\example-project
$env:KICAD_BLOOD_FIXTURE_DIR = (Resolve-Path .\example-project).Path
blood test packages/kicad_pro packages/cli packages/sch
```

## Measured benchmarks

The table shows median times from five `kicad-blood bench` runs on one Windows machine using a Blood 0.0.22 release build. The 4.34 MB 4-layer reference board has 262 footprints, 958 pads, 2,345 tracks, 513 vias and 43 zones. The ERC row comes from an earlier, separate measurement on the associated schematic. Times vary with hardware and design complexity.

| Operation | Workload or output | Time |
| --- | --- | ---: |
| PCB parse | 4,344,578 bytes | 20.8 ms |
| DRC | Full board, 0 findings | 48.4 ms |
| Gerber X2 | 11 layers | 19.1 ms |
| Excellon drill | 2 files | 9.3 ms |
| IPC-D-356 | 135,675 bytes | 9.4 ms |
| STEP AP214 | 3.2 MB | 9.6 ms |
| SVG | 1.83 MB | 4.5 ms |
| PNG | 1600 × 1200 pixels | 33.2 ms |
| Pick-and-place (CPL) | 10.6 KB | 0.20 ms |
| GUI tessellation | 344,804 triangles | 64.3 ms |
| ERC | 8 sheets, 1,150 pins | 4 ms |

## Workspace architecture

The [root executable](src/app.blood) supplies host capabilities to `kicad-cli`. The 20 packages below separate file formats, analysis, output and integration. The [architecture guide](ARCHITECTURE.md) covers direct dependencies, ownership and input limits.

| Package | Role | What it does |
| --- | --- | --- |
| [geom](packages/geom) | Foundation | Converts decimal lengths to integer nanometers and provides grid transforms and exact distance tests. |
| [sexpr](packages/sexpr) | Foundation | Parses S-expressions, preserves source bytes and writes canonical text. |
| [kicad_pro](packages/kicad_pro) | Format | Reads and writes project JSON, resolves net classes and evaluates custom rules. |
| [pcb](packages/pcb) | Format | Reads and writes boards and footprints, queries connectivity and edits tracks, vias and footprints. |
| [sch](packages/sch) | Format | Reads and writes schematics and symbol libraries, resolves sheet hierarchies and extracts netlists. |
| [importers](packages/importers) | Format | Imports EAGLE and EasyEDA designs, exports Specctra DSN and reads SES routing sessions. |
| [drc](packages/drc) | Analysis | Checks copper clearance, drills, keepouts and connectivity. Emits JSON and text reports. |
| [erc](packages/erc) | Analysis | Checks pin conflicts, missing drivers and symbol references. Emits JSON and text reports. |
| [zone](packages/zone) | Board editing | Fills copper zones with clearances, thermal reliefs, hatching and island filtering. |
| [router](packages/router) | Board editing | Builds ratsnests, routes on a multilayer grid and tunes trace lengths. |
| [spice](packages/spice) | Simulation | Writes SPICE decks and solves supported DC, AC and transient analyses. |
| [gerber](packages/gerber) | Fabrication | Generates Gerber X2, Excellon drill files and IPC-D-356 test netlists. |
| [step](packages/step) | Mechanical | Writes STEP AP214 assemblies with board outlines, cutouts, drills and component bodies. |
| [bom](packages/bom) | Assembly | Groups parts and exports bills of materials, placement files, netlists and ZIP archives. |
| [svg](packages/svg) | Rendering | Renders board and schematic scenes to SVG and PNG. |
| [gui](packages/gui) | Viewport | Provides picking, snapping, editing, undo and triangle meshes for a host window. |
| [ipc_mcp](packages/ipc_mcp) | Protocols | Handles IPC messages, MCP tool schemas and session transactions. |
| [bridge_pcb](packages/bridge_pcb) | Integration | Maps board and project data to DRC, zone filling, routing, fabrication and rendering inputs. |
| [bridge_sch](packages/bridge_sch) | Integration | Maps sheet hierarchies and project data to ERC, BOM, SPICE and rendering inputs. |
| [cli](packages/cli) | Integration | Dispatches `pcb`, `sch`, `import`, `ipc`, `mcp`, `bench` and `sexpr`. Connects protocol sessions to real files and engines. |

## Roadmap and current limits

- **Pad geometry.** The parser rejects boards containing KiCad 9 non-uniform per-layer `padstack` definitions or chamfered pads. It never silently flattens these shapes.
- **Knockout text.** Plots show plain text strokes without the inverted cutout box.
- **Zone clearance.** `pcb fill-zones` honors project netclass clearances. DRC checks custom `.kicad_dru` zone-clearance rules, but the zone filler does not apply them.
- **KiCad compatibility.** Expand comparisons of round trips, rule reports and fabrication files across more designs. A successful syntax check alone cannot establish connectivity or manufacturability.
- **Automation.** Extend IPC command coverage and test saved edits by reopening designs in KiCad. Check [input limits](ARCHITECTURE.md#input-and-output-boundaries) before processing large hierarchies.
- **Interactive editor.** The [viewport](packages/gui/HOST.md) needs a window and rendering host. Interactive track placement does not enforce clearances or avoid obstacles.

## License

Copyright (c) 2026 nyaaarc

kicad-blood is source-available under `MITNC-1.1`. The [LICENSE](LICENSE) grants permissive MIT-style rights to non-Excluded parties, subject to its notice and redistribution requirements. Its exclusions make it incompatible with the GPL and the OSI Open Source Definition.
