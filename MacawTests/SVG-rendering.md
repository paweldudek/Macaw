# Running the SVG regression suite

Run `swift test` from the Macaw checkout. The tests load their SVG, image and scene fixtures from the test bundle. The macOS Xcode scheme is `MacawOSX`.

The scene fixtures use a period as their decimal separator in every locale. The image fixtures supply the viewport in pixels for percentage-sized SVGs. Macaw renders each SVG at that size, and the test compares the dimensions and every premultiplied sRGB pixel. A failed Xcode test attaches the reference, the render and a map of the changed pixels. No pixel tolerance is applied.

## Verifying a changed reference

The reference images predate some clipping fixes and were last recorded in June 2020. To check changes caused by Apple’s rasterizer, render the original SVG with Macaw revision `3755512` and the candidate on the same macOS host, using the same viewport and scale. The historical revision needs explicit CoreGraphics imports in GroupRenderer and RenderContext to build with Xcode 27.2.

For the December 2026 fixture update, 114 of the 117 images matched the historical renderer pixel for pixel at the original reference dimensions on macOS 27.2.1 (arm64). The remaining three were checked against the criteria inside their SVGs.

| Fixture | What to check |
| --- | --- |
| `masking-path-02-b-manual` | Both the pink rectangle and the blue diamond stay within their black borders. |
| `masking-intro-01-f-manual` | Both clipped circles are opaque. The two masked circles are translucent, with a darker ring on the left. |
| `pservers-grad-03-b-manual` | The referenced pattern repeats the same four colors in the same positions as the pattern above it. Inspect the tile edges as well as the centers. |

Differences on another OS or backing scale need separate examination. Regenerate an image only after verifying the behavior it represents.
