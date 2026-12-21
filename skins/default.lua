-- default.lua — the stats panel as it has always looked (v1.2.2).
-- This is the built-in fallback: any field another skin omits falls
-- back to the values here, so a skin can override a single color.
return {
    name = 'default',
    font = 'Consolas',
    hdr_size = 10,   -- header + stat labels (bold)
    val_size = 8.5,   -- stat values (normal)
    pad = 5,
    cols = 4,
    cell_w = 12,
    layout = 'grid',   -- one flat grid (the v1.2.2 look)
    bg = { r = 0, g = 0, b = 0, alpha = 170 },
    palette = {
        white  = {255, 255, 255}, dim    = {120, 120, 120},
        blue   = {120, 180, 255}, amber  = {255, 210, 120},
        red    = {255, 100, 100}, green  = {120, 255, 120},
        cyan   = {120, 255, 255}, purple = {205, 160, 255},
        orange = {255, 180, 120}, rose   = {255, 160, 190},
        header = {150, 200, 255},
    },
}
