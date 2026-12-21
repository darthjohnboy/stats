# stats skins

A skin controls how the panel looks — every visual aspect is a skin
field, all of them optional: omit a field and it falls back to the
`default` skin's value, so a skin can override a single color. Stat
computation is untouched; only the presentation changes.

## Commands

| Command | What it does |
|---|---|
| `//stats skin` | Show the current skin |
| `//stats skins` | List all available skins (re-scans the folder, so a brand-new file shows up without a reload) |
| `//stats skin <name>` | Switch skins immediately — the file is **re-read from disk every time**, so edit a skin file, run `//stats skin <name>`, and see the change at once with no `//lua r stats`. A malformed file keeps the previous version and prints a chat warning. |

The choice is saved at once and survives `//lua r stats` and restarts.

## Layouts

| Layout | Look |
|---|---|
| `grid` | One flat 4-column grid of label-over-value cells (the v1.2.2 look). The default when a skin omits `layout`. |
| `sections` | Window look: title, a divider line under it, then each tier of stats in its own labeled section (Attributes, Melee, Multi-Attack, Haste, TP & Dual Wield, Magic, Defense, Ranged, Elements, Resistances, Extras, Pet). Sections only appear when they have stats — no Pet section without a pet. |

## Shipped skins

| Skin | Look |
|---|---|
| `default` | The panel as it has always looked (v1.2.2): Consolas 14/12, black background at alpha 170, 4 columns, flat `grid` layout. No border, no picture. |
| `xiv` | FFXIV-style: dark blue-grey background (25,35,55 at alpha 200), light text, blue header accent, slightly larger type (15/13), `sections` layout, a 2px muted gold frame with rounded corners, center-justified text, and a subtle dark blue-grey gradient picture behind the text. |
| `ffxi` | Native FFXI-window look: semi-transparent dark navy background (22,32,58 at alpha 200), a 2px pale blue-white frame with rounded corners, center-justified text, and a serif font (Times New Roman) like the game's UI text, `sections` layout, white titles, and a subtle dark navy gradient picture behind the text. |
| `ff1` | Classic Final Fantasy I (NES) menu window: the iconic deep-blue panel (0,0,168 at alpha 220), a 2px white frame with rounded corners, center-justified text, and a retro monospace font ('Courier New' bold headers). `sections` layout, white titles, near-flat deep-blue picture behind the text. For the authentic 8-bit look, install the free "Press Start 2P" font (Google Fonts) and set `font = 'Press Start 2P'` in the skin — the skin system uses any font installed on the PC. |

## Background pictures

A skin can set `background_image` to a picture (path relative to the
addon folder, e.g. `skins/backgrounds/ffxi.png`). The picture is
stretched to fill the panel and sits behind the text; the border frame
still draws around it. If the file is missing, the panel falls back to
the solid bg color and prints a chat warning — never a blank panel.

Two subtle gradients ship with the addon so the feature works out of
the box: `skins/backgrounds/ffxi.png` (dark navy),
`skins/backgrounds/xiv.png` (dark blue-grey), and
`skins/backgrounds/ff1.png` (near-flat FF1 menu blue). All three are
dark and low-contrast so the white text stays readable, and all three
are rounded PNGs with transparent corners to match the window skins'
rounded frames.

**Use your own picture:** drop any PNG into `skins/backgrounds/`
(e.g. `skins/backgrounds/mine.png`), then set
`background_image = "skins/backgrounds/mine.png"` in the skin file (or
a copy of it) and run `//stats skin <name>`. Ideal picture: dark,
low-contrast, roughly the panel's shape (wide — about 51 characters
wide — and tall enough for all the sections). A busy or bright picture
will fight the text; if the text gets hard to read, add a
`stroke_color` + `stroke_width` outline (see below) or dim the picture
with `image_alpha`.

## Making your own skin

1. Copy `_template.lua.example` to `<yourname>.lua` in this folder
   (e.g. `bruno.lua`). The template lists **every** field with a short
   comment — it is a valid skin as-is.
2. Edit the values.
3. `//stats skin <yourname>` to preview it instantly. Edit again,
   run the command again — no reload needed. `//stats skins` lists it
   as soon as the file exists.

## Fields

Every field is optional. "Default" is what a skin gets when it omits
the field (usually the `default` skin's value or the long-standing
behavior).

