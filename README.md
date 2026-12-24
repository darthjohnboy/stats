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
   Both addons draw a stats panel and run the same packet handlers; running
   both defeats the point of a lightweight replacement.

No extra downloads. The item cache this addon
builds is saved as `data\<character>_stats_cache.lua`, separate from
GearInfo's cache, so the two never share files.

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
| `//stats panel on\|off\|toggle` | Toggle the side panel: buff icons + drawn uptime bars + weaponskill landed/crit/avg-damage breakdown, styled by the active skin (persists, draggable) |
| `//stats panel reset` (or `//stats reset`) | Reset side-panel session data |
| `//stats debug` | Print the key multi-attack / haste / TP numbers to chat |
| `//stats update` | Check GitHub for a newer version now and install it |
| `//stats update auto on\|off` | Turn the daily auto-update check on or off |
| `//stats help` | List commands |

Drag the panel anywhere — its position is saved when the addon unloads.

## Side panel (v1.6.0, icons/skin/bars v1.6.2, aligned columns v1.6.3, name-column fix v1.6.4)

`//stats panel on` opens a separate draggable window: buff uptime
(sampled once a second, % of session since reset) and a per-weaponskill
breakdown (count, landed %, crit % of landed, average damage) from
category-3 action packets. A multi-hit WS counts as one landed/missed
result, not per-hit accuracy. Off by default; `//stats panel reset`
clears the session.

The side panel follows the active skin (`//stats skin <name>`
restyles both panels: font, size, padding, background/border,
palette). Buff rows show the status icon and a drawn uptime bar
(green >= 80%, amber >= 50%, red below). Icons are looked up in
`icons/status/<buff id>.png|.bmp` inside the stats folder first
(drop your own pack there), then XivParty's
`assets/buffIcons/<id>.png`, then OmniWatch's `icons/status/`
cache, then extracted from the game DATs if the optional
`icon_extractor` library is present. With no icon or no Windower
images library, rows fall back to plain text with a `#` bar.

## Auto-update (v1.5.6)

