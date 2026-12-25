# Architecture

[workspace.blood](workspace.blood) pins Blood 0.0.22 and includes the root
executable and 20 packages under `packages/*`. The layers describe roles.
An arrow points from a package to a **direct local dependency** in its
`package.blood`. A package with no outgoing arrows uses no other workspace
package. The graph omits the Blood standard library.

```mermaid
flowchart TB
    subgraph L4["4 · Integration and entrypoints"]
        app["root · app.main"]
        cli["cli · kicad-cli"]
        bridge_pcb
        bridge_sch
    end
    subgraph L3["3 · Fabrication, rendering and protocols"]
        gerber
        step
        svg
        bom
        ipc_mcp
        gui
    end
    subgraph L2["2 · Analysis and synthesis engines"]
        drc
        erc
        zone
        router
        spice
    end
    subgraph L1["1 · Domain formats"]
        kicad_pro
        pcb
        sch
        importers
    end
    subgraph L0["0 · Foundations"]
        sexpr
        geom
    end

    app --> cli
    cli --> bridge_pcb & bridge_sch
    cli --> gerber & step & svg & bom & ipc_mcp & gui
    cli --> drc & erc & zone & router & spice
    cli --> kicad_pro & pcb & sch & importers
    cli --> sexpr & geom
    bridge_pcb --> pcb & kicad_pro & importers & sexpr & geom
    bridge_pcb --> drc & zone & router
    bridge_pcb --> gerber & step & svg & bom & gui
    bridge_sch --> sch & kicad_pro & geom
    bridge_sch --> erc & spice
    bridge_sch --> svg & bom & gui
    gui --> geom
    drc --> geom
    router --> geom
    erc --> geom
    kicad_pro --> sexpr & geom
    pcb --> sexpr & geom
    sch --> sexpr & geom
    importers --> sexpr & geom
    sexpr --> geom
```

## Layer responsibilities

| Layer | Package | Responsibility |
| --- | --- | --- |
| 0 | [geom](packages/geom) | Exact length conversion, primitives, lattice transforms and distance predicates. |
| 0 | [sexpr](packages/sexpr) | Parse one S-expression, traverse its source spans and serialize it. Uses `geom` for decimal lengths. |
| 1 | [kicad_pro](packages/kicad_pro) | Read and write project JSON, resolve net classes and evaluate custom rule conditions. |
| 1 | [pcb](packages/pcb) | Model boards and footprints, query nets and outlines, and serialize edits. |
| 1 | [sch](packages/sch) | Model schematics and symbol libraries, resolve sheet hierarchies and extract connectivity and netlists. |
| 1 | [importers](packages/importers) | Import EAGLE and EasyEDA data, export Specctra DSN, read SES sessions and handle KiCad library tables and worksheets. |
| 2 | [drc](packages/drc) | Check board clearances, drills, keepouts and connectivity. Emit text and JSON reports. |
| 2 | [erc](packages/erc) | Check pin conflicts, drivers and schematic structure. Emit text and JSON reports. |
| 2 | [zone](packages/zone) | Clip polygons and fill copper with clearances, thermal reliefs, hatching and island filtering. |
| 2 | [router](packages/router) | Compute ratsnests, search multilayer routing grids and tune trace lengths. |
| 2 | [spice](packages/spice) | Write SPICE decks and solve supported DC, AC and transient analyses. |
| 3 | [gerber](packages/gerber) | Generate Gerber X2 layers, Excellon drill files and IPC-D-356 test netlists. |
| 3 | [step](packages/step) | Build STEP AP214 solids and assemblies from board profiles, holes and component bodies. |
| 3 | [svg](packages/svg) | Lay out board and schematic scenes and render SVG or rasterized PNG. |
| 3 | [bom](packages/bom) | Group parts, export placements and netlists, and package files in ZIP archives. |
| 3 | [ipc_mcp](packages/ipc_mcp) | Define MCP tools, handle KiCad IPC and MCP framing and validate commands and transactions. |
| 3 | [gui](packages/gui) | Manage the viewport, hit testing, tools, edit history and indexed triangle buffers. |
| 4 | [bridge_pcb](packages/bridge_pcb) | Adapt board and project data for checks, routing, zone fills, fabrication, mirrored plots and raytracing. |
| 4 | [bridge_sch](packages/bridge_sch) | Adapt schematic and project data for ERC, parts lists, simulation, symbol plots and multi-page PDF output. |
| 4 | [cli](packages/cli) | Dispatch commands, connect live IPC and MCP sessions to designs, and manage file I/O, diagnostics and exit status. |

## Command and protocol flow

