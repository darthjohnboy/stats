# stats

> Your gearswap said trust me. Stats said prove it.

A lightweight in-game **stats panel** showing only your own stats,
plus a pet section.

![stats panel in game (GEO99/RDM55)](screenshot.png)

## What it shows

A draggable panel (dark background) in a grid: each stat is a cell with
its label above its value, labels colored by
category (blue offense, amber multi-attack, red haste, green TP/DW, cyan
caster, purple damage taken). Values at zero are dimmed; capped haste is
cyan and negative damage-taken is green, so the numbers that matter pop.

- **Primary stats:** STR / DEX / VIT / AGI / INT / MND / CHR (base + gear + buff)
- **Accuracy / Attack / Evasion / Defense** — main-hand, off-hand, and ranged
  where they apply (Acc.2/Att.2 and the ranged row only appear when nonzero)
- **Multi-attack:** Double Attack, Triple Attack, Quadruple Attack, Crit rate,
  Crit damage, Store TP, Subtle Blow
- **Haste:** Gear / Magic / JA / Total (caps 25% / 43.75% / 25%, total 80%)
- **TP economy:** TP per hit, hits to weaponskill, Dual Wield (gear), DW trait,
  DW still needed for cap
- **Caster / sustain:** Magic Accuracy, Magic Attack Bonus, Cure Potency,
  Fast Cast, Regen, Refresh, Regain, Quick Magic, Spell Interruption Rate
- **Defenses:** Damage Taken, PDT, MDT, BDT, Magic Evasion, Magic Defense
  Bonus, Enmity. Generic Damage Taken is added into PDT/MDT/BDT, since it
  reduces all three damage types.
- **Extras:** Weapon Skill Damage and movement speed, in one section
  (shown only when nonzero), plus elemental affinity and resistances
- **Pet section (when a pet is out):** pet name, HP%, TP, pet buffs, and the
  bonuses your gear gives the pet (Pet DA / TA / QA / Crit / Acc / Att).
  On DRG it also shows wyvern level and the JA-haste bonus from Spirit Link
  (see below).

Rows that are all zero for your current job are hidden, so the panel stays
short on jobs that don't use a stat (e.g. no ranged row on a mage).

## Install

1. Drop the whole `stats` folder into your Windower addons folder,
   e.g. `D:\Games\Windower4\addons\stats\`
   (next to the other addon folders — keep the `gearinfo\` subfolder inside it).
2. In game: `//lua load stats`
3. **Unload GearInfo while stats runs** (`//lua unload GearInfo`).
   Running both at once just draws two panels.

No extra downloads.

## Commands

| Command | What it does |
|---|---|
| `//stats` | Toggle the panel on/off |
| `//stats show` | Show the panel |
| `//stats hide <section>` | Hide a stat category immediately (persists across reloads) |
| `//stats show <section>` | Show a hidden category again |
| `//stats show all` | Show every hidden category |
| `//stats hidden` | List the sections currently hidden |
| `//stats refresh` | Force a full recompute now |
| `//stats reparse` | Re-parse every bag from scratch (slow, a few seconds). Only needed if the item cache goes stale, e.g. after re-augmenting a piece. |
| `//stats rank <1-11>` | Set your Unity rank (1 = max rank). Unity gear augments scale with rank; default is 1. |
| `//stats skin` | Show the current skin |
| `//stats skins` | List all available skins |
| `//stats skin <name>` | Switch skins immediately (no reload needed) |
| `//stats panel on\|off\|toggle` | Toggle the side panel: buff uptime, weaponskill breakdown, actual vs projected DPS (persists, draggable) |
| `//stats panel reset` (or `//stats reset`) | Reset side-panel session data |
| `//stats debug` | Print the key multi-attack / haste / TP numbers to chat |
| `//stats update` | Check GitHub for a newer version now and install it |
| `//stats update auto on\|off` | Turn the daily auto-update check on or off |
| `//stats help` | List commands |

Drag the panel anywhere — its position is saved when the addon unloads.

## Side panel

`//stats panel on` opens a separate draggable window with:

- **Buff uptime** — icon, bar, and % of the session each buff was up.
  Green is 80%+, amber 50%+, red below.
- **Weaponskills** — per WS: count, landed %, crit %, average damage.
  A multi-hit WS counts as one landed/missed result.
- **DPS** — your actual melee + weaponskill DPS over combat time,
  next to a projected estimate (`proj~`) from your current stats:
  TP per swing, weapon delay, haste, multi-attack, and your average
  melee hit / weaponskill damage so far. The projection assumes you
  stay on target and weaponskill at 1000 TP, so movement, target
  swaps, and holding TP put actual under it — the % shows how close
  you are running. Melee-only until your first weaponskill lands.

Off by default. `//stats panel reset` clears the session.
The side panel follows the active skin, so `//stats skin <name>`
restyles both panels together. Buff icons are picked up automatically
if you have XivParty or OmniWatch installed; without icons the rows
show a plain text bar.

