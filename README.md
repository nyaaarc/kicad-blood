# kicad-blood

> [!WARNING]
> **kicad-blood is deprecated. Use [Backplane-eCAD](https://github.com/BackplaneWorks/Backplane-eCAD) instead.**
>
> This was only ever an interim solution while [Backplane](https://github.com/BackplaneWorks/Backplane) finished their own Blood implementation. Theirs is now available and also works with KiCad files. Get it from the [releases page](https://github.com/BackplaneWorks/Backplane-eCAD/releases), or in Backplane under **Settings → Labs → Backplane-eCAD**. It is still labelled experimental, so keep regular KiCad installed for production boards.

[![Blood 0.0.22](https://img.shields.io/badge/Blood-0.0.22-b42336)](workspace.blood)
[![License: MITNC-1.1](https://img.shields.io/badge/License-MITNC--1.1-red.svg)](LICENSE)

Check KiCad boards and schematics (including schematic parity and project/global footprint libraries), inspect placed footprints, edit and fill copper, raytrace 3D board PNGs, plot flat or mirrored SVGs, multi-sheet schematic PDFs and symbol SVGs, and export fabrication and Specctra DSN files without opening a GUI. One executable provides a CLI, a 25-tool MCP server and KiCad IPC.

[Differential checks](scripts/differential.md) · [GazeKVM session replay](#gazekvm-session-replay) · [350 matched calls and retries](assets/session-replay.csv) · [Limits](#limits)

Follow-up work on GazeKVM fixed the four point-contact opens ([#1](https://github.com/nyaaarc/kicad-blood/issues/1)), closed the render, PDF, SVG, library, DSN and differential-gate enhancements ([#10](https://github.com/nyaaarc/kicad-blood/issues/10)–[#17](https://github.com/nyaaarc/kicad-blood/issues/17)) and unused copper ring fixes ([#25](https://github.com/nyaaarc/kicad-blood/issues/25), [#26](https://github.com/nyaaarc/kicad-blood/issues/26)), and produced a current Rev 3.0 zone refill that passes both KiCad 9.0.7 and Blood DRC without KiCad refilling it (the checked-in board predates those fixes). Open limits remain: strict export checks pass 13 of 34 cases against KiCad 9.0.7 (copper, mask and paste Gerbers match, while [silkscreen legends](https://github.com/nyaaarc/kicad-blood/issues/27) and [SVG coverage](https://github.com/nyaaarc/kicad-blood/issues/28) still differ), [legacy filled zones](https://github.com/nyaaarc/kicad-blood/issues/29) can diverge on load, [3D model coverage](#limits) is partial (common VRML meshes and supported STEP faces), and two measured 0.149802 mm [Rev 1.01 clearances](https://github.com/nyaaarc/kicad-blood/issues/5) still differ from KiCad and block a new GazeKVM timing run.

<p align="center">
  <img src="assets/benchmarks-per-job.png" alt="KiCad's CLI, rewritten in Blood — per-job linear speed comparison against KiCad 9.0.7" width="49%" />
  <img src="assets/benchmarks-linear.png" alt="33.5 s in KiCad, 0.8 s in Blood — global linear time scale comparison" width="49%" />
</p>

*Charts show historical timings from an earlier Rev 3.0 build (`fd3289f`, without external library DRC). Existing speed numbers remain tied to their measured historical builds (`fd3289f` and the `e3ead69` session replay) and their recorded limitations; see [Measured benchmarks](#measured-benchmarks), [differential checks](scripts/differential.md) and [Limits](#limits).*

> [!NOTE]
> kicad-blood is a pre-alpha clean-room rewrite in Blood 0.0.22, unaffiliated with KiCad or Anomaly. Before ordering boards, always inspect fabrication exports in an independent CAM viewer and cross-check the design and rule reports in official KiCad.

## Install

**macOS / Linux**

```sh
curl -fsSL https://raw.githubusercontent.com/nyaaarc/kicad-blood/main/scripts/install.sh | sh
```

**Windows (PowerShell)**

```powershell
irm https://raw.githubusercontent.com/nyaaarc/kicad-blood/main/scripts/install.ps1 | iex
```

The [shell](scripts/install.sh) and [PowerShell](scripts/install.ps1) installers verify release downloads and fall back to a source build if the release asset is missing. Open a new terminal if needed, then run `kicad-blood --version`.

### From source

On Linux, macOS or Windows, install [Blood 0.0.22](https://github.com/anomalyco/blood/releases), [LLVM with Clang](https://github.com/llvm/llvm-project/releases) and your platform's linker. On Windows, use Developer PowerShell with the Visual Studio C++ Build Tools and Windows SDK.

```sh
git clone https://github.com/nyaaarc/kicad-blood.git
cd kicad-blood
blood build --release
```

Put the resulting executable on your `PATH` and run `kicad-blood --help`.

## Use with AI Agents (MCP & Skill)

Give your AI agent [this repo URL](https://github.com/nyaaarc/kicad-blood) or [llms.txt](llms.txt) to install, register MCP, and run KiCad workflows automatically. Install the [portable skill](skills/kicad-blood/SKILL.md) with `npx skills add nyaaarc/kicad-blood` or copy its directory into your agent's skills folder.

Choose one setup method. The client starts the server over standard I/O.

**Claude Code**

```sh
claude mcp add kicad-blood -- kicad-blood mcp serve
```

**Codex CLI**

```sh
codex mcp add kicad-blood -- kicad-blood mcp serve
```

**Cursor, Claude Desktop and other `mcpServers` clients** — merge this entry into your JSON configuration.

```json
{
  "mcpServers": {
    "kicad-blood": { "command": "kicad-blood", "args": ["mcp", "serve"] }
  }
}
```

[OpenCode](https://opencode.ai/docs/mcp-servers/) uses its own configuration. Run `opencode mcp add kicad-blood -- kicad-blood mcp serve`.

Restart the client and check that `kicad_open_project` is available. If the client cannot find `kicad-blood`, use the executable's absolute path in the server command.

## Check a design

Run these commands in a project directory, replacing `example` with your design's name. Use the root schematic for electrical rule checking (ERC).

```sh
kicad-blood pcb info example.kicad_pcb
kicad-blood pcb drc example.kicad_pcb --project example.kicad_pro --format json -o drc.json
kicad-blood sch erc example.kicad_sch --project example.kicad_pro --format json -o erc.json
kicad-blood pcb export png example.kicad_pcb --width 1600 -o board.png
kicad-blood sch export png example.kicad_sch --width 1600 -o sheet.png
```

A successful exit means the check ran. Review `violations` and `unconnected_items` in the design rule check (DRC) report and `sheets[].violations` in the ERC report. Inspect the previews, then package the saved board with a schematic-derived bill of materials.

```sh
kicad-blood pcb export fab-zip example.kicad_pcb --sch example.kicad_sch -o example-fab.zip
```

## CLI reference

Prefix each line with `kicad-blood`. Brackets mark optional arguments and `|` separates alternatives. The first format or theme listed is the default.

```text
--help | -h | --version | version
sexpr check FILE
sexpr stats FILE
bench BOARD

pcb info BOARD
pcb inspect-footprint BOARD --ref REF [--project PRO] [-o JSON]
pcb render BOARD [-o PNG] [--width PX] [--height PX] [--side top|bottom|front|back|left|right]
    [--quality basic|high] [--background transparent|opaque] [--perspective] [--zoom N]
    [--rotate X,Y,Z] [--pan X,Y,Z] [--pivot X,Y,Z] [--model-dir DIR]
    [--light-top N] [--light-bottom N] [--light-side N] [--light-camera N] [--light-side-elevation DEGREES]
pcb drc BOARD [--project PRO] [--dru DRU] [--sch ROOT] [--severity-all] [--schematic-parity] [--format report|json] [-o FILE]
pcb fill-zones BOARD [--project PRO] [-o BOARD]
pcb route BOARD [--project PRO] [--net NAME] [--allow-partial] [-o BOARD]
pcb import ses BOARD SESSION [-o BOARD]
pcb export gerbers BOARD [--layers F.Cu,B.Cu,...] [--subtract-soldermask] [-o DIR]
pcb export drill BOARD [-o DIR]
pcb export ipc356 BOARD [-o FILE]
pcb export dsn BOARD [--project PRO] [-o FILE]
pcb export step BOARD [--board-only] [-o FILE]
pcb export pos BOARD [--format ascii|csv|jlcpcb] [-o FILE]
pcb export svg BOARD [--theme dark|classic|bw|fab-top|fab-bottom] [--layers L1,L2,...] [-o FILE]
    [--mirror] [--mode-single] [--page-size-mode 2] [--exclude-drawing-sheet]
pcb export png BOARD [--theme dark|classic|bw|fab-top|fab-bottom] [--layers L1,L2,...] [--width PX] [--height PX] [-o FILE]
pcb export fab-zip BOARD [--sch ROOT] [-o FILE]

sch info ROOT
sch erc ROOT [--project PRO] [--severity-all] [--format report|json] [-o FILE]
sch annotate ROOT [-o ROOT]
sch export bom ROOT [--format csv|jlcpcb|json|md|html] [-o FILE]
sch export netlist ROOT [--format kicad|xml] [-o FILE]
sch export spice ROOT [-o FILE]
sch export pdf ROOT [-o FILE]
sch export svg SHEET [-o FILE]
sch export png SHEET [--width PX] [--height PX] [-o FILE]
sym export svg LIBRARY [-o DIR] [--symbol NAME] [--theme classic|dark|bw]
    [--black-and-white] [--include-hidden-pins] [--include-hidden-fields]

import eagle FILE -o BOARD
import easyeda FILE -o BOARD
ipc serve [--json] [--project FILE]
mcp serve [--output-root DIR]
```

- `BOARD` is a `.kicad_pcb`, `ROOT` is the hierarchy's root `.kicad_sch` and `SHEET` is one `.kicad_sch`. `SESSION` is a Specctra `.ses` file.
- Checks discover same-stem project settings (`.kicad_pro`) and board DRC rules (`.kicad_dru`). Use `--project` and `--dru` to override their paths.
- Reports go to stdout by default. Exports go beside the input except for symbol SVGs, which default to the working directory. Edits default to new files. Gerbers and drill use directories. Both top-level imports require `-o`.
- `pcb inspect-footprint` returns JSON with the placed footprint, library geometry in mm and a comparison status. Check `status` when `matches` is null. The project table takes precedence over the global table. Set `KICAD_BLOOD_FP_LIB_TABLE` to an absolute path to select a global table.
- `pcb render` raytraces a PNG at the requested dimensions. Set `--model-dir` to the directory containing the KiCad `.3dshapes` folders. Check stderr for skipped models. For a flat plot, use `pcb export png` or `pcb export svg`. SVG page mode 2 crops to the board area.
- `sch export pdf` follows the hierarchy from the root. `sym export svg` accepts a `.kicad_sym` library and writes one SVG per unit and body style.
- `pcb export gerbers --subtract-soldermask` clears each side's mask openings from that side's silkscreen, even when exporting just the legend. Without the option, the silkscreen remains untrimmed.
- `sexpr check` checks syntax only. `sexpr stats` reports bytes, node counts and depth. `bench` times the board pipeline.

## Automation

```sh
kicad-blood mcp serve --output-root ./out
kicad-blood ipc serve --project example.kicad_pcb
kicad-blood ipc serve --json --project example.kicad_pcb
```

- **MCP** — Open a design with `kicad_open_project`. Use `kicad_commit_transaction` to begin, commit or roll back board edits. A commit updates the live session. Check and render it before `kicad_save_project` writes the open file. See [all 25 tools and arguments](llms.txt).
- **MCP outputs** — Pass relative names such as `preview.png`. Exports and renders stay under `--output-root` (default `out/` beside the design). The server rejects traversal, unsafe aliases, extensions starting with `.kic`, `fp-lib-table` and `sym-lib-table`. Explicit saves write back to the design.
- **KiCad IPC** — The server implements a subset of the API using varint-framed protobuf over standard I/O. `--json` accepts one command per line. `SaveDocument` persists changes.

## Measured benchmarks

### GazeKVM session replay

How much time went into repeated checks while building one board? The original GazeKVM 1.0–2.1 session included 51 routing runs, four extra repair cycles and seven pour-width trials. Of 485 reconstructed EDA launches, 350 had counterparts in both tools.

| Estimated serial runtime | Calls | KiCad 9.0.7 | kicad-blood [e3ead69](https://github.com/nyaaarc/kicad-blood/commit/e3ead69) | Ratio |
| --- | ---: | ---: | ---: | ---: |
| DRC with schematic parity | 66 | 2,206.74 s | 16.21 s | 136.1× |
| Other matched operations | 284 | 355.94 s | 45.58 s | 7.8× |
| **All matched operations** | **350** | **2,562.68 s** | **61.79 s** | **41.5×** |

**The measured build missed four real opens.** On an altered Rev 2.0 board, three track pairs and one track-to-pad contact touched at a single point. KiCad reported 23 opens and Blood reported 19. Adding 1 µm of overlap at any one contact reduced KiCad's count to 22. Overlapping all four reduced it to 19. Both tools reported zero on the saved board. [Investigation and regression tests](https://github.com/nyaaarc/kicad-blood/issues/1).

Other differences included [extra zone findings](https://github.com/nyaaarc/kicad-blood/issues/4), [missing footprint warnings](https://github.com/nyaaarc/kicad-blood/issues/7) and [lower severity for dangling labels](https://github.com/nyaaarc/kicad-blood/issues/8). [Export contents can differ](https://github.com/nyaaarc/kicad-blood/issues/10). The ratio measures runtime for those versions and inputs.

#### Follow-up checks

After [the connectivity fix](https://github.com/nyaaarc/kicad-blood/commit/eb708ba), both tools found **23 opens** on the altered board, including the same four item pairs. All 11 gap, tangency, overlap and saved-board controls agreed. All eight board fixtures agreed on open counts per net. Different tools can choose different endpoints to represent a break between disconnected groups.

Of the seven extra Blood findings on saved boards, **five were false positives**. Four internal seams used to encode holes in filled polygons had been mistaken for narrow copper. One via touched a keepout boundary without crossing it. Both checks were corrected.

The two remaining [clearance findings](https://github.com/nyaaarc/kicad-blood/issues/5) are measurable. The pad and trace edges are 0.149802 mm apart against a 0.150 mm rule. KiCad 9.0.7 accepts both. Blood still reports them. [Project-local footprint checks](https://github.com/nyaaarc/kicad-blood/commit/b357b82) also restored the four missing ERC warnings. The table above retains the original timings.

KiCad 9.0.7 also checked a new [Blood zone fill](https://github.com/nyaaarc/kicad-blood/commit/11cc33f) on Rev 3.0 without refilling it. The previous 24 narrow-connection warnings dropped to zero, with zero opens and zero parity issues.

The original [34 export checks](https://github.com/nyaaarc/kicad-blood/issues/10) covered selected properties. Comparing the final manufacturing images across four revisions found zero area difference on 16 copper, eight mask and eight paste layers at the audit precision. All eight silkscreen layers differed. The expanded checks also compare SVG geometry and DSN pad shapes, outlines and route protection. Downstream routing behavior remains untested.

The [differential checks](scripts/differential.md) compare saved and deliberately broken designs against KiCad 9.0.7. The full GazeKVM checker comparison matched 12 of 14 cases. The same two clearance errors on both Rev 1.01 variants block a new timing report. The original estimate excludes the new render, plot and inspection commands.

<details>
<summary>View all nine operations and how the estimates were calculated</summary>

![Breakdown of the 350 calls, including 63 fills and 113 netlist exports](assets/session-replay.png)

The [timing CSV](assets/session-replay.csv) contains 52 revision and operation combinations. For each row, multiply the median of each tool's three samples by the call count, then sum those products by tool. Each sample used a fresh process on Windows 11 with a Ryzen 9 9955HX3D. The order alternated between tools. Four saved revisions and seeded faults stand in for intermediate edits. Two partial DRC logs were assigned to the saved-board group.

The sum treats concurrent jobs as serial. It includes process startup and file I/O, including KiCad's bundled Python interpreter for `pcbnew` fill and DSN export. It excludes surrounding scripts and agent time. Another 126 KiCad-only operations, including 104 3D renders, took an estimated 18.5 minutes. Eight probes or rejected arguments and one untimed ERC crash are also outside the ratio.

</details>

### Head-to-head vs. official KiCad 9.0.7

Medians of 3–9 alternating cold-process runs (warm file cache) on one Ryzen 9 9955HX3D (Windows 11) against official C++ KiCad 9.0.7 on a 4.9 MB 4-layer board (100 × 94 mm, 280 footprints, 2,285 tracks, 482 vias, 45 zones, 7 schematic sheets, 0 DRC/ERC/parity findings in both tools). Both zone fillers run multi-threaded (`pcbnew.ZONE_FILLER` vs. Blood `std.tasks.PoolTasks`). The timed build skipped external library checks during DRC.

| Operation | Workload | KiCad 9.0.7 | kicad-blood | Speedup |
| --- | --- | ---: | ---: | ---: |
| Design-rule check | DRC + schematic parity | 27.1 s | 109 ms | **248×** |
| Electrical check | ERC, 7 sheets | 704 ms | 19.7 ms | **36×** |
| Command-line start | `--version`, new process | 150 ms | 6.0 ms | **25×** |
| Bill of materials | CSV | 653 ms | 28.0 ms | **23×** |
| Netlist export | 7 sheets | 664 ms | 29.0 ms | **23×** |
| STEP export | board only | 593 ms | 35.6 ms | **17×** |
| Board plot | SVG, 4 copper + silk + edge | 539 ms | 39.1 ms | **14×** |
| Pick and place | CSV | 376 ms | 35.2 ms | **11×** |
| Gerber export | 11 layers | 663 ms | 67.2 ms | **9.9×** |
| Drill export | Excellon | 382 ms | 44.7 ms | **8.5×** |
| Zone fill | 45 zones, 4 layers | 1.82 s | 402 ms | **4.5×** |
| **Total (10 jobs, excl. startup)** | | **33.5 s** | **0.8 s** | **41.4×** |

### In-process `kicad-blood bench` breakdown

The table below shows median in-process times from five `kicad-blood bench` runs on a 4.34 MB 4-layer board (262 footprints, 958 pads, 2,345 tracks, 513 vias, 43 zones). Times vary with hardware and design complexity.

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

## Limits

- Board DRC checks project and global KiCad footprint libraries. Inaccessible sources can produce verification warnings. The comparison covers pads, artwork geometry and zones. It omits text, properties, artwork stroke widths and 3D models. Narrow contact checks cover straight traces against pads, vias and other straight traces. Reported chord widths can differ from KiCad's measurements.
- The 3D renderer accepts common VRML meshes and a subset of STEP faces including planes and cylinders. Unsupported assemblies, complex surfaces and missing models produce warnings. Check the model count before reviewing component placement. PNG dimensions are preserved up to 32,768 pixels per axis and 64 megapixels total. Lighting and materials approximate KiCad's. Board textures are limited to 4,096 pixels per axis.
- PDF output uses page bookmarks and a simplified frame. The embedded font supports printable ASCII, Ω, µ and °. Other characters appear as `?`. Embedded images support non-interlaced 8-bit PNG and grayscale or RGB JPEG up to 16 megapixels. SVG text uses browser fonts, so lettering and margins can differ from KiCad's stroke plots.
- The parser rejects non-uniform per-layer padstacks and chamfered pads. Plots draw knockout text as plain strokes.
- Zone filling uses project netclass clearances. DRC checks custom `.kicad_dru` zone clearances that the filler does not apply.
- [Input and output limits](ARCHITECTURE.md#input-and-output-boundaries) apply to large designs. The [interactive viewport](packages/gui/HOST.md) requires a host and does not enforce clearances during manual track placement.

## License

kicad-blood is source-available under [MITNC-1.1](LICENSE). The license grants MIT-style rights to non-Excluded parties, subject to notice and redistribution requirements. Its exclusions make it incompatible with the GPL and the OSI Open Source Definition.