For `pcb render`, the CLI resolves model paths, reads VRML meshes and tessellates supported STEP faces. The PCB bridge builds the scene, uses board textures from `svg` and traces camera rays. The separate `step` package writes mechanical exports.

The [root entrypoint](src/app.blood) supplies `std.sys.Host` and passes
`std.os.args()` to `kicad.run`. The CLI declares direct dependencies on the
other 19 packages. Use `blood pkg info kicad-cli` to check this list.
The graph includes declared dependencies even when a command reaches an
engine through a bridge.

- `sexpr` checks syntax or reports tree statistics without building a typed design.
- `pcb` and `sch` load designs and project settings for inspection, checks,
  editing and export. `import` converts EAGLE and EasyEDA input into boards.
  `bench` times board operations in the same executable.
- `ipc serve` accepts varint-framed protobuf messages or, with `--json`,
  one JSON command per line. `mcp serve` exposes 25 tools over standard I/O.
  The [protocol package](packages/ipc_mcp) owns decoding, validation and
  session state. The [CLI](packages/cli) connects requests to the filesystem,
  loaded designs and engines.

The bridges own conversions between packages. For example, `pcb` owns the
file's board model, while `gerber` consumes a `FabLayer` and `step` consumes
a `StepBoard`. Neither exporter needs to parse a board. Keep file-specific
defaults, coordinate conversions and mappings from source IDs to engine
IDs explicit at these boundaries.

## Input and output boundaries

**Schematic hierarchy.** Resolve each relative `Sheetfile` from its parent
sheet's directory. The root sheet's directory bounds the entire hierarchy.
Reject absolute paths and paths that escape this directory. A reference
such as `sub/../power.kicad_sch` can stay inside the root. The loader
limits expansion to **512 page instances** including the root and a
**maximum depth of 32** with the root at depth zero. Each placement counts,
even when the loader reuses a parsed file. This bounds repeated expansion
of shared sheets as well as long chains of child sheets.

**Protocol numbers.** MCP and IPC validate coordinate and dimension inputs
before applying edits. Coordinates must be finite and in the inclusive
range −10,000 to +10,000 mm (±10,000,000,000 nm). Track widths must be
positive and at most 1,000 mm. A move must also leave the translated
endpoints in range. These limits apply at the protocol boundary. The
geometry library's integer representation is described below.

