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

## Phase 34 follow-up plan

### P34-06 · Open a month · Superseded by P34-14

Tap the raised divider or the month row with a chevron. Empty months stay on the rail without a drill-down. A touch that stops momentum should only catch the stack. Use the native zoom transition from the paper surface, or standard navigation with Reduce Motion.

Reuse the reviewed monthly index, showing net spending and receipts separately per currency. Exclude copies from this list just as the annual count does. Opening a receipt and going back restores the month list. Return again to the same year and month without replaying the entrance. Closing the archive leaves the original Purchase overview month unchanged.

### P34-07 · Annual count typography · Implemented

Use the system font's default spacing for the left-aligned annual count. Negative tracking clipped the final glyph. A 3× SwiftUI rendering test checks the right edge of six totals, including rounded digits and grouped counts, at a compact width and the largest accessibility text setting. Keep the same headline size and scale down only to fit.

### P34-08 · Direct manipulation and settling · Implemented

Drag the paper stack to move it directly. A touch takes over the current position during the entrance or a coast. Travel past either end is limited to 0.38 months and reversing responds immediately. On release, slow drags settle locally and flicks project up to four months ahead. A critically damped spring runs on the Metal frame clock. The label and rail follow the visible month throughout settling. Rail input cancels momentum. Reduce Motion skips coasting and edge stretch.

Synthetic checks cover reversals, both ends, rail takeover, matching trajectories at 60 and 120 Hz and a simulated drag after a year change. On the iPhone 15 Pro simulator, the scripted sweep recording had a median frame interval of 16.7 ms and a 95th percentile of 18.3 ms. These measure capture cadence only. Check finger tracking, fast reversals and interruption on hardware separately.

### P34-09 · Month selection haptics · Implemented

Use the fractional position submitted to Metal. Trigger native selection feedback when the divider crosses center between frames or settles within 0.02 months of center (about one point). The rounded label changes earlier and does not drive feedback. The same rule covers dragging, coasting, rail selection and accessibility adjustments. Consume crossings less than 90 ms apart without queuing them. Repeated alignment of the same divider stays silent.

Honor Settings → Haptic feedback and active scene state. Automatic entrance, year switching and restoration remain silent. Unit tests exercise the trigger at 60 and 120 Hz. On a physical device, compare slow center crossings in both directions, a fast flick, a distant rail tap and the disabled setting. Simulator tests do not measure actuator latency.

### P34-10 · Light and depth · Implemented

One broad window projects down and right. Canvas and Metal share its axis, reach and origin. The exposed lip, lift and preceding sheet control direct light. Warm fill returns near the floor. Contrast falls more quickly behind the selected divider than in front. Paper dimensions, motion, layer budget and texture reads are unchanged.

The scripted simulator sweep recorded 16.7 ms median, 18.3 ms P95 and 20 ms maximum frame intervals before and in both final runs (3.5–8 s window). An intermediate lighting study had one 417 ms gap that did not recur. These are capture intervals, not hardware frame times.

### P34-11 · Contact and cast shadows · Implemented

Each sheet projects its lower edge along the window ray. As lift increases the contact shade disappears, the cast moves away and the penumbra widens. Projected spacing controls opacity to keep dense stacks from turning into a dark block. A subtle overlap shade separates neighboring faces.

The same Metal draw emits one narrow shadow strip per paper, using the existing sheet buffer. Papers write depth first. Strips blend behind them from back to front without a blur pass or extra textures.

Compare sparse and dense years at rest, mid-drag and during reversal under identical framing. Keep the 108-layer cap and avoid per-frame record work. Compare frame times and missed frames against P34-05 on the same device before accepting extra shader work. Prefer simpler shading if responsiveness regresses.

### P34-12 · First drag handoff · Implemented

Anchor the first drag sample to the current paper position. A nonzero first translation does not replay travel that occurred before the callback. Subsequent samples use direct deltas, including immediate reversals. Touch takes over the month axis while the entrance projection finishes at its original rate. Prepare selection feedback when the header appears so waking Metal on touch does not initialize the generator.

Check the first drag after opening, after idle and during the incoming glide. Try a tiny reversal, then a flick and catch. Confirm on hardware with feedback enabled and disabled.

### P34-13 · Focused window light · Implemented

A fixed upper-left window warms the raised divider. Cooler ambient fill and a continuous depth falloff keep the neighboring dividers quieter as they slide through the light. The cached background gradient shares the shader's soft edge profile. Focus is evaluated per vertex without another render pass or texture.

The synthetic simulator sweep showed a 16.7 ms median and 16.7 ms P95 capture interval on the final build. One 417 ms gap on the first study did not recur in three subsequent recordings. Device performance remains unmeasured.

### P34-14 · Unfold a month in place · Implemented

Tap a populated divider or its month row to lift the paper and turn it face-on. The same Metal surface and display clock drive both directions. Keep the window light at full viewport width and let existing floor shadows recede with the stack. Back to year restores the same selection. Reduce Motion goes straight to the final pose.

The paper shows the reviewed count and net spending by currency. View in Wallet closes the overview and focuses the first receipt of that month. Preserve the current wallet and filters when the entire month is visible. Otherwise try All Receipts, then reset restrictive filters and include archived receipts if needed.

On the iPhone 15 Pro simulator, the synthetic archive screenshots before opening and after returning were byte-identical. The recorded sequence showed intermediate poses in both directions. The UI test also verified the wallet handoff. Physical device frame pacing remains unverified.

### P34-15 · Short stack retreat · Implemented

Surrounding sheets dip at most 36 design points over the first 298 ms of expansion. Quadratic travel accelerates into a soft fade and reverses to settle without overshoot. Drawing the selected divider first at its original depth lets it show through the fading foreground in the same instanced draw. The simulator archive test passed and a synthetic recording showed both directions.

### P34-16 · Year in Receipts in Settings · Superseded by P34-17

A single rounded card at the top of Settings opens the latest available year. The subtitle uses the same reviewed count as Purchase overview. Hide the card when no dated year is available. The static illustration leaves room for larger text and drops away at accessibility sizes.

Both entry points use the same archive presentation. Close returns to the originating screen. View in Wallet hands off the selected month after dismissal.

### P34-17 · Purchase overview and wallet navigation

Purchase overview opens with one Year in Receipts card for the selected month’s year, falling back to the latest available year. The card replaces the toolbar shortcut and Settings entry. Settings no longer builds a purchase index.

Tap the Wallets capsule to manage wallets. A horizontal pan previews the adjacent wallet immediately while the actual selection still commits after settling. Cancellation restores the original dot. Keep the dots visible briefly between swipes, then return to the label without moving the import action.
