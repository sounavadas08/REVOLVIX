# REVOLVIX design specification

## Reference observations

The public Obsidian player capture is 1080 × 2203 px. Its artwork begins 79 px from each edge, occupies about 85% of the width and has about a 90 px upper corner radius. The previous and next controls flank a 214 px play button. Album colors fill the screen, with high luminance behind the white progress fill and darker corners around content. The lyrics capture keeps a small artwork anchor at the top and uses opaque, sharp active text against progressively subdued lines. The notification capture keeps controls readable over the artwork with a strong dark scrim. [Player](https://github.com/Varun7009/Obsidian-Music/blob/main/Preview/Player.jpg) · [Lyrics](https://github.com/Varun7009/Obsidian-Music/blob/main/Preview/Lyrics.jpg) · [Notification](https://github.com/Varun7009/Obsidian-Music/blob/main/Preview/Pill.jpg)

The public README describes spring gestures and animated canvas treatments. Static captures establish proportions, hierarchy and lighting. Transition timings, blur kernel sizes, refraction strength and scroll physics remain REVOLVIX design choices. The reference repository identifies its license as Apache 2.0. REVOLVIX assets, layouts and shader code are authored independently. [Reference README and license](https://github.com/Varun7009/Obsidian-Music/)

## Original visual system

- Use a three-orbit mark whose open arcs and displaced nodes read as a rotating record. The wordmark uses widely spaced uppercase lettering.
- Use a nearly black `#090D16` canvas, `#F1F4FC` text, muted `#A5ADC2`, violet `#AA9CFB` focus accents and a violet-to-cyan ambient field. Album art can shift the ambient hues behind a fixed contrast layer.
- Establish a four-pixel spacing grid. Prefer 16–20 px mobile insets and 28–36 px desktop insets. Row actions have 48 px interactive targets. Use 18 px radius for tracks, 24 px for dock surfaces and 32 px for feature panels.
- Use platform system sans with strongly weighted, tightly tracked titles. Use regular weight for secondary copy and tabular digits for timing.
- Desktop has a dedicated navigation rail and playback dock. Bring the queue into the Now Playing surface on wide layouts. Mobile uses a bottom dock and a full-height playback surface.
- Immersive playback uses square artwork, prominent transport controls and a single seek track. When artwork is absent, use the REVOLVIX record illustration. Keep unreadable or missing metadata out of the way of play controls.

## Rendering and interaction

- Paint a shared procedural ambient field with a Flutter runtime GLSL shader. Use a bounded Gaussian backdrop, an asymmetric translucent gradient, a fine rim and a shadow for control glass. Fall back to a static gradient and stronger surface fill in low-effects mode.
- Derive a color from small-sampled embedded artwork. Keep art and decoding scoped to the active player or visible cells. Debounce long-running work off the immediate frame path.
- Start with 180–260 ms navigation transitions and require a reduced-motion override of zero duration. Add spring gestures after validating cancellation and focus behavior. Do not apply moving blur to scrolling library rows.
- Preserve native touch target sizes, focus order, high contrast feedback, text scaling and clear keyboard shortcuts. Test layouts across 360 px and 1280 px baselines, then at intermediate and high-DPI configurations.