## Auto-update

stats updates itself from GitHub
([darthjohnboy/stats](https://github.com/darthjohnboy/stats)) — once a
day it checks for a newer version and installs it, keeping a backup
of the files it replaces.

- `//stats update` — check now.
- `//stats update auto off` — stop the daily check
  (`//stats update auto on` re-enables it).

## Skins

A skin controls how the panel looks — essentially every visual aspect
is a skin field, all of them optional: header/value sizes,
padding, grid, layout, background color + alpha, the palette, a real
border frame, rounded corners, text alignment, a background picture,
the window title, section-header style, label/value colors,
spacing, which sections show and in what order, and a text outline.
Skins live in `skins/` (one file per skin); the choice is saved at once
and survives reloads.

- `default` — the panel as it has always looked: black
  background at alpha 170, 4 columns, flat `grid` layout. No border,
  no picture, square corners, classic alignment.
- `xiv` — FFXIV-style: dark blue-grey background, light text, blue header
  accent, slightly larger type (15/13), `sections` layout — window title
  + divider, each tier of stats in its own labeled section (Attributes,
  Melee, Multi-Attack, Haste, TP & Dual Wield, Magic, Defense, Ranged,
  Elements, Resistances, Extras, Pet) — plus a 2px
  muted gold frame with rounded corners, center-justified text, and a
  subtle dark blue-grey gradient picture behind the text.
- `ffxi` — native FFXI-window look: semi-transparent dark navy
  background, a 2px pale blue-white frame with rounded corners,
  center-justified text, `sections` layout, white titles, and a subtle dark navy
  gradient picture behind the text.
- `ff1` — classic Final Fantasy I (NES) menu window: the iconic deep-blue
  panel (0,0,168), a 2px white frame with rounded corners,
  center-justified text, `sections` layout, white titles.

A skin can set `layout = 'grid'` (one flat grid) or
`layout = 'sections'` (the window look). A skin that omits `layout`
gets the flat grid. Switch looks with `//stats skin xiv` /
`//stats skin ffxi` / `//stats skin ff1` / `//stats skin default`.


To make your own, copy `skins/_template.lua.example` to
`skins/<yourname>.lua` and edit the values — the template lists every
field with a short comment, and `skins/README.md` has the full field
reference plus how to use your own background picture (drop any PNG
into `skins/backgrounds/` and set `background_image`). Any field you
leave out falls back to the `default` skin's value, so a skin can
override a single color.

## Hiding sections

`//stats hide <section>` hides a stat category at once, no file editing
and no reload — the panel re-renders immediately, and the choice is
saved, so it survives reloads and restarts. `//stats show <section>`
brings it back, `//stats show all` clears them all, and `//stats
hidden` lists what's hidden. Section names match case-insensitively:
an exact name first, then a unique prefix or substring
(`//stats hide res` → Resistances, `//stats hide pet` → the pet
section). If a name matches more than one section, nothing is hidden
and the candidates are printed instead.

Hiding from the command is independent of the skin: the effective
hidden set is the skin file's `hidden_sections` list UNION the
command's list. `//stats hidden` labels which came from where, and
`//stats show <section>` only removes the command's entry — if the
skin file also hides that section, it stays hidden (and the message
says so). Switching skins never loses the command's list.

## Good to know

- Pet buffs only show when the game exposes them; pet HP% and TP
  always show.
- Song, roll, and geo potencies use standard values, so an unusual
  potency may read slightly off.
- Movement speed is gear only — Bolter's Roll, Mazurka, and
  Quickening aren't included.
- Some opaque augments can't be read, so those pieces may undercount.
- Magic Accuracy / Magic Attack Bonus are approximations and run a
  little under `/checkparam` on casters.
- Projected DPS in the side panel is an estimate, not a simulator —
  treat it as a target to chase, not a guarantee.

## Troubleshooting

- **Panel shows "waiting for data" / "not logged in":** load the addon
  after logging in, or wait a few seconds after zoning; then `//stats refresh`.
- **Numbers look stale after a gear swap:** `//stats refresh`. If a slot
  never updates, the piece probably has an augment string GearSwap-style
  exact matching can't resolve — check `//stats debug` and compare with
  `/checkparam`.
- **Two panels on screen:** you still have GearInfo loaded —
  `//lua unload GearInfo`.
- **Slow first load:** the first run parses every bag to build the item
  cache (`data\<character>_stats_cache.lua`). After that the cache is
  reused, so later loads are fast; new items are parsed on demand when
  equipped. If a stat looks wrong after re-augmenting a piece, run
  `//stats reparse` to rebuild the cache.
- **Lua errors on load:** make sure the whole `gearinfo\` folder came
  along when you copied stats, and that no file is blocked by Windows
  (right-click → Properties → Unblock, if it shows up after unzipping).
