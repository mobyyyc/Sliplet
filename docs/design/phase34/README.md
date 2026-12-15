# P34-01 · Year in Receipts

Open [the studies](index.html) locally. Drag any month index or focus it and use arrow keys, Home or End. All three views share one selection. The close glyphs are illustrative.

![October in all three studies](studies.png)

The fictional year contains 284 receipts across 58 merchants. The monthly bars show counts. The paper surfaces and wave heights are illustrative and carry no spending information.

- **Paper Archive** makes volume tangible. A raised divider locates the month while the other months remain in view.
- **Signal** gives each receipt a thin edge. Try this angle during the transition into the archive.
- **Orbit** frames the total with twelve sectors for a compact calendar view.

Start the native prototype with Paper Archive. Check that a small collection still feels intentional and a dense year stays responsive. This standalone Canvas study uses no wallet data and does not measure iOS performance.

## P34-02 · Moving paper crest

Launch a Debug build with `--paper-archive`. Drag across the paper or the month index. Release to settle on a divider. Add `--archive-sweep` for one scripted sweep from June through December and January back to June. Reduce Motion skips the sweep and uses discrete selection.

The prototype projects paper quads with one instanced Metal draw, front-to-back depth testing and a shared label texture. A continuous month coordinate controls a broad lift across neighboring sheets and a narrower divider accent. Rendering pauses at rest. The shader compiles at runtime for this study. The fixture is isolated from the wallet. Simulator capture does not establish device frame rate.

Drag the stack left for later months and right for earlier ones. The whole stack translates along its axis under a centered crest. Each divider settles at the same screen position, including January and December. The lift is independent of the accent transition. Paper dimensions and spacing stay fixed. Each month uses six illustrative layers for consistent travel per month. The rail shows exact fictional counts.

## P34-03 · Paper and light

The archive uses a 128 × 128 single-channel grain tile anchored to the paper. Each sheet projects the preceding edge to estimate contact shade and reflected light. The ground uses a broad soft shadow and a tighter contact band. These effects share the existing instanced draw and depth test. No blur pass or animated noise is needed.

Compare the same scripted sweep with P34-02. Check label readability at both ends, edge shimmer during reversal, and the gap beneath the raised January divider. Video timestamps describe capture cadence only.

## P34-04 · Archive entrance

The debug study opens on the month divider and pulls back over 1.65 seconds. The Metal vertex stage applies a depth-dependent camera transform to the same sheets used for browsing. The final transform is identity. Labels use a mipmapped atlas. Dragging the paper or using the month rail steers the stack immediately and speeds up the remaining camera travel. Reduce Motion starts at the overview.

Check a cold launch, an early direction change and the first and last dividers. Inspect the lower edge as the camera settles. The scripted sweep starts after the reveal. A recording of the simulator is useful for checking framing, but cannot establish touch latency or device refresh rate.
