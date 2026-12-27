# kicad-blood

## Using kicad-blood as an agent

- Start with [llms.txt](llms.txt) for command syntax and all 25 MCP tools. The [portable skill](skills/kicad-blood/SKILL.md) walks through a design review and edit.
- Check `kicad-blood --version`. From a checkout, run `sh scripts/install.sh` on macOS or Linux, or `.\scripts\install.ps1` in Windows PowerShell. See [Install](README.md#install) for one-line remote installs.
- Use the CLI for on-disk checks, single-sheet renders and fabrication ZIPs. Parse DRC `violations`, `unconnected_items` and `schematic_parity` when present and ERC `sheets[].violations` even on exit 0.
- For live edits, configure `kicad-blood mcp serve` over stdio. Open a working copy, query items, group edits in a transaction and roll back failures. After commit, run checks and inspect a render. `kicad_save_project` writes the open file. Only then will the CLI see the edits.
- Keep MCP exports under `--output-root` (default `out/` beside the design). Cross-check fabrication files in an independent CAM viewer and verify in official KiCad before manufacturing.

## Contributing to kicad-blood

Use Blood 0.0.22 as pinned by [workspace.blood](workspace.blood). Read [ARCHITECTURE.md](ARCHITECTURE.md) for package boundaries, geometry and input limits.

- Keep workspace Blood code free of `unsafe`. Declare capabilities and isolate platform integration behind the host boundary.
- Store design coordinates and vectors as signed `i64` nanometers (`1 mm = 1_000_000 nm`). Use `parse_mm` and `format_mm` for exact decimal round trips. Reject overflow and fractional nanometers. Keep clearance comparisons exact.
- Put self-contained tests in adjacent `*_tests.blood` files. Keep external fixtures optional. For real-design tests, set `KICAD_BLOOD_FIXTURE_DIR` to an absolute fixture directory. The [independent scanner](scripts/test-real.ps1) needs at least one board and one schematic.
- Keep [CLI arguments](packages/cli/src/args.blood), the [MCP catalog](packages/ipc_mcp/src/catalog.blood) and the user-facing references in sync.

Run from the workspace root before submitting changes.

```sh
blood check
blood test --release
blood lint
blood build --release
```
