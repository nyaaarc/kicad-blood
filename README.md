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

The [CLI](packages/cli) checks KiCad S-expression syntax and reports node counts and nesting depth for boards and schematics. The rest of the workspace exposes libraries for design tools and a separate server for agent-driven workflows.

- **Exact geometry.** Blood's signed 64-bit integers store coordinates in nanometers. The core compares squared distances as exact fractions and uses no `unsafe` code in [geometry](packages/geom) or [parsing](packages/sexpr).
- **Fast agent sessions.** The [automation package](packages/ipc_mcp) includes a Model Context Protocol (MCP) server over standard I/O and a subset of the KiCad IPC API. Agents can query items and group edits into transactions in memory.
- **Headless startup.** The native executable needs no GUI. A fresh in-process IPC session can answer its first Ping in under a millisecond. The [cold Windows launch](#measured-early-benchmarks) took 5.7 ms to return the first reply.

## Quick start

On Windows x64, install [Blood 0.0.22](https://github.com/anomalyco/blood/releases), [LLVM with Clang](https://github.com/llvm/llvm-project/releases) and the Visual Studio C++ Build Tools with the Windows SDK and linker. Open Developer PowerShell at the repository root. Adjust the paths for your installation.

```powershell
$env:Path = "$env:LOCALAPPDATA\Programs\Blood\bin;$env:LOCALAPPDATA\Programs\LLVM\bin;$env:Path"
blood --version
clang --version
blood check
blood test
blood build --release -o kicad-blood.exe
.\kicad-blood.exe --version
```

Replace the example paths with your own design files.

```powershell
.\kicad-blood.exe sexpr check .\example.kicad_sch
.\kicad-blood.exe sexpr stats .\example.kicad_pcb
```

`check` verifies syntax only. `stats` counts each list, atom and quoted string as one node. The outer list has depth 1. Project files (`.kicad_pro`) use JSON and belong to [`kicad_pro`](packages/kicad_pro).

Syntax errors include the path and one-based line and column. Exit codes are `0` for success, `1` for invalid input or I/O failure and `2` for incorrect usage.

To compare the CLI counts with an independent .NET scanner, point [the optional test script](scripts/test-real.ps1) at a directory containing both a board and a schematic. It reads the designs without modifying them.

```powershell
.\scripts\test-real.ps1 -Directory .\example-project
```

The optional `custom-kvm` integration tests use `KICAD_BLOOD_FIXTURE_DIR`. Set it to the directory containing the matching `custom-kvm.kicad_pro`, `custom-kvm.kicad_pcb`, `custom-kvm.kicad_sch`, child sheets and `libs/custom_kvm.kicad_sym`. Each test skips its external checks when the variable is unset or its files are missing. The in-memory tests always run.

## Measured early benchmarks

These timings come from one Windows machine running Blood 0.0.22. Each row measures a specific operation. Only the last row includes launching a process.

| Operation | Workload | Time |
| --- | --- | ---: |
| S-expression parse | `custom-kvm.kicad_pcb` · 4.34 MB · 638,888 nodes | 16.66 ms median |
| [SVG/PNG renderer](packages/svg) | 1024 × 768 sample schematic, including PNG encoding · 10 release runs | 6.6 ms mean |
| [Minimum spanning tree ratsnest](packages/router/src/benchmarks.blood) | 128 terminals | 33 µs |
| [PathFinder breakout](packages/router/src/benchmarks.blood) | 6 nets on a four-layer grid | 21.4 ms |
| [IPC Ping](packages/ipc_mcp/src/bench.blood) | New in-process session, request decoding and reply encoding | 199 ns |
| IPC Ping, cold launch | Windows process launch to first reply | 5.7 ms |

## Workspace architecture

The [root executable](src/app.blood) passes arguments and host capabilities to `kicad-cli`. Its dependency chain is `cli` → `sexpr` → `geom`. **Library** means the package exposes Blood functions for callers. It does not imply a matching CLI command.

| Package directory | Status | What it does |
| --- | --- | --- |
| [`sexpr`](packages/sexpr) | CLI core | Parses S-expressions, preserves source bytes and writes canonical text. |
| [`geom`](packages/geom) | CLI core | Converts millimeters to nanometers and provides grid transforms and exact distance tests. |
| [`kicad_pro`](packages/kicad_pro) | Library | Reads and writes project JSON, resolves net classes and evaluates custom rules. |
| [`pcb`](packages/pcb) | Library | Reads and writes boards and footprints, queries connectivity and edits tracks, vias and footprints. |
| [`sch`](packages/sch) | Library | Reads and writes schematics and symbol libraries, resolves sheet hierarchies and extracts netlists. |
| [`drc`](packages/drc) | Library | Checks copper clearance, drills, keepouts and connectivity. Emits JSON and text reports. |
| [`erc`](packages/erc) | Library | Checks pin conflicts, missing drivers and symbol references. Emits JSON and text reports. |
| [`gerber`](packages/gerber) | Library | Generates Gerber X2, Excellon drill files and IPC-D-356 test netlists. |
| [`step`](packages/step) | Library | Writes STEP assemblies with board outlines, cutouts, drills and component bodies. |
| [`svg`](packages/svg) | Library | Renders board and schematic scenes to SVG and PNG. |
| [`zone`](packages/zone) | Library | Fills copper zones with clearances, thermal reliefs, hatching and island filtering. |
| [`router`](packages/router) | Library | Builds ratsnests, routes on a multilayer grid and tunes trace lengths. |
| [`bom`](packages/bom) | Library | Groups parts and exports bills of materials, placement files, netlists and ZIP archives. |
| [`spice`](packages/spice) | Library | Writes SPICE decks and solves supported circuits for DC operating points, AC sweeps and transients. |
| [`importers`](packages/importers) | Library | Imports EAGLE and EasyEDA designs, exports Specctra DSN and reads SES routing sessions. |
| [`ipc_mcp`](packages/ipc_mcp) | Standalone server | Handles MCP and KiCad IPC requests against an in-memory session. |
| [`gui`](packages/gui) | Viewport prototype | Provides picking, snapping, editing, undo and triangle meshes for a host window. |
| [`cli`](packages/cli) | Root CLI | Implements `version`, `--version`, `sexpr check` and `sexpr stats`. |

See [Architecture](ARCHITECTURE.md) for the parser's ownership model, geometry contracts and instructions for adding packages.

## Roadmap and current limits

- **CLI integration.** Connect the board and schematic readers to the checkers, renderers and exporters. A successful `sexpr check` says nothing about schema validity, connectivity or manufacturability.
- **Agent workflows.** Connect the server to real design files and the package implementations. Opening a path currently records it in memory, and saving creates an in-memory snapshot. Some advertised tools still lack a backend.
- **Interactive editor.** The [viewport](packages/gui/HOST.md) needs a window and rendering host. Interactive track placement does not enforce clearances or avoid obstacles.
- **KiCad parity.** Build a regression suite comparing round trips, rule reports and fabrication outputs with official KiCad across a wider range of designs.

## License

Copyright (c) 2026 nyaaarc

kicad-blood is source-available under `MITNC-1.1`. The [LICENSE](LICENSE) grants permissive MIT-style rights to non-Excluded parties, subject to its notice and redistribution requirements. Its exclusions make it incompatible with the GPL and the OSI Open Source Definition.
