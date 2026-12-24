# Foundation architecture

## Workspace boundaries

The root package supplies `std.sys.Host` once and passes the argument vector
to `kicad.run`. Blood treats a program's `main` as a capability root, so
the CLI implementation is a regular function with explicit filesystem
and standard I/O requirements.

| Directory | Namespace | Responsibility |
| --- | --- | --- |
| `src` | `app` | Default executable entry point |
| `packages/cli` | `kicad` | Arguments, file I/O, diagnostics and exit status |
| `packages/sexpr` | `sexpr` | Syntax, immutable tree, traversal and serialization |
| `packages/geom` | `geom` | Units, primitives, lattice transforms and exact predicates |

Dependencies flow from the host through the CLI to syntax and then geometry.
The only geometry operation syntax needs is decimal millimetre conversion.
Both libraries are pure Blood and require no host capabilities or unsafe code.

For a new subsystem, create a named `packages/<name>/package.blood` and
`src` together. The workspace glob discovers every package immediately.
Declare direct local dependencies by name. Keep implementation and tests
in that package, with tests in `*_tests.blood`. Each contributor can work
in a separate package without editing the workspace list. Keep file-format
semantics in the consuming package so unfamiliar tags survive parsing.
Confirm inter-package changes with a workspace check, test, lint and build.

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

Coordinates and vectors store signed i64 nanometres. One millimetre is
1,000,000 nm. File readers use `parse_mm` and `format_mm` for exact decimal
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

The largest coordinate difference has 64 magnitude bits, a determinant
needs at most 129 bits, and its square needs at most 258 bits. Comparing
two fractions can therefore require 387 bits. The internal unsigned
arithmetic uses 13 little-endian 32-bit limbs with u64 products and carries.
This bound is specific to the distance operations. Re-evaluate it before
adding new formulas.
