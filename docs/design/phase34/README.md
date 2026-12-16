# P34-01 · Year in Receipts

Open [the studies](index.html) locally. Drag any month index or focus it and use arrow keys, Home or End. All three views share one selection. The close glyphs are illustrative.

![October in all three studies](studies.png)

The fictional year contains 284 receipts across 58 merchants. The monthly bars show counts. The paper surfaces and wave heights are illustrative and carry no spending information.

- **Paper Archive** makes volume tangible. A raised divider locates the month while the other months remain in view.
- **Signal** gives each receipt a thin edge. Try this angle during the transition into the archive.
- **Orbit** frames the total with twelve sectors for a compact calendar view.

Start the native prototype with Paper Archive. Check that a small collection still feels intentional and a dense year stays responsive. This standalone Canvas study uses no wallet data and does not measure iOS performance.

## P34-02 · Moving paper crest

Launch a Debug build with `--paper-archive`. Drag across the paper or the month index. Release to settle on a divider. Add `--archive-sweep` for one scripted sweep beginning and ending in the current month. Reduce Motion skips the sweep and uses discrete selection.

The prototype projects paper quads with one instanced Metal draw, front-to-back depth testing and a shared label texture. A continuous month coordinate controls a broad lift across neighboring sheets and a narrower divider accent. Rendering pauses at rest. The shader compiles at runtime for this study. The fixture is isolated from the wallet. Simulator capture does not establish device frame rate.

Drag the stack left for later months and right for earlier ones. The whole stack translates along its axis under a centered crest. Each divider settles at the same screen position, including January and December. The lift is independent of the accent transition. Paper dimensions and spacing stay fixed. Each month uses six illustrative layers for consistent travel per month. The rail shows exact fictional counts.

## P34-03 · Paper and light

The archive uses a 128 × 128 single-channel grain tile anchored to the paper. Each sheet projects the preceding edge to estimate contact shade and reflected light. The ground uses a broad soft shadow and a tighter contact band. These effects share the existing instanced draw and depth test. No blur pass or animated noise is needed.

Compare the same scripted sweep with P34-02. Check label readability at both ends, edge shimmer during reversal, and the gap beneath the raised January divider. Video timestamps describe capture cadence only.

## P34-04 · Annual Index

Direction D is the selected entrance. Launch the Debug study with `--paper-archive`. A scan crosses the year and the vertical strips unfold directly into the browsing stack. The study uses fictional 2026 data.

The 3.1-second sequence includes a 1.3-second glide on the actual month axis. It starts up to two months earlier and lands on the device's current month. In January it moves back from February. The month rail tracks the selection. Dragging takes over the stack and accelerates the remaining reveal. Reduce Motion opens directly on the current month.

Check the opening, strip edges, lower boundary and final selection. Interrupt the glide and confirm the archive stays on the user's choice. The optional sweep starts after the reveal. Simulator video timestamps do not measure device refresh rate or touch latency.

## P34-05 · Live annual archive

Open Purchase overview and tap the books icon at the top left (Year in Receipts). The initial year follows the selected overview month when available, otherwise the newest year with eligible receipts. Tap the year to switch. This year opens on the current month, other years on the last populated month.

Use the same wallet-wide reviewed, reconciled, dated records and copy handling as Purchase overview. Count archived purchases and refunds once each, across currencies, without adding money. Hide the entry when no year qualifies.

The background overview pass produces twelve counts and a distinct merchant count per year. Only these aggregates and the year reach the archive. Each month has a divider and up to eight paper layers using the rounded-up square root of its count. Empty months have a plain divider. The numbers are exact. Changing years replaces the sheet buffer while retaining the Metal pipeline and textures. Scrubbing never queries records.

Check a sparse year, the empty months at both ends and a dense year. Verify that closing returns to the original monthly overview. Use the Debug study for fictional motion captures.

## Phase 34 follow-up plan · Pending

Keep P34-06 for opening the selected month's receipts and returning to the same archive position. The following work comes from device feedback after P34-05. These are planned changes only.

### P34-07 · Annual count typography

The final digit appears clipped on its right curve. Check the text bounds with and without the current negative tracking before changing the layout. Preserve the large leading-aligned headline and leave enough room for the last glyph. Check rounded digits, narrow and grouped totals, larger text, and year changes on compact screens. No clipped ink or horizontal jump.

### P34-08 · Direct manipulation and settling

The stack currently chases the touch target and rounds to a month on release regardless of speed. Compare direct tracking during a drag with velocity-based deceleration on release. Let a slow drag settle locally and a flick coast briefly through months. Catch the moving stack at its displayed position on re-touch. Keep the rail precise for taps and scrubbing. Drive the raised divider, label and rail from the same visible position. Preserve the centered peak, rigid paper dimensions and interruptible D entrance.

Check small reversals, rapid flicks, edge resistance in January and December, and interruption during settling. No delayed catch-up, abrupt snap back or label jumping ahead. Respect Reduce Motion.

### P34-09 · Month selection haptics

Use the existing Haptic feedback preference and native selection feedback. During manual browsing, give one light tick when the newly selected divider aligns with the center guide. A rail tap gets the same single tick on arrival. Suppress repeats around a boundary, coalesce fast crossings and never replay missed ticks. No second pulse on settling, no per-sheet feedback, and no feedback during automatic entrance, year changes or restoration. Check timing and the disabled setting on a physical phone.

### P34-10 · Light and depth

Keep the warm white model and upper-left light. The background and paper already share a direction, but the bright band can wash across layers uniformly. Use one light projection across the wall, raised dividers, paper faces and ground. Make exposure depend on depth, lift and neighboring occlusion. Preserve print contrast in the brightest area. Let distant sheets recede through softer contrast without changing their scale.

### P34-11 · Contact and cast shadows

The current ground shadow uses a single stack footprint. Test short, narrow contact shadows at grounded edges, softer shadows displaced down-right with lift, and subtle occlusion between sheets. As a divider rises its shadow should separate and soften, then rejoin on descent. Avoid a floating gray slab, repeated dark stripes and clipped shadows at either end.

Compare sparse and dense years at rest, mid-drag and during reversal under identical framing. Keep the 108-layer cap and avoid per-frame record work. Compare frame times and missed frames against P34-05 on the same device before accepting extra shader work. Prefer simpler shading if responsiveness regresses.
