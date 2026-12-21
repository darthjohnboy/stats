-- ffxi.lua — a native FFXI-window look: semi-transparent dark navy
-- panel (FFXI's own windows are navy, not black), a thin pale
-- blue-white frame, and a serif font like the game's UI text.
-- Uses the 'sections' layout: window title + divider, each tier of
-- stats in its own labeled section.
return {
    name = 'ffxi',
    font = 'Times New Roman',
    hdr_size = 10,   -- header + stat labels (bold)
    val_size = 8.5,   -- stat values (normal)
    pad = 6,
    cols = 4,
    cell_w = 9,    -- compact (v1.5.4): 9 is the tightest safe width —
                   -- 'Wyvern Lv' is the widest label at 9 chars, and
                   -- Resistances labels are bare element names in
                   -- the sections layout (see stats.lua)
    layout = 'sections',
    bg = { r = 22, g = 32, b = 58, alpha = 200 },
    -- Thin pale blue-white frame, FFXI-window style — 2px, and
    -- rounded corners like a real window.
    border_color = { 200, 215, 235 },
    border_size = 2,
    corner_radius = 10,
    -- Center-justified text, like a real window.
    text_align = 'center',
    -- Center the whole grid block under the title/headers (v1.5.3).
    center_grid = true,
    -- Subtle dark-navy gradient picture behind the text (same navy as
    -- the bg color, so it reads as the window even if the picture fails
    -- to load). image_alpha omitted = bg alpha (200).
    background_image = 'skins/backgrounds/ffxi.png',
    palette = {
        white  = {255, 255, 255}, dim    = {150, 160, 180},
        blue   = {170, 200, 240}, amber  = {230, 200, 130},
        red    = {255, 140, 140}, green  = {160, 220, 160},
        cyan   = {170, 220, 235}, purple = {200, 180, 230},
        orange = {235, 190, 130}, rose   = {255, 190, 200},
        header = {255, 255, 255},
    },
}
