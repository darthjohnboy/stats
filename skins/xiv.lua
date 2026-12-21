-- xiv.lua — an FFXIV-style look: dark blue-grey panel, light text,
-- blue header accent, slightly larger type (still readable at 4K).
-- Uses the 'sections' layout: window title + divider, each tier of
-- stats in its own labeled section, like an FFXIV window.
return {
    name = 'xiv',
    font = 'Consolas',
    hdr_size = 10.5,   -- header + stat labels (bold)
    val_size = 9,   -- stat values (normal)
    pad = 6,
    cols = 4,
    cell_w = 9,    -- compact (v1.5.4): 9 is the tightest safe width —
                   -- 'Wyvern Lv' is the widest label at 9 chars, and
                   -- Resistances labels are bare element names in
                   -- the sections layout (see stats.lua)
    layout = 'sections',
    bg = { r = 25, g = 35, b = 55, alpha = 200 },
    -- Muted gold/brass frame, FFXIV-window style — 2px, and rounded
    -- corners like a real window.
    border_color = { 150, 130, 90 },
    border_size = 2,
    corner_radius = 10,
    -- Center-justified text, like a real window.
    text_align = 'center',
    -- Center the whole grid block under the title/headers (v1.5.3).
    center_grid = true,
    -- Subtle dark blue-grey gradient picture behind the text (same
    -- blue-grey as the bg color, so it reads as the window even if the
    -- picture fails to load). image_alpha omitted = bg alpha (200).
    background_image = 'skins/backgrounds/xiv.png',
    palette = {
        white  = {235, 235, 235}, dim    = {140, 140, 150},
        blue   = {130, 190, 255}, amber  = {255, 210, 120},
        red    = {255, 110, 110}, green  = {130, 255, 130},
        cyan   = {130, 255, 255}, purple = {210, 170, 255},
        orange = {255, 185, 125}, rose   = {255, 170, 195},
        header = {140, 190, 255},
    },
}
