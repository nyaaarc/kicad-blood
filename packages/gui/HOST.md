# Hosting the viewport

The gui package depends only on geom. Blood 0.0.22 on this Windows
installation requires a Git fetch to resolve the optional Blood ui package.
The viewport has no window, callback registration, FFI or GPU dependency.

## Minimal frame loop

```blood
let scene = gui.Scene {}
let id = scene.add(gui.Item {
    kind: .Pad, shape: .Circle, a: geom.Pt { x: 0, y: 0 },
    width: 1000000, net: "GND",
})
let editor = gui.Editor.new(move scene, 2)
let frame = gui.GuiFrame {}
editor.input(.Resize(gui.Pixel { x: 1024.0, y: 768.0 }))
editor.input(.Down(gui.Pixel { x: 512.0, y: 384.0 }))
editor.render(mut frame)
assert frame.batches[0].item == id
```

Keep the editor and frame between redraws. Send viewport-relative logical
pixels with positive Y down. Pan uses pixel deltas, Zoom uses a positive
multiplicative factor and an anchor. Fit accepts a normalized geom.BBox.
World positions and dimensions are signed integer nanometres. Grid.metric
accepts micrometres, Grid.imperial accepts mils. The host can draw dots using
editor.grid_pattern() behind the mesh.

Upload vertices as two f32 coordinates and packed 0xRRGGBBAA u32 color.
Decode color by shifts, accounting for byte order if using a normalized GPU
attribute. Use straight alpha, no face culling, and a viewport scissor.
Draw triangles in order using u32 indices. Batch.first and count are in
triangles, so multiply each by three for indexed draw ranges. GuiLine is
supplementary centerline data. Drawing it again would double the strokes.
NO_ITEM marks temporary overlays. A Rust host needs a binding that copies
these buffers or borrows them until the next redraw. Blood Vec and Editor
are not a stable C ABI.

## Document and controls

- Populate Scene before passing it to Editor.new. Treat item IDs as vector
  indices and let the editor own insertions while history is live. Start a
  new editor when replacing the document.
- Use the layer constants in scene.blood. Inner copper IDs start at 1. Put
  associated pads, graphics and bodies in one nonzero group to move together.
  Symbols use a rectangular body with separate wire or graphic primitives.
  Emit one Item per stroke. Each Zone holds a simple polygon, either winding.
  Split pours with holes into simple rings of filled material before input.
  Inspect frame.rejected_zones for failed triangulations.
- Send Choose, Down, Motion and Up for tool gestures. Select drags grouped
  items and bodies. Move also drags individual primitives. Measure locks the
  ruler on the second click. Read its mm() and degrees() for labels.
- Route starts on click. Further clicks commit legs. Press(Posture) cycles
  straight-first, diagonal-first and orthogonal paths. Press(V) drops a via
  and switches outer layers. Activate switches to a specific copper layer.
  Press(Escape) discards the preview. Route geometry is interactive placement,
  with no automatic clearance enforcement or obstacle avoidance.
- Use layers.rows for panel labels, color and visibility. Send Toggle or
  Activate. Read inspector() for the selected item. Press(CtrlF) opens filter
  state. Send Query with the text and use scene.search(editor.query), then
  Focus with a result ID. Jump takes an index into scene.violations. The
  next and previous violation commands wrap around.
- Press(CtrlZ) and Press(CtrlY) undo and redo committed edits. Each grouped
  drag or routing click is one command. Starting a new edit clears redo.
