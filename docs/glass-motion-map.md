# Glass motion map

Every animated control in the Glass theme: where it sits, what sets it off, how it moves, and what changed. Use it to keep new motion consistent.

## Motion vocabulary

All spring motion now shares one vocabulary, `AppSpring` (`lib/core/theme/app_motion.dart`). Springs are described SwiftUI's way, by **response** (seconds) and **damping** (1 = no overshoot):

| Token | Response / damping | Use for |
|---|---|---|
| `AppSpring.press` | 0.18 s / 0.95 | The instant a finger lands |
| `AppSpring.interactive` | 0.15 s / 0.86 | Something following a dragging finger |
| `AppSpring.snappy` | 0.34 s / 0.86 | Selection, toggles, letting go of a pane |
| `AppSpring.bouncy` | 0.42 s / 0.62 | Liquid Glass letting go, landings |
| `AppSpring.smooth` | 0.5 s / 1.0 | Layout and page-scale motion |

Rules:

1. **Interruptible.** Anything a finger can retarget mid-flight runs an unbounded `AnimationController` with `spring.simulation(from, to, velocity)`. A fixed-length tween restarts from zero and stops dead; a spring keeps the speed it already has.
2. **Fixed-length only where a route needs a duration.** Then use `spring.curve` over `spring.settleDuration`.
3. **Respect "reduce motion".** Every new motion checks `MediaQuery.disableAnimationsOf`.
4. **Material decides the press.** Liquid Glass *swells* (to 1.07) and lights up under the finger; Glassmorphism *dips* (to 0.95). Both spring back.

## Glass type and glassiness

Settings → General → Theme → Glass now offers:

- **Glass type**: *Liquid Glass* or *Glassmorphism*. Deep Glass is not built yet; it will be added at the end of `GlassMaterial`.
- **Glassiness** slider, from Clear (0%) to Frosted (100%), with a live preview strip. While you drag, the whole app behind the sheet follows the slider (`glassFeelPreviewProvider`). The value is saved when you let go. The slider gives a haptic tick at every quarter.

It is stored in `Settings.glassStyle` (schema 110) as `material:percent`, e.g. `liquid:50`. A backup restore keeps this phone's value, the same as the theme. **Liquid Glass at 50% looks exactly as Glass did before**, so existing users see no change.

| | Liquid Glass | Glassmorphism |
|---|---|---|
| Frost | Near-clear, thinner toward Clear and thicker toward Frosted. Sheets and the bar never go fully clear | A white veil, 5–22% |
| Blur | ×0.45 (Clear) to ×1.55 (Frosted) | ×1.7 to ×3.2 |
| Lens (refraction) | ×1.35 (Clear) to ×0.65 (Frosted) | None |
| Shader light | On | Off |
| Rim | Light caught on two corners | Even 1 px edge, brighter top-left |
| Press | Swells, with a touch-light that follows the finger | Dips |

Every glass surface reads `AppSurface.of(context).tone` and `.feel`, so all of the following pick up the setting with no per-screen code: cards, the tab bar, the top bar capsule, sheets, the month picker, page morphs and the tablet rail. When the glassiness changes, `AppSurface.lerp` animates the theme between the two values instead of jumping.

## Element by element

✅ changed in this pass · ● kept as it was (already tuned)

### App chrome

| Element | Position | Trigger / condition | Motion | |
|---|---|---|---|---|
| Tab droplet | Floating tab bar, under the selected tab (`app_shell.dart` `_LiquidDroplet`) | Selecting a tab | Real spring physics (0.36 s / 0.68), interruptible. Stretch comes from actual speed and thins to keep its volume, so a long hop stretches more. Was a 420 ms tween with time-based stretch | ✅ |
| Tab scrub (new) | Tab bar (`glass_chrome.dart` `_tabs`) | Horizontal drag along the bar | Droplet lifts into a clear, lensed bubble that follows the finger on `interactive`. A haptic tick at each tab. On release it drops into that tab on `bouncy`. Rubber-band give past either end. Mirrors correctly in right-to-left languages. Holding still still opens the bar editor | ✅ new |
| Tab glyph | Each tab | Finger down / selected | `SpringBounce`: dip, then pop on select. While scrubbing, the glyph under the finger lights up | ● (+ scrub highlight ✅) |
| ➕ button | End of the tab bar | Tap, hold, double-tap | `GlassButton`: see "Glass buttons" below | ✅ |
| ➕ return pop | Tab bar | Bar closes from month picker or sheet | `easeOutBack` from 0.5 scale | ● |
| Bar → month picker | Tab bar | Tapping the month | Spring morph (240 / 0.78). The frost thickens and the lens fades out | ● |
| Month panel year | Month picker | ‹ › | Fade + scale switcher, 180 ms | ● |
| Month scrim | Over the page | Picker open | 240 ms fade | ● |
| Top bar capsule | Top of every tab | Scroll | Per-frame spring with stretch (`_Spring`, 380 / 0.62). The title flies into the capsule | ● |
| Search morph | Transactions top bar | Search | Capsule stretches to full width on the same spring | ● |
| Tablet rail droplet | Tablet rail, left | Selecting a tab | Same physics droplet, vertical | ✅ |

