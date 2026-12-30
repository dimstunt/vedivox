# Design rules

The values are in `tokens.json`. `uv run design/gen.py` checks the contrast and writes `Tokens.swift` of the app under the names of `Color.Vedivox`. This page says what the values mean.

## The strip of time

A strip 5 pt wide stands to the left of the time. Its color says who speaks. The order is always strip, time, content. The strip is never a decoration, and the name of the speaker is always next to it, because two speaker colors can look alike.

## Color

| Role | Use |
|---|---|
| `ink` | Text, and the fill of the main button |
| `muted` | Secondary text |
| `control` | The edge of a field, button or checkbox, and the fill of a switch that is on |
| `line` | A divider, never the only edge of a control |
| `now` | Happens right now: a live recording |
| `mark` | A found word |
| `link` | Text that opens something: a link, a time code. Underlined under the pointer; inside running text, where one word cannot follow the pointer, always underlined |

An error is not red. It has an icon, text in `ink`, the cause and the next step. Color alone never shows a state.

## Components

| Component | Rest | Hover | Press | Disabled |
|---|---|---|---|---|
| Main button, one for each area | `ink`, label `on-ink` | Fill 15% closer to the ground | 30% | `line`, label `muted` |
| Button | Edge `control` | `hover` | `selected` | No edge, `line`, label `muted` |
| Toolbar button, tab, segment | No edge, label `ink` | `hover` | `selected` | Label and icon `control`, the cause next to it |
| Stop recording | `now`, label `on-now` | Fill 15% closer to `ink` | 30% | As the main button |
| Field | `raised`, edge `control` | No change | None | `line`, text `muted` |
| List row | No fill | `hover` | `selected` | Text `muted` |

- Keyboard focus is a 2 pt ring in `focus` with a gap of 1 pt, the same for all controls.
- A selected row has the fill `selected` and semibold text. A selected segment has the fill `raised` and the edge `control`. A selected option that cannot be changed keeps `ink` text, because it is information.
- A button in progress names the action ("Saving") and keeps its size.
- An empty screen has one sentence and one action.
- Only floating elements have a shadow.

## Text

Sentence case, also for group headers. A button names its action, and the message after it uses the same word. Times have digits of equal width.
