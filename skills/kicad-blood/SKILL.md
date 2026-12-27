---
name: kicad-blood
description: Use kicad-blood to inspect KiCad boards and schematics, diagnose DRC or ERC findings, edit PCB items through MCP, render PNG previews, or export Gerbers, drill files, BOM, placements and fabrication ZIPs.
---

# kicad-blood

Use the CLI for files on disk. Use MCP when an operation needs a live board, item IDs or a transaction. For the complete command and tool reference, read [llms.txt](https://raw.githubusercontent.com/nyaaarc/kicad-blood/main/llms.txt).

## Set up

Run `kicad-blood --version`. If missing, install for the current host and verify with `kicad-blood --help`.

**macOS / Linux**

```sh
curl -fsSL https://raw.githubusercontent.com/nyaaarc/kicad-blood/main/scripts/install.sh | sh
```

**Windows (PowerShell)**

```powershell
irm https://raw.githubusercontent.com/nyaaarc/kicad-blood/main/scripts/install.ps1 | iex
```

If a release is unavailable, the installers can build from source. See the [source prerequisites](https://github.com/nyaaarc/kicad-blood#from-source). If the shell cannot find the binary, use the path printed by the installer.

For MCP, reuse an existing connection or register the server with the active client and reconnect.

- Claude Code — `claude mcp add kicad-blood -- kicad-blood mcp serve`
- Codex CLI — `codex mcp add kicad-blood -- kicad-blood mcp serve`
- Other clients — launch `kicad-blood` with arguments `["mcp","serve"]` over stdio.

## Establish a baseline

Locate the intended board, project and root schematic. Replace `example` below with their actual paths. Run only the relevant commands. Omit `--project` if no project file exists. Use `--dru FILE` on `pcb drc` if the custom rule file has a different stem.

```sh
kicad-blood pcb info example.kicad_pcb
kicad-blood sch info example.kicad_sch
kicad-blood pcb drc example.kicad_pcb --project example.kicad_pro --format json -o drc.json
kicad-blood sch erc example.kicad_sch --project example.kicad_pro --format json -o erc.json
```

Check the exit code and parse fresh reports. Exit 0 can include findings. Read `violations`, `unconnected_items` and, when present, `schematic_parity` for DRC. Require `--schematic-parity` when a parity result is mandatory. Read each sheet's `path` and `violations` for ERC. Group findings by `severity` and `type`. Include affected item UUIDs, positions and descriptions. Separate exclusions and distinguish existing findings from new ones.

## Edit a board through MCP

Skip this section for read-only work. Work on a copy when experimenting. Save pending edits before reopening. Only use `discard_changes: true` to deliberately abandon them.

1. Call `kicad_open_project` with the absolute `path` to a `.kicad_pro` or `.kicad_pcb`. Confirm `kicad_board_summary`. Inspect `kicad_list_nets`, `kicad_ratsnest` and `kicad_query_items`. If `truncated` is true, request additional pages with `offset` and `limit`. Query pads explicitly, for example `{"type":"pad","ref":"R1"}`.
2. Call `kicad_commit_transaction` with `{"action":"begin"}`. Keep its returned `id`. Use the same connection for all edits.
3. Use discovered IDs, exact net and layer names, absolute millimeters and degrees. For example, `kicad_move_item` takes `id`, `x` and `y`. For retriable track, via or footprint creates, supply a stable lowercase UUID in `id`. Verify an existing item before retrying after a lost response. Verify the destination against nearby items. Refill all copper zones with `kicad_fill_zones` and `{}` before saving or plotting edited copper. On failure call `kicad_commit_transaction` with `{"action":"rollback","id":"<returned-id>"}`.
4. Commit with `{"action":"commit","id":"<returned-id>"}` using the same tool. This updates the session only. Run `kicad_run_drc` and, if a schematic is loaded, `kicad_run_erc` with `{"severity":"all"}`. Compare with the baseline and recheck unrouted connections.
5. Call `kicad_render_png` with `{"output":"review.png","dpi":150}` and inspect the returned file. MCP output names are relative to the server's output root, normally `out/` beside the design. Keep exports separate from KiCad sources and library tables.
6. Resolve unexpected changes before persisting. Only call `kicad_save_project` with `{}` when the requested edit should be written to the open file. Verify the returned path and rerun checks on disk.

## Inspect renders and package the saved design

```sh
kicad-blood pcb export png example.kicad_pcb --width 1600 -o board.png
kicad-blood sch export png example.kicad_sch --width 1600 -o sheet.png
```

Open the images. Inspect the outline, connector orientation, copper, mounting holes and labels. Check each relevant schematic sheet separately for clipped symbols, wires and labels. Use `--theme fab-top` or `--theme fab-bottom` for board face views. If images cannot be viewed, report that visual review is pending.

For a requested fabrication package, run

```sh
kicad-blood pcb export fab-zip example.kicad_pcb --sch example.kicad_sch -o example-fab.zip
```

Omit `--sch` for a board-derived BOM. Check the archive for Gerbers, drills, `netlist.d356`, `BOM.csv` and `CPL.csv`. Return output paths, remaining findings and any unverified checks. Always cross-check exports in an independent CAM viewer and rerun checks in official KiCad before ordering boards.