| Field | Type | Default | What it does |
|---|---|---|---|
| `name` | string | file name | Display name |
| `font` | string | `'Consolas'` | Base font, e.g. `'Consolas'`, `'Arial'`, `'Times New Roman'` |
| `hdr_size` | number | 14 | Header + stat-label size, bold |
| `val_size` | number | 12 | Stat-value size |
| `pad` | number | 5 | Padding in pixels between background edge and text |
| `cols` | number | 4 | Grid columns per row |
| `cell_w` | number | 12 | Character width of one grid cell. The shipped window skins (xiv, ffxi, ff1) use 9 (compact — the columns sit closer together); 9 is the tightest safe width, since 'Wyvern Lv' is the widest label at 9 characters. In the sections layout the Resistances labels are bare element names, so no label there exceeds 9 characters either. The panel width follows the compact content automatically. |
| `layout` | string | `'grid'` | `'grid'` (flat grid) or `'sections'` (window: title + divider, labeled sections) |
| `bg.r/g/b` | 0–255 | black | Background color |
| `bg.alpha` | 0–255 | 170 | Background opacity (0 invisible, 255 solid) |
| `border_color` | {r,g,b} | none | Frame color (a real border around the panel). Omit it for no border. |
| `border_size` | number (px) | 0 | Frame thickness in pixels (0 = no border). On a rounded-corner skin the frame is a stretched outline image, so the rendered thickness is approximate (~2px for `border_size = 2`). |
| `corner_radius` | number (px) | 0 | Rounded corners: 0 = square corners (the classic look); any positive value = rounded corners from the shipped rounded assets (rendered radius ~10px at a typical panel size, scaling slightly with the panel). A skin's own background picture should itself be a rounded PNG with transparent corners, or its square corners will stick out past the rounded frame. |
| `text_align` | string | `'left'` | Text alignment for the title, section headers, and free-text lines: `'left'` (classic — title/headers keep their centered padding, free text left-aligned), `'center'` (true pixel centering), `'right'`. Grid cells are always centered within their columns, in every mode. |
| `center_grid` | bool | false | Center the whole grid block under the title/headers instead of anchoring the first column at the left padding. The shipped window skins (xiv, ffxi, ff1) set this; the `default` skin keeps its left-anchored grid. |
| `background_image` | string | none | Picture path relative to the addon folder, e.g. `'skins/backgrounds/ffxi.png'`. Stretched to fill the panel. Missing file → solid bg color + chat warning. |
| `image_alpha` | 0–255 or 0–1 | `bg.alpha` | How opaque the background picture is |
| `title` | string | nil | Window title text. Omit it for your character name + job (as always); set a string to rename the window. |
| `title_color` | {r,g,b} | `palette.header` | Title color |
| `title_font` | string | `font` | Title font |
| `title_size` | number | `hdr_size` | Title size |
| `show_title` | bool | true | `false` hides the title line entirely |
| `section_header_color` | {r,g,b} | `palette.header` | Section-header color (sections layout) |
| `section_header_font` | string | `font` | Section-header font |
| `section_header_size` | number | `hdr_size` | Section-header size |
| `section_header_style` | string | `'dashes'` | Header format: `'dashes'` (`-- Name --`), `'brackets'` (`[ Name ]`), `'plain'` (`Name`), `'line'` (`=== Name ===`). Unknown → `'dashes'`. |
| `show_section_headers` | bool | true | `false` hides the section-header lines (sections still grouped, just no header) |
| `label_color` | {r,g,b} | `palette.white` | Base label color (a cell falls back to this when it has no category color; the palette still drives the per-type colors) |
| `value_color` | {r,g,b} | `palette.white` | Base value color |
| `value_font` | string | `font` | Values in a different font from the headers |
| `line_spacing` | number (px) | 0 | Extra vertical space between lines |
| `section_spacing` | number | 0 | Blank lines between sections (sections layout) |
| `hidden_sections` | list of strings | none | Sections to hide entirely, matched by display name (case-insensitive; `'pet'` matches the pet section). Unknown names ignored. E.g. `{ 'Elements', 'Resistances' }`. |
| `section_order` | list of strings | nil | Section display order — listed sections render first, in this order; unlisted sections follow in normal order. Matched by display name (case-insensitive; `'pet'` matches the pet section). Unknown names ignored. |
| `stroke_color` | {r,g,b} | none | Text outline color (helps readability over a picture). Needs `stroke_width` > 0. |
| `stroke_width` | number (px) | 0 | Text outline thickness (0 = no outline) |
| `palette.white` | {r,g,b} | — | Default value color / reset |
| `palette.dim` | {r,g,b} | — | Zero values |
| `palette.blue` | {r,g,b} | — | Accuracy / Attack / Evasion / Defense |
| `palette.amber` | {r,g,b} | — | Multi-attack / crit / TP economy, pet section |
| `palette.red` | {r,g,b} | — | Haste |
| `palette.green` | {r,g,b} | — | TP per hit / Dual Wield, negative damage taken |
| `palette.cyan` | {r,g,b} | — | Caster stats, capped haste |
| `palette.purple` | {r,g,b} | — | Damage taken / defenses |
| `palette.orange` | {r,g,b} | — | Elemental affinity / resistances |
| `palette.rose` | {r,g,b} | — | Primary stats (STR/DEX/…) |
| `palette.header` | {r,g,b} | — | Player-name header line |

Colors can be written either way: `{255, 255, 255}` or
`{r = 255, g = 255, b = 255}`.

A file that fails to load (syntax error, doesn't return a table) is
skipped with a chat warning and the other skins still work. Files
starting with `_` are ignored.
