-- ff1.lua — a classic Final Fantasy I (NES) menu window: the iconic
-- deep-blue panel, a white frame, and 8-bit-style text. Uses the
-- 'sections' layout: window title + divider, each tier of stats in its
-- own labeled section, all center-justified with rounded corners.
--
-- The shipped font is 'Courier New' (bold headers) — the most retro
-- look among stock Windows fonts. For the authentic 8-bit look, install
-- a true pixel font (e.g. the free "Press Start 2P" from Google Fonts)
-- and set font = 'Press Start 2P' below; the skin system uses any font
-- installed on the PC.
return {
    name = 'ff1',
    font = 'Courier New',
    hdr_size = 10,   -- header + stat labels (bold)
    val_size = 8.5,   -- stat values (normal)
    pad = 6,
    cols = 4,
    cell_w = 9,    -- compact (v1.5.4): 9 is the tightest safe width —
                   -- 'Wyvern Lv' is the widest label at 9 chars, and
                   -- Resistances labels are bare element names in
                   -- the sections layout (see stats.lua)
    layout = 'sections',
    -- The classic FF1 menu blue (0,0,168), near-flat, mostly opaque.
    bg = { r = 0, g = 0, b = 168, alpha = 220 },
    -- White frame, FF1-menu style — 2px, rounded corners.
    border_color = { 255, 255, 255 },
    border_size = 2,
    corner_radius = 10,
    -- Center-justified text, like a real FF window.
    text_align = 'center',
    -- Center the whole grid block under the title/headers (v1.5.3).
    center_grid = true,
    -- Near-flat deep-blue picture behind the text (same blue as the bg
    -- color, so it reads as the window even if the picture fails to
    -- load). image_alpha omitted = bg alpha (220).
    background_image = 'skins/backgrounds/ff1.png',
    palette = {
        white  = {255, 255, 255}, dim    = {140, 160, 210},
        blue   = {150, 190, 255}, amber  = {255, 215, 140},
        red    = {255, 120, 120}, green  = {140, 230, 140},
        cyan   = {140, 230, 255}, purple = {200, 170, 255},
        orange = {255, 190, 130}, rose   = {255, 180, 200},
        header = {255, 255, 255},
    },
}