stats updates itself from GitHub
([darthjohnboy/stats](https://github.com/darthjohnboy/stats)). Once a
day, about 15 seconds after load, it checks the `update.txt` manifest
in the repo; if a newer version is listed, every file in the manifest
is downloaded, syntax-checked, and only then moved into place, and the
addon reloads itself. The previous copy of each replaced file is kept
next to it as `<file>.bak`, so a bad update can be rolled back by
renaming the `.bak` files back. Only Lua files are auto-updated.

- `//stats update` — check now (also reports when already up to date).
- `//stats update auto off` — stop the daily check
  (`//stats update auto on` re-enables it). The setting lives in
  `data/update_state.txt` and is shared between multibox clients; the
  first client to check claims the day, and a lock file stops two
  clients downloading over each other.

Release checklist (maintainer): bump `_addon.version` in `stats.lua`
**and** the `version` line in `update.txt` together, list every file
that should ship in `update.txt`, then push — clients only see the
update when the manifest version is newer than theirs.

## Skins (v1.5.4)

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

v1.5.3: the panel is sized from the measured rendered lines, so the
text always fits inside the border on every skin (the old width came
from a stale character-width proxy and ran narrow on the window
skins). The xiv and ff1 skins condense their columns (`cell_w = 11`)
and the window skins center the whole grid block under the
title/headers (`center_grid = true`); the `default` skin keeps its
exact v1.5.2 layout. Fast Cast moved from Multi-Attack to Magic, and
Weapon Skill Damage + movement speed now share one "Extras" section
(`//stats hide extras`).

v1.5.4: the window skins shrink further — all three use `cell_w = 9`,
the tightest safe width ('Wyvern Lv' is the widest label at 9
characters). Resistances labels drop the 'Res ' prefix in the
sections layout (the header already says 'Resistances'), so no label
exceeds 9 characters there; the flat grid layout keeps the prefix,
since it has no headers to tell Resistances apart from Elements.

`//stats skin <name>` re-reads the skin file from disk every time, so
you can edit a skin and preview it at once with no `//lua r stats` —
a malformed file keeps the previous version and prints a warning.
`//stats skins` re-scans the folder, so a brand-new skin file shows up
without a reload.

To make your own, copy `skins/_template.lua.example` to
`skins/<yourname>.lua` and edit the values — the template lists every
field with a short comment, and `skins/README.md` has the full field
reference plus how to use your own background picture (drop any PNG
into `skins/backgrounds/` and set `background_image`). Any field you
leave out falls back to the `default` skin's value, so a skin can
override a single color.

## Hiding sections (v1.5.3)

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

## How it works (and why it's light)

Stats are computed by a vendored copy of the GearInfo engine
(`gearinfo/`: Statics, Gear_Processing, Calculator, Buff_Processing,
Packet_parsing, Action_Processing), loaded as a library by
`gearinfo/_loader.lua`. It reads your equipped gear, buffs, job traits,
merits and job points and produces the panel's numbers.

Recompute is **event-driven, not per-frame**: the addon watches a cheap
signature (equipped item ids + buff ids + job + pet presence + JP spent)
twice a second and only runs the expensive recompute when something
actually changed; buff gain/loss, job change and zone change flag it
immediately. The panel text itself re-renders once a second so the Call
Wyvern countdown ticks.

Extra stats the engine doesn't track (Weapon Skill Damage, Snapshot,
Enmity, Quick Magic, Spell Interruption Rate, gear Regen/Refresh,
"Cure potency II", elemental affinity glyphs, "Pet:"/"Wyvern:" pet stats)
are read from item descriptions and decoded augments in `stats.lua`.
Movement speed is the max across items, not a sum.

## What's in the numbers

- **Double/Triple/Quadruple Attack, Crit, Subtle Blow, Fast Cast:**
  gear + buff + job trait + job-point gift. (Job traits: WAR DA, THF TA,
  RDM Fast Cast, NIN/MNK/DNC Subtle Blow, SMN/PLD Refresh, WHM/RUN Regen.)
- **Store TP:** gear + buff + job trait + merits (×2 per merit) + JP gift,
  mirroring the sum inside the engine's TP-per-hit math.
- **Magic Accuracy / Magic Attack Bonus:** gear + buff + half your base INT
  (an approximation — magic skill isn't included, so it runs a
  little under `/checkparam` on casters).
- **Defense:** engine defense + Protect DEF (buff 40; tier estimated from
  your own job/level: I/II +50, III +90, IV +140, V +220).
- **Snapshot:** gear + buff + Flurry I (+15) / Flurry II (+30).
- **"Pet Alive:" gear** (e.g. Sroda pieces) counts toward your own DA/TA/QA/
  Crit/Subtle Blow only while a pet is actually out.
- **Wyvern JA haste (DRG):** each Spirit Link transfers wyvern EXP —
  (Empathy merits) levels per link, capped at 5 levels, +2% JA haste per
  level (cap +10%). Without Empathy merits there is no bonus. The count is
  bound to one wyvern and resets when you call a new one. Tracked by
  watching your own Spirit Link job-ability uses. At max level (5) the DRG
  also gets Double Attack +10% (the wyvern-max-level Gift effect) — added
  to your DA row.
- **JP gifts applied:** Double Attack Effect, Triple Attack Chance, Fast
  Cast Effect, Subtle Blow Effect, Magic Evasion Bonus, Snapshot Effect,
  Weapon Skill Damage. Other gifts are already covered by the engine's own
  paths — applying the full gift set would double-count Accuracy/Attack.

## Limitations

- **No pet-buff tracking from packets.** The engine's 0x076 handler
  only tracks party members. stats shows pet buffs only if they're
  exposed on the pet mob object (`pet.buffs`); otherwise the Buffs line
  is simply omitted. HP% and TP are reliable.
- **No march/roll/geo potency snooping.** Song/roll/geo potencies use
  GearInfo's static values, not per-cast packet snooping, so
  a March with unusual potency may read slightly off.
- **No food / Gain / Boost / Unity-JSE native-rank overlays**, no sim mode,
  no DPS, no party/target panels — none of that is in this addon.
- **Movement speed is gear only.** Buffs like Bolter's Roll,
  Mazurka, and Quickening aren't included.
- **Opaque "Path: X" augments** (Odyssey gear, some JSE pieces) can't be
  decoded from the augment string, so those pieces may undercount.
- **Wyvern Double Attack from job points is NOT included.** The
  "+3% DA per wyvern level at 1200 JP" claim is unverified, so it isn't added.
- **March haste uses GearInfo's static values** (Victory 126 / Advancing
  107 / Honor 163, in /1024 units), not per-cast values.

## Files

```
stats/
  stats.lua          Main addon: display, glue, pet/wyvern logic, commands
  updater.lua        GitHub auto-update module (shared)
  update.txt         Auto-update manifest (version + file list)
  README.md               This file
  data/                   Item cache (created on first run)
  gearinfo/
    _loader.lua           Engine loader
    Statics.lua           Engine globals / stat tables
    Gear_Processing.lua   Gear stat parsing (incl. set bonuses, augments)
    Calculator.lua        TP/hit, Dual Wield, haste, STP helpers
    Buff_Processing.lua   Buff aggregation + haste pipeline
    Packet_parsing.lua    Incoming-packet handlers (0x00A/061/062/063/0DD/076)
    Action_Processing.lua Action handler (COR rolls, songs, spells)
    res/                  Data tables (set bonuses, gifts, DW/MA gear,
                          Unity gear, BLU spells, COR rolls, bard songs,
                          geo spells)
```

Engine files are vendored from GearInfo and used here as the
computation layer only.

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