**MCP exports and renders.** The server confines generated files to the
output root selected by `mcp serve --output-root DIR` (by default, the
project's `out/` directory). Resolve relative output names under this root.
Reject `..` components and destinations outside the root. Even within the
root, exports and renders cannot overwrite KiCad design files, including
`.kicad_pcb`, `.kicad_sch`, `.kicad_pro`, `.kicad_sym`,
`.kicad_mod`, `.kicad_dru` and `.kicad_wks`.

**Explicit saves.** Committing a transaction updates the session. IPC
`SaveDocument` and MCP `kicad_save_project` write the open design back to
disk. MCP accepts no save-as path. In a mixed project it saves the board
and leaves companion sheets alone. A schematic-only session saves the root
sheet. The export root does not isolate the open design from explicit
saves. Use a working copy when testing a client that can save.

## KiCad file compatibility

The readers target modern KiCad files. The version numbers below identify
examples covered by tests or emitted by an importer. They do not define a
minimum or maximum accepted version.

| File | Handling and evidence |
| --- | --- |
| `.kicad_pcb`, `.kicad_mod` | `pcb` reads and writes board and standalone footprint S-expressions. Tests use KiCad 9 format `20241229`. The separate importer emits KiCad 8 board format `20240108`. |
| `.kicad_sch`, `.kicad_sym` | `sch` reads and writes sheet and symbol library S-expressions. Tests use sheet version `20250114` and library version `20241209`. Resolving a hierarchy also requires its referenced files. |
| `.kicad_pro`, `.kicad_dru` | `kicad_pro` retains unknown JSON fields alongside typed project settings. Its separate custom rule reader requires a `(version 1)` header followed by S-expression rules. |
| `fp-lib-table`, `sym-lib-table`, `.kicad_wks` | `importers` reads and writes library tables and worksheet templates. |

Use `sexpr check` for single-expression syntax. A successful parse alone says nothing about
valid connectivity or design rules. Typed writers regenerate text and
retain extensions where the model captures them. Use `Document.lossless()`
for the original bytes. Test typed edits by parsing the output again and
checking both the intended change and preserved fields. Cross-check outputs
with KiCad before relying on them for fabrication.

## Syntax tree and ownership

`sexpr.parse(move source)` consumes one UTF-8 string and accepts one
expression. The lexer scans byte offsets, skipping an optional initial BOM,
ASCII whitespace and `#` or `;` line comments at token boundaries.
Lists are balanced with a heap stack. Diagnostics compute Unicode scalar
columns only on error, treating CRLF as one newline.

The document owns the source and a preorder vector. Node IDs are indexes
valid within that document. Node 0 is the root. For node `i`, the half-open
interval `[i + 1, node(i).after)` contains all descendants. To advance
between siblings, jump to `after`. A list head is child 0. Use `child`,
`find_child` and `find_all` for checked traversal, and pass only valid IDs
to indexed accessors. Parsing and serialization are iterative and linear
in the input and output sizes. Each node stores offsets, never a copy of
its token text.

`raw` and `lossless` borrow UTF-8 views from the document. The latter
retains every original byte including trivia. `value` returns owned atom
or decoded string text. It handles backslash, quote, newline, return, tab,
two-digit hexadecimal and three-digit octal escapes. Unknown escapes keep
their backslash. Escaped bytes that do not form UTF-8 fail on decoding.
`canonical` emits one compact expression plus LF, normalizes escaping,
drops comments and retains atom spellings. No numeric conversion happens
until a caller requests `integer`, `number` or `nm`.

## Geometry contracts

Store design coordinates and vectors in signed `i64` nanometres.
`1 mm = 1_000_000 nm`. File readers use `parse_mm` and `format_mm` for exact decimal
round trips. The parser accepts signed decimal and exponent forms and
rejects overflow and non-integral nm. For display and approximate inputs,
`nm_to_mm` and `mm_to_nm` use f64, rounding half-nm ties away from zero.

A transform reflects around the X axis if requested, rotates by positive
quarter turns around the origin, then translates. One positive turn maps
`(x, y)` to `(-y, x)`. Vectors skip translation. Unrepresentable coordinates
fail with `std.Overflow`. Only these grid-preserving rotations are supported.
Rectangles use opposite corners, arcs use start/mid/end points, and
polygons store vertices without requiring a repeated endpoint. Construct
closed boxes with `BBox.new` to normalize corners. Touching boxes intersect.

`distance2`, `point_segment_distance2` and `segment_distance2` return a
nonnegative rational `Dist2` in square nm. A projection inside a segment
uses the squared determinant divided by squared length. Outside projections
and zero-length segments use endpoint distances. Crossing segments have
distance zero. For disjoint segments, take the least of the four endpoint
projections. Use `compare_to` for ordering, `equals_ratio` for exact equality
with a supplied fraction and `meets_clearance` for inclusive minimum spacing.

A coordinate difference can have 64 magnitude bits. A product of two such
differences can require 128 bits, so a single signed 128-bit intermediate
is insufficient over the full coordinate range. A determinant
needs at most 129 bits, and its square needs at most 258 bits. Comparing
two fractions can therefore require 387 bits. The internal unsigned
arithmetic uses 13 little-endian 32-bit limbs with u64 products and carries.
This bound is specific to the distance operations. Re-evaluate it before
adding new formulas.

Zone orientation uses a separate ten-limb signed magnitude type in
[zone](packages/zone/src/wide.blood). [DRC arc predicates](packages/drc/src/algebra.blood)
use arbitrary-precision integers and check signs before squaring. Keep
clearance decisions exact even when the display approximates an arc with
line segments.

## GUI host boundary

[HOST.md](packages/gui/HOST.md) defines the frame loop and input contract.
The host owns the window, events and GPU. Populate a `gui.Scene`, give it to
`gui.Editor` and keep the editor and `GuiFrame` across redraws. Send logical
pixels relative to the viewport's upper left, with positive Y down. The
editor converts between these pixels and integer world coordinates.

Draw indexed triangles in order with straight alpha. Vertices contain two
`f32` coordinates and packed `0xRRGGBBAA` color. Multiply batch offsets and
counts by three to get index ranges. Centerlines are supplementary data.
A native binding must copy the buffers or limit borrows to the next redraw.
Blood's `Vec` and `Editor` have no stable C ABI. Interactive route placement
does not run the router or enforce DRC.

## Extending the workspace

Keep workspace Blood code free of `unsafe`. Put platform integration behind
a host boundary and declare the capabilities a function needs. Create a
named `packages/<name>/package.blood` with its `src` directory, declare each
direct dependency and update the graph. Keep self-contained tests alongside
the implementation in `*_tests.blood`. Guard external fixtures so a fresh
checkout can run the [CI workflow](.github/workflows/ci.yml).

Run the same checks from the workspace root in PowerShell.

```powershell
blood check
blood test
blood lint
blood build --release
```