### Glass buttons (`GlassButton`, `glass.dart`)

Used by top-bar actions, back/close buttons, the ➕ and glass action buttons.

| Condition | Before | Now |
|---|---|---|
| Finger lands (Liquid) | `AnimatedScale` to 0.95, 110 ms | Springs to **1.07** on `press`. A white touch-light blooms where the finger is and follows it while it moves |
| Finger lands (Glassmorphism) | Same | Springs to 0.95 on `press`; sheen brightens |
| Release | 320 ms overshoot curve | Liquid: `bouncy`, carrying the press velocity. Glassmorphism: `snappy` |
| Light fade | n/a | In 140 ms, out 420 ms, so the light lingers after the finger lifts |
| Inside a scrolling row | Waits for the tap to win | Unchanged: no flashing while swiping across a row |

### Cards and lists

| Element | Position | Trigger | Motion | |
|---|---|---|---|---|
| `PressScale` (every tappable card, preset tile, material tile) | App-wide | Finger down | Spring dip on `press`. Release on `snappy` (fluid) or `smooth` (Noir); Classic keeps a brisk 90/140 ms tween. Interruptible. Was a 130 ms `AnimatedScale` | ✅ |
| `Reveal` (staggered entrance of list sections) | Dashboard, Settings, sheets | First build | Fluid (Glass): rises 18 px on a soft spring (0.46 s / 0.78) while growing from 97% scale; the fade runs ahead. The stagger is kept. Noir/Classic unchanged | ✅ |
| `AnimatedBar` | Budgets, dashboard | Value change | 700 ms ease-out (capped for Classic) | ● |
| `AnimatedBalanceText` | Dashboard, Total money | Value change | Counts up, ease-out | ● |
| Glass pane ambient light | Cards | Static | No animation; colour sampled from the wallpaper | ● |

### Pages, sheets and dialogs

| Element | Trigger | Motion | |
|---|---|---|---|
| Page from bar (`pushFromBar`) | More hub, bar items | `GlassPageSpring` (200 / 0.92, 460 ms) | ● |
| Page zoom from card (`pushZoom`) | Opening a row or card | `GlassZoomSpring` (480 / 0.94, 340 ms) | ● |
| ➕ reveal | Quick action picked from the ➕ | Circle grows from the disc on `GlassRevealSpring`; the disc colour clears by size | ● |
| Glass sheet open/close | Filters, pickers | `GlassBarSpring` (240 / 0.86, 500 ms) morphing out of the bar | ● |
| Sheet drag | Pull on a sheet | Resistance, then spring home with the release velocity | ● |
| Morph dialog | Confirmations | Grows from its source, `GlassBarSpring`; the page behind frosts with `barrierBlur` | ● |
| Theme picker Appearance ↔ Glass section | Picking a style | Cross-fade plus `AnimatedSize` (320 ms), so the sheet grows smoothly instead of jumping | ✅ |

### Editors and feature screens (Glass follows the same motion as the other themes)

| Element | Position | Motion | |
|---|---|---|---|
| Bar editor | Hold the tab bar | Hold-to-charge ring, then spring into edit mode | ● |
| Quick actions editor | Hold ➕ → edit | Rotating glyph `easeOutBack`, discs 120–160 ms | ● |
| Dashboard editor | Hold a card | Charge, then wiggle (1.1 s loop); cards move 420 ms | ● |
| Account strip | Add screen | Wiggle in edit mode (900 ms), 220–320 ms selection | ● |
| Amount keypad | Add screen | Key dip, 80 ms | ● |
| Share screen | Share | 180–220 ms fades and switchers | ● |
| Hidden amounts | Everywhere | Blur in/out | ● |

## Next candidates

These are not built yet. They are the next likely wins, in order:

1. **Deep Glass material**: thicker glass with inner shadow and depth parallax. Add it at the end of `GlassMaterial` and give it its own branch in `tuned` and `LiquidGlass`.
2. **Droplet outside the bar**: on iOS the lifted droplet bulges past the bar's edge. That needs the droplet painted in an overlay above the bar's clip.
3. **Keypad and segmented controls on `AppSpring.press`**: they still use 80–180 ms tweens.
4. **Theme-wide gooey merge**: chips that merge as they meet. This needs a metaball shader pass.
