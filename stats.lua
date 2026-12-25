-- ═══════════════════════════════════════════════════════════════════════════
-- stats.lua — standalone Windower 4 addon
-- ═══════════════════════════════════════════════════════════════════════════
-- A lightweight, in-game stats panel. No Python overlay, no UDP,
-- no party/target/DPS/chat/marketplace panels.
--
-- Shows (computed live from equipped gear + buffs + traits + gifts):
--   Accuracy / Attack (main + off-hand + ranged), Evasion, Defense,
--   Double / Triple / Quadruple Attack, Crit rate / Crit damage,
--   Store TP, Fast Cast, Subtle Blow, Haste (gear / magic / JA / total),
--   TP per hit, Hits to WS, Dual Wield (gear / trait / needed),
--   Magic Accuracy / Magic Attack Bonus, Cure Potency, DT / PDT / MDT / BDT,
--   Magic Evasion / Magic Def. Bonus, primary stats, elemental affinity,
--   and a pet section (wyvern HP/TP/buffs, wyvern level + JA haste,
--   Call Wyvern recast, pet Double Attack from gear).
--
-- Where the numbers come from:
--   * Gear/buff parsing and the acc/att/eva/def formulas: the vendored
--     GearInfo engine in gearinfo/ (sebyg666/GearInfo). stats calls
--     _gi.refresh_all() and
--     _gi.compute_player_stats() and layers the extras on top.
--   * Multi-hit / crit / subtle blow / fast cast / store TP totals are
--     gear + buff + innate job trait + job-point gift, following
--     the compute-stats layering. The job-trait table is
--     copied in (BG-wiki data); the gift allow-list matches
--     the standard list (Fast Cast, Double Attack, Triple Attack, Subtle Blow,
--     Magic Evasion, Snapshot only — everything else a gift grants is
--     already covered by the engine's own paths).
--   * Magic Accuracy / Magic Attack Bonus use the approximation:
--     gear + buff value, plus half your base INT. Magic skill is NOT
--     included, so the number runs a little under /checkparam on casters.
--   * Haste uses GearInfo's buff potencies (static march values), NOT
--     per-cast snooping — a march's exact potency may differ
--     by a fraction of a percent from the panel.
--   * The engine does not parse a few stats, so stats reads them
--     straight from item descriptions + augments: Weapon Skill Damage,
--     Snapshot, Enmity, Quick Magic, Spell Interruption Rate, Movement
--     Speed, gear Regen/Refresh, "Cure potency II", elemental affinity
--     glyphs, and "Pet:"/"Wyvern:" pet stats.
--   * Gear with opaque "Path: X" augments (Odyssey gear, some JSE
--     pieces) can't be read by the GearInfo parser, so those pieces may
--     undercount. Same limitation as vanilla GearInfo.
--   * Unity-augmented gear assumes Unity rank 1 (max). Change it with
--     //stats rank <1-11> if your Unity rank is lower.
--   * Pet buffs: shown only if Windower exposes them on the pet mob
--     object (pet.buffs). If your Windower build doesn't, the Buffs line
--     is omitted — HP/TP/level/recast still show.
--
-- The panel recomputes ONLY when something actually changes (equipped
-- gear, buffs, job, zone, wyvern Spirit Link count) — checked twice a
-- second against a cheap signature. The text re-renders once a second so
-- the Call Wyvern countdown ticks. Nothing runs every frame; that is the
-- whole point of this addon.
--
-- Skins: the panel's look (sizes, padding, grid, background,
-- palette) comes from a named skin in skins/ — see skins/README.md.
-- //stats skin <name> switches immediately, //stats skins lists them,
-- and the choice persists across reloads. The built-in 'default' skin
-- is the exact v1.2.2 look.
-- ═══════════════════════════════════════════════════════════════════════════

_addon.name = 'stats'
_addon.author = 'Bruno — engine: GearInfo (sebyg666)'
_addon.version = '1.7.1'
_addon.commands = {'stats', 'sp'}

local texts  = require('texts')
local config = require('config')
-- `images` is optional: older Windower builds may not ship the library.
-- A missing library can never break the addon — background pictures and
-- borders just don't draw (a skin that asks for one gets a chat warning).
local _has_images, images = pcall(require, 'images')
if not _has_images then images = nil end

-- GitHub auto-update (updater.lua, shared module). Optional: if the
-- file is missing or fails to load, the addon runs normally and only
-- //stats update reports the problem.
local _ok_updater, updater = pcall(dofile, windower.addon_path .. 'updater.lua')
if not _ok_updater or type(updater) ~= 'table' then
    updater = {
        init = function() end,
        command = function()
            windower.add_to_chat(167, 'Stats: updater.lua missing or failed to load.')
        end,
    }
end

-- ── Settings (position persists via the config lib on unload) ─────────────
local sp_settings = config.load({
    pos     = { x = 200, y = 200 },
    visible = true,
    skin    = 'default',
    -- Command-managed hidden sections (//stats hide/show), stored as
    -- lowercase canonical keys ('elements', 'pet', ...).
    hidden  = {},
    side_panel = false,
    side_pos = { x = 560, y = 200 },
})

-- ── Skins ────────────────────────────────────────────────────────────────
-- A skin controls the panel's look: font, header/value sizes, padding,
-- grid (columns / cell width), layout ('grid' or 'sections'), background
-- color + alpha, and the palette.
-- Skins live in skins/ (one file per skin, each returning a table);
-- switch with //stats skin <name>, list with //stats skins.
-- SP_DEFAULT_SKIN is the built-in fallback: it reproduces the v1.2.2 look
-- exactly, and any field a skin file omits falls back to it, so a skin
-- can override a single color. The SP_* / C_* locals below hold the
-- ACTIVE skin's values (updated by sp_apply_skin()); the render code
-- reads them, so switching skins re-renders immediately, no reload.
local SP_DEFAULT_SKIN = {
    name = 'default',
    font = 'Consolas',
    hdr_size = 10,   -- header + stat labels (bold)
    val_size = 8.5,   -- stat values (normal)
    pad = 5,
    cols = 4,
    cell_w = 12,
    -- Layout: 'grid' (one flat 4-column grid, the v1.2.2 look) or
    -- 'sections' (FFXIV-window look: title + divider, each tier of
    -- stats in its own labeled section). A skin that omits layout
    -- gets 'grid'.
    layout = 'grid',
    bg = { r = 0, g = 0, b = 0, alpha = 170 },
    palette = {
        white  = {255, 255, 255}, dim    = {120, 120, 120},
        blue   = {120, 180, 255}, amber  = {255, 210, 120},
        red    = {255, 100, 100}, green  = {120, 255, 120},
        cyan   = {120, 255, 255}, purple = {205, 160, 255},
        orange = {255, 180, 120}, rose   = {255, 160, 190},
        header = {150, 200, 255},
    },
    -- Window border: a real frame around the panel, drawn as four thin
    -- image prims (a texts backing rect would cover a background
    -- picture — all text renders above all images in Windower).
    -- border_size 0 = no border (the default look).
    border_color = nil,   -- {r, g, b} frame color; nil = no border
    border_size = 0,      -- frame thickness in pixels (0 = none)
    -- Background picture: path relative to the addon folder, e.g.
    -- 'skins/backgrounds/ffxi.png'. Stretched to fill the panel. A
    -- missing file falls back to the solid bg color with a warning.
    background_image = nil,
    image_alpha = nil,    -- 0-255 (or a 0-1 fraction); nil = bg.alpha
    -- Window title: nil = your character name + job (as always).
    -- Set a string to rename the window (e.g. 'Stats').
    title = nil,
    title_color = nil,    -- nil = palette.header
    title_font = nil,     -- nil = font
    title_size = nil,     -- nil = hdr_size
    show_title = true,    -- false hides the title line entirely
    -- Section headers (sections layout): nil = header color/font/size.
    section_header_color = nil,
    section_header_font = nil,
    section_header_size = nil,
    -- Header format: 'dashes' (-- Name --), 'brackets' ([ Name ]),
    -- 'plain' (Name), 'line' (=== Name ===). Unknown = 'dashes'.
    section_header_style = 'dashes',
    show_section_headers = true,  -- false hides the header lines
    -- Base label/value colors (the palette still drives per-type
    -- colors — DA/TA/haste/etc. — as it does now).
    label_color = nil,    -- nil = palette.white
    value_color = nil,    -- nil = palette.white
    value_font = nil,     -- nil = font (values in a different font)
    line_spacing = 0,     -- extra pixels between lines
    section_spacing = 0,  -- blank lines between sections (sections layout)
    -- Sections to hide / reorder, matched by display name
    -- (case-insensitive; 'pet' matches the pet section). Unknown names
    -- are ignored. nil = hide nothing / normal order.
    hidden_sections = nil,
    section_order = nil,
    -- Text outline (helps readability over a picture background).
    -- stroke_color nil or stroke_width 0 = no outline.
    stroke_color = nil,   -- {r, g, b}
    stroke_width = 0,
    -- Rounded corners: 0 = square corners (the classic look). Any
    -- positive value = rounded corners, drawn from the shipped rounded
    -- assets (rounded_fill / rounded_outline) — the rendered radius is
    -- about 10px at a typical panel size and scales slightly with the
    -- panel, since the assets are stretched to fit. A custom skin that
    -- wants rounded corners should use a background picture that is
    -- itself a rounded PNG with transparent corners, or the square
    -- picture will stick out past the rounded frame.
    corner_radius = 0,
    -- Text alignment for the title, section headers, and free-text
    -- lines (buffs / loading messages): 'left' (the classic behavior —
    -- title and headers keep their centered padding, free text is
    -- left-aligned), 'center' (true pixel centering), or 'right'.
    -- Grid cells are always centered within their columns, in every
    -- mode. Default: 'left'.
    text_align = 'left',
}

-- The grid is 4 columns; each row of cells renders as TWO text lines: a
-- label line (category-colored) over a value line. That's the GearInfo
-- box look, minus the box borders — a single `texts` string can't draw
-- borders, but the stacked label/value + colors give the same scannability.
-- (Defined up here, before the display section, because sp_apply_lines
-- sizes the background from SP_PANEL_W; Lua locals only exist after
-- their declaration, so a later definition would read as a nil global.)
local SP_COLS = SP_DEFAULT_SKIN.cols
local SP_CELL_W = SP_DEFAULT_SKIN.cell_w
local SP_GAP = ' '
local SP_PANEL_W = SP_COLS * SP_CELL_W + (SP_COLS - 1) * #SP_GAP

-- ── Display: per-line primitives (headers bigger than values) ─────────────
-- Windower's `texts` applies ONE font size + bold to a whole panel, so
-- headers can't be bigger than values in a single object. The panel is
-- therefore built from one `windower.text` primitive per line, each with
-- its own size/bold, positioned absolutely. A `texts` object provides the
-- dark background + drag handle; the line primitives are re-positioned
-- under it whenever it moves.
local SP_HDR_SIZE = SP_DEFAULT_SKIN.hdr_size
local SP_VAL_SIZE = SP_DEFAULT_SKIN.val_size
local SP_FONT = SP_DEFAULT_SKIN.font
local SP_PAD = SP_DEFAULT_SKIN.pad
local SP_LAYOUT = SP_DEFAULT_SKIN.layout or 'grid'
-- New skin fields (all assigned by sp_apply_skin(); defaults below are
-- the built-in 'default' skin's behavior).
local SP_BORDER_SIZE, SP_BORDER_COLOR = 0, nil
local SP_CORNER_RADIUS, SP_TEXT_ALIGN = 0, 'left'
local SP_BG_R, SP_BG_G, SP_BG_B = 0, 0, 0
local SP_TITLE, SP_TITLE_COLOR, SP_TITLE_FONT, SP_TITLE_SIZE = nil, nil, nil, nil
local SP_SHOW_TITLE = true
local SP_SECTION_COLOR, SP_SECTION_FONT, SP_SECTION_SIZE = nil, nil, nil
local SP_SECTION_STYLE = 'dashes'
local SP_SHOW_SECTION_HEADERS = true
local SP_LABEL_COLOR, SP_VALUE_COLOR, SP_VALUE_FONT = nil, nil, nil
local SP_LINE_SPACING, SP_SECTION_SPACING = 0, 0
local SP_CENTER_GRID = false
-- True when the active skin is sized from the measured rendered
-- lines (v1.5.3); false for the built-in 'default' skin, which
-- keeps the v1.5.2 proxy sizing exactly. Set by sp_apply_skin().
local SP_USE_MEASURED = false
local SP_HIDDEN, SP_ORDER = {}, {}
-- Command-managed hidden sections (//stats hide/show), persisted in
-- sp_settings.hidden. Populated from the saved settings at load; the
-- effective hidden set is the union of this and the active skin's
-- hidden_sections (see sp_rebuild_hidden).
local SP_CMD_HIDDEN = {}
do
    if type(sp_settings.hidden) == 'table' then
        for _, k in ipairs(sp_settings.hidden) do
            if type(k) == 'string' and k ~= '' then
                SP_CMD_HIDDEN[k:lower()] = true
            end
        end
    end
end
local SP_STROKE_COLOR, SP_STROKE_WIDTH = nil, 0
local SP_BG_IMAGE, SP_IMAGE_ALPHA, SP_BG_ALPHA = nil, nil, 170
-- Panel size in pixels (set by sp_apply_lines from the bg text extents;
-- the background picture and the border frame are sized from these).
local sp_panel_w_px, sp_panel_h_px = 0, 0

local sp_bg = texts.new('', {
    pos   = sp_settings.pos,
    text  = { font = SP_FONT, size = SP_HDR_SIZE, alpha = 0,
              red = 255, green = 255, blue = 255 },
    bg    = { alpha = 170, red = 0, green = 0, blue = 0, visible = true },
    flags = { draggable = true, bold = false },
    padding = SP_PAD,
})

-- Exact line heights + character widths, measured once at load
-- (fallbacks: height size + 4, width size * 0.6). The character widths
-- matter because labels (header size) and values (value size) have
-- different advances — a value line laid out by character count would
-- drift left of its labels, so sp_value_line positions values by pixel.
-- Title / section-header lines can use their own font + size, so those
-- heights are measured too (sp_h_title / sp_h_sec); any other size
-- falls back to size + 4 in sp_line_h().
local sp_h_hdr, sp_h_val, sp_h_title, sp_h_sec = 0, 0, 0, 0
local sp_w_hdr, sp_w_val = 0, 0
-- Space widths (measured alongside the character widths). They matter
-- because cell centering pads with SPACES: in a proportional font
-- (Times New Roman) a space is much narrower than 'X', so padding by
-- character count leaves labels visibly left of center. Measuring the
-- space width makes the padding land in pixels. (For a monospace font
-- the space width equals the character width, so this changes nothing.)
local sp_w_space_hdr, sp_w_space_val = 0, 0
-- Re-measure line heights + character widths for the active skin's
-- font/sizes (called at load and on every skin switch).
local function sp_measure_one(font, size)
    local h, w, ws = size + 4, size * 0.6, size * 0.6
    pcall(function()
        local tmp = 'stats_measure_tmp'
        windower.text.create(tmp)
        windower.text.set_font(tmp, font)
        windower.text.set_text(tmp, 'X')
        windower.text.set_visibility(tmp, false)
        windower.text.set_font_size(tmp, size)
        local _, hh = windower.text.get_extents(tmp)
        windower.text.set_text(tmp, 'XXXXXXXXXX')
        local w10 = windower.text.get_extents(tmp)
        -- Space width: 'X' + 10 spaces + 'X' minus 'XX', per space.
        -- (The X's on either side stop any trailing-space trimming
        -- from eating the measurement.)
        windower.text.set_text(tmp, 'X          X')
        local w_sp = windower.text.get_extents(tmp)
        windower.text.set_text(tmp, 'XX')
        local w_xx = windower.text.get_extents(tmp)
        windower.text.delete(tmp)
        if hh and hh > 0 then h = hh end
        if w10 and w10 > 0 then w = w10 / 10 end
        if w_sp and w_xx and w_sp > w_xx then
            local s = (w_sp - w_xx) / 10
            if s > 0 then ws = s end
        end
    end)
    return h, w, ws
end
local function sp_measure_font()
    sp_h_hdr, sp_w_hdr, sp_w_space_hdr =
        sp_measure_one(SP_FONT, SP_HDR_SIZE)
    sp_h_val, sp_w_val, sp_w_space_val =
        sp_measure_one(SP_VALUE_FONT or SP_FONT, SP_VAL_SIZE)
    if SP_TITLE_FONT == SP_FONT and SP_TITLE_SIZE == SP_HDR_SIZE then
        sp_h_title = sp_h_hdr
    else
        sp_h_title = sp_measure_one(SP_TITLE_FONT or SP_FONT,
                                     SP_TITLE_SIZE or SP_HDR_SIZE)
    end
    if SP_SECTION_FONT == SP_FONT and SP_SECTION_SIZE == SP_HDR_SIZE then
        sp_h_sec = sp_h_hdr
    else
        sp_h_sec = sp_measure_one(SP_SECTION_FONT or SP_FONT,
                                  SP_SECTION_SIZE or SP_HDR_SIZE)
    end
end
sp_measure_font()

-- Line height for a rendered line, from its effective font + size.
-- Measured heights are used when the line matches one of the four
-- measured pairs; anything else falls back to size + 4.
local function sp_line_h(font, size)
    if size == SP_HDR_SIZE and font == SP_FONT then return sp_h_hdr end
    if size == SP_VAL_SIZE and font == (SP_VALUE_FONT or SP_FONT) then
        return sp_h_val
    end
    if size == (SP_TITLE_SIZE or SP_HDR_SIZE)
       and font == (SP_TITLE_FONT or SP_FONT) then return sp_h_title end
    if size == (SP_SECTION_SIZE or SP_HDR_SIZE)
       and font == (SP_SECTION_FONT or SP_FONT) then return sp_h_sec end
    return size + 4
end

-- ── Background picture + border frame (image prims) ─────────────────────
-- Layering in Windower: ALL images render below ALL text objects, and
-- images draw in creation order among themselves. Two consequences:
--   * The background picture is an image prim — it sits below the text,
--     but the main texts background would cover it, so when a picture is
--     shown the main bg goes transparent (alpha 0) and stays on as the
--     (invisible) drag handle + sizing reference.
--   * The border is four thin image prims (top/bottom/left/right) using
--     a shipped 1x1 white texture tinted to the border color — or, when
--     the skin wants rounded corners, a single rounded-outline image.
--     A texts backing rect was NOT used: a texts object renders above
--     the picture and its solid bg would hide the picture entirely.
-- Rounded corners (corner_radius > 0): the background is a shipped
-- white rounded-rectangle PNG (rounded_fill) tinted to the bg color,
-- and the frame is a shipped white rounded-rectangle outline PNG
-- (rounded_outline) tinted to the border color. Both are stretched to
-- the panel size, so the rendered corner radius scales slightly with
-- the panel (radius 12 at 512px wide is ~10px on a ~440px-wide panel)
-- and is slightly elliptical on a tall panel — acceptable for a subtle
-- radius. A skin's own background picture should itself be a rounded
-- PNG with transparent corners, or its square corners will stick out
-- past the rounded frame.
-- The picture and the frame are positioned/sized from the panel pixel
-- size in sp_apply_lines, and follow drags via sp_sync_lines_to_bg.
local SP_WHITE_TEX = 'skins/backgrounds/white1x1.png'
local SP_ROUND_FILL_TEX = 'skins/backgrounds/rounded_fill.png'
local SP_ROUND_OUTLINE_TEX = 'skins/backgrounds/rounded_outline.png'
local sp_bg_image, sp_bg_image_path, sp_bg_image_warned = nil, nil, nil
local sp_border_edges, sp_border_warned = nil, nil
local sp_round_fill, sp_round_outline = nil, nil

local function sp_file_exists(path)
    local ok, f = pcall(io.open, path, 'rb')
    if ok and f then f:close() return true end
    return false
end

-- Create one images object (pcall-wrapped: a bad path must never crash
-- the addon). fit = false so the texture stretches to the size we set
-- instead of forcing the prim to the texture's size.
local function sp_make_image(abs_path, color, alpha)
    if not images then return nil end
    local ok, img = pcall(images.new, {
        pos = { x = sp_settings.pos.x, y = sp_settings.pos.y },
        size = { width = 1, height = 1 },
        color = { alpha = alpha or 255,
                  red = color and color[1] or 255,
                  green = color and color[2] or 255,
                  blue = color and color[3] or 255 },
        texture = { path = abs_path, fit = false },
        draggable = false,
        visible = false,
    })
    if not ok or not img then return nil end
    return img
end

local function sp_image_active()
    return sp_bg_image ~= nil or sp_round_fill ~= nil
end

local function sp_border_active()
    return (sp_border_edges ~= nil or sp_round_outline ~= nil)
        and SP_BORDER_SIZE and SP_BORDER_SIZE > 0
        and SP_BORDER_COLOR ~= nil
end

-- (Re)build the picture + frame objects for the current skin. Called
-- from sp_apply_skin (and only there — positioning/sizing happens in
-- sp_apply_lines / sp_sync_lines_to_bg). The objects are dropped and
-- rebuilt in a fixed creation order every time so the layering is
-- always right: rounded fill (bottom) -> background picture ->
-- rounded outline or square edge frame (top). This runs only on a skin
-- switch, so the texture reload cost is negligible.
local function sp_sync_skin_visuals()
    -- Drop everything first.
    if sp_bg_image then pcall(images.destroy, sp_bg_image) end
    sp_bg_image, sp_bg_image_path = nil, nil
    if sp_round_fill then pcall(images.destroy, sp_round_fill) end
    sp_round_fill = nil
    if sp_round_outline then pcall(images.destroy, sp_round_outline) end
    sp_round_outline = nil
    if sp_border_edges then
        for _, e in pairs(sp_border_edges) do
            pcall(images.destroy, e)
        end
        sp_border_edges = nil
    end
    local want_round = SP_CORNER_RADIUS and SP_CORNER_RADIUS > 0
    local want_border = SP_BORDER_SIZE and SP_BORDER_SIZE > 0
                        and SP_BORDER_COLOR ~= nil
    if not images then
        if (SP_BG_IMAGE or want_round or want_border)
           and sp_bg_image_warned ~= 'no-images-lib' then
            windower.add_to_chat(207, '[stats] background picture / '
                .. 'rounded corners / border need the Windower images '
                .. 'library, which is missing — using the solid '
                .. 'background color with no border')
            sp_bg_image_warned = 'no-images-lib'
        end
        pcall(function() sp_bg:bg_alpha(SP_BG_ALPHA) end)
        return
    end
    -- ── Rounded fill (bottom layer) ──
    if want_round then
        local abs = windower.addon_path .. SP_ROUND_FILL_TEX
        if sp_file_exists(abs) then
            sp_round_fill = sp_make_image(
                abs, { SP_BG_R, SP_BG_G, SP_BG_B }, SP_BG_ALPHA)
        end
        if not sp_round_fill and sp_bg_image_warned ~= 'no-round-fill' then
            windower.add_to_chat(207, '[stats] rounded-corner background'
                .. ' not found (' .. SP_ROUND_FILL_TEX
                .. ') — using the square background instead')
            sp_bg_image_warned = 'no-round-fill'
        end
    end
    -- ── Background picture ──
    if SP_BG_IMAGE then
        local abs = windower.addon_path .. SP_BG_IMAGE
        if sp_file_exists(abs) then
            sp_bg_image = sp_make_image(abs, {255, 255, 255},
                                        SP_IMAGE_ALPHA or 255)
            if sp_bg_image then sp_bg_image_path = abs end
        end
        if not sp_bg_image and sp_bg_image_warned ~= abs then
            windower.add_to_chat(207, '[stats] background image not'
                .. ' found: ' .. SP_BG_IMAGE
                .. ' — using the solid background color')
            sp_bg_image_warned = abs
        end
    end
    -- ── Border frame (top layer) ──
    if want_border then
        if want_round then
            local abs = windower.addon_path .. SP_ROUND_OUTLINE_TEX
            if sp_file_exists(abs) then
                sp_round_outline = sp_make_image(abs, SP_BORDER_COLOR, 255)
            end
            if not sp_round_outline then
                -- Rounded outline missing: fall back to the square
                -- four-edge frame so the border still shows.
                if sp_border_warned ~= 'no-round-outline' then
                    windower.add_to_chat(207, '[stats] rounded border'
                        .. ' not found (' .. SP_ROUND_OUTLINE_TEX
                        .. ') — using the square border instead')
                    sp_border_warned = 'no-round-outline'
                end
            end
        end
        if not sp_round_outline then
            local white = windower.addon_path .. SP_WHITE_TEX
            if sp_file_exists(white) then
                local edges, ok_all = {}, true
                for _, side in ipairs({'top', 'bottom', 'left', 'right'}) do
                    local e = sp_make_image(white, SP_BORDER_COLOR, 255)
                    if e then edges[side] = e else ok_all = false end
                end
                if ok_all then
                    sp_border_edges = edges
                else
                    for _, e in pairs(edges) do
                        pcall(images.destroy, e)
                    end
                    sp_border_edges = nil
                end
            end
            if not sp_border_edges and sp_border_warned ~= white then
                windower.add_to_chat(207, '[stats] border frame could not'
                    .. ' be created (missing ' .. SP_WHITE_TEX
                    .. ') — the panel has no border')
                sp_border_warned = white
            end
        end
    end
    -- When a picture or the rounded fill is shown the solid bg goes
    -- transparent (the picture/fill IS the background); otherwise the
    -- solid bg is the panel.
    pcall(function()
        sp_bg:bg_alpha((sp_bg_image or sp_round_fill) and 0 or SP_BG_ALPHA)
    end)
end

-- Position + size the picture and the frame from the panel's top-left
-- corner (bx, by) and its pixel size (sp_panel_w_px / sp_panel_h_px).
-- Called from sp_apply_lines (after the bg is sized) and from
-- sp_sync_lines_to_bg (on drag). vis overrides the panel visibility
-- (sp_show_panel passes its own show flag, e.g. false on unload).
local function sp_sync_visuals_to_bg(bx, by, vis)
    if vis == nil then vis = sp_settings.visible end
    if sp_round_fill then
        pcall(function() sp_round_fill:pos(bx, by) end)
        pcall(function()
            sp_round_fill:size(sp_panel_w_px, sp_panel_h_px)
        end)
        pcall(function() sp_round_fill:visible(vis) end)
    end
    if sp_bg_image then
        pcall(function() sp_bg_image:pos(bx, by) end)
        pcall(function()
            sp_bg_image:size(sp_panel_w_px, sp_panel_h_px)
        end)
        pcall(function() sp_bg_image:visible(vis) end)
    end
    if sp_round_outline then
        pcall(function() sp_round_outline:pos(bx, by) end)
        pcall(function()
            sp_round_outline:size(sp_panel_w_px, sp_panel_h_px)
        end)
        pcall(function() sp_round_outline:visible(vis) end)
    end
    if sp_border_edges then
        local bs = SP_BORDER_SIZE
        local w, h = sp_panel_w_px, sp_panel_h_px
        local e = sp_border_edges
        pcall(function() e.top:pos(bx - bs, by - bs) end)
        pcall(function() e.top:size(w + 2 * bs, bs) end)
        pcall(function() e.bottom:pos(bx - bs, by + h) end)
        pcall(function() e.bottom:size(w + 2 * bs, bs) end)
        pcall(function() e.left:pos(bx - bs, by) end)
        pcall(function() e.left:size(bs, h) end)
        pcall(function() e.right:pos(bx + w, by) end)
        pcall(function() e.right:size(bs, h) end)
        for _, edge in pairs(e) do
            pcall(function() edge:visible(vis) end)
        end
    end
end

local function sp_destroy_visuals()
    if sp_bg_image then pcall(images.destroy, sp_bg_image) end
    sp_bg_image, sp_bg_image_path = nil, nil
    if sp_round_fill then pcall(images.destroy, sp_round_fill) end
    sp_round_fill = nil
    if sp_round_outline then pcall(images.destroy, sp_round_outline) end
    sp_round_outline = nil
    if sp_border_edges then
        for _, e in pairs(sp_border_edges) do
            pcall(images.destroy, e)
        end
        sp_border_edges = nil
    end
end

-- Pool of per-line primitives, indexed by line number (1-based).
local sp_line_prims = {}
local sp_line_off = {}   -- y-offset of each line from the panel origin
local sp_line_off_x = {} -- x-offset of each line from the panel origin
                         -- (alignment shift; SP_PAD when left-aligned)
local sp_last_bg_x, sp_last_bg_y = nil, nil
local function sp_line_prim(i)
    local pr = sp_line_prims[i]
    if not pr then
        pr = 'stats_line_' .. i
        windower.text.create(pr)
        windower.text.set_font(pr, SP_FONT)
        windower.text.set_visibility(pr, true)
        sp_line_prims[i] = pr
    end
    return pr
end

-- Measured pixel width of a line primitive's visible text.
-- get_extents should measure only the visible glyphs, but if a build
-- counts the \cs() color codes as characters the width comes back far
-- too large — so sanity-check it against an analytic estimate (plain
-- text length x the character width) and fall back to the estimate when
-- the measurement is wildly above it. (For a proportional font the
-- estimate runs a little wide — 'X' is wider than the average glyph —
-- so the guard only trips on a gross overcount, not on the estimate
-- itself being generous.)
-- Measure a line primitive's true rendered width/height (pixels) at
-- its current font/size/bold, after its text has been set. This is
-- the measurement the panel is sized from (v1.5.3). The old code
-- sized the panel from a single-'X' proxy (sp_w_hdr) measured on a
-- hidden temp primitive, and that proxy understates the rendered
-- advance of the window skins' fonts by ~20% — the panel came out
-- too narrow (4th column + dividers past the border on xiv/ff1,
-- cramped on ffxi) and too short (last line clipped). Measuring the
-- actual line primitives — which have been rendered, so their
-- layouts are current — gives the true content size. The estimate
-- is only a sanity guard: a build that counts the \cs() color codes
-- as glyphs inflates the width far past it (each code is ~15 chars),
-- so a measurement over 2x the estimate is discarded. (The old
-- 1.3x guard was too tight: a legitimate measurement runs ~1.25x
-- the stale-proxy estimate, so it could be discarded and replaced
-- by the wrong estimate.)
local function sp_measure_line(pr, text, font, size)
    local w, h = 0, 0
    pcall(function()
        local mw, mh = windower.text.get_extents(pr)
        if mw and mw > 0 then w = mw end
        if mh and mh > 0 then h = mh end
    end)
    local plain = tostring(text):gsub('\\cs%(%d+,%d+,%d+%)', '')
    local char_w = sp_w_hdr
    if size == SP_VAL_SIZE and font == (SP_VALUE_FONT or SP_FONT) then
        char_w = sp_w_val
    end
    local est_w = #plain * char_w
    local est_h = sp_line_h(font, size)
    if w <= 0 or w > est_w * 2 + 8 then w = est_w end
    if h <= 0 then h = est_h end
    return w, h
end

-- True X advance + line height at the header font/size, measured on a
-- PERSISTENT scratch primitive (created once and reused). This is the
-- counterpart to sp_measure_one: that helper measures the throwaway
-- 'stats_measure_tmp' primitive, whose font/size change has not fully
-- applied when it is read, so its widths come out ~20% small. A
-- persistent primitive that keeps its font/size across renders reports
-- its true metrics, so the background fill can be sized from the real
-- advance instead of the stale proxy. (The fill is only a sizing
-- rectangle — its glyphs are transparent — but a fill built from the
-- stale proxy is ~25% too wide, which is exactly the width the
-- borderless skins' panel would inherit.) The font/size are only
-- re-set when they change, so after a skin switch the first render
-- may still read the old metrics and the fill converges within a
-- second, like the rest of the panel.
local sp_x_prim, sp_x_font, sp_x_size = nil, nil, nil
local function sp_true_hdr_metrics()
    local font, size = SP_FONT, SP_HDR_SIZE
    if not sp_x_prim then
        sp_x_prim = 'stats_x_measure'
        windower.text.create(sp_x_prim)
        windower.text.set_visibility(sp_x_prim, false)
    end
    if sp_x_font ~= font or sp_x_size ~= size then
        windower.text.set_font(sp_x_prim, font)
        windower.text.set_font_size(sp_x_prim, size)
        windower.text.set_text(sp_x_prim, 'XXXXXXXXXX')
        sp_x_font, sp_x_size = font, size
    end
    local w10, hh = 0, 0
    pcall(function()
        local mw, mh = windower.text.get_extents(sp_x_prim)
        if mw and mw > 0 then w10 = mw end
        if mh and mh > 0 then hh = mh end
    end)
    local adv = (w10 > 0) and (w10 / 10) or sp_w_hdr
    if adv <= 0 then adv = sp_w_hdr end
    if hh <= 0 then hh = sp_h_hdr end
    return adv, hh
end

local function sp_line_width(pr, text, font, size)
    local w, _ = sp_measure_line(pr, text, font, size)
    return w
end

-- Render a list of line descriptors onto the panel.
-- Each descriptor: { text = "...", kind = "header"|"label"|"value" }.
-- The text carries \\cs color codes (per-cell colors); size/bold come
-- from the kind. Lines are positioned absolutely under sp_bg.
--   grid = true  — a grid label/value line: its cells are positioned by
--                  their own math (labels/values centered in-cell) and
--                  the line never shifts for text_align.
--   noalign = true — never shift for text_align (the divider line).
local function sp_apply_lines(descs)
    local ok, bx, by = pcall(function() return sp_bg:pos() end)
    if not ok or not bx or not by then
        bx, by = sp_settings.pos.x, sp_settings.pos.y
    end
    local x0 = bx + SP_PAD
    -- The built-in 'default' skin keeps the v1.5.2 proxy sizing
    -- exactly (byte-identical render); every other skin is sized
    -- from the measured rendered lines (see sp_measure_line).
    -- (SP_USE_MEASURED is set by sp_apply_skin(); sp_skin itself is
    -- declared after this function, so it is not in scope here.)
    local use_measured = SP_USE_MEASURED
    -- Pass 1: set font/size/bold/text on every line primitive and
    -- measure its true rendered width/height.
    local mw, mh, is_grid = {}, {}, {}
    for i, d in ipairs(descs) do
        local pr = sp_line_prim(i)
        -- A descriptor's font/size/bold override its kind's defaults
        -- (title and section-header lines pass their own); value lines
        -- default to the value font, everything else to the base font.
        local font, size, bold
        if d.kind == 'value' then
            font = d.font or SP_VALUE_FONT or SP_FONT
            size = d.size or SP_VAL_SIZE
            bold = d.bold
            if bold == nil then bold = false end
        else
            font = d.font or SP_FONT
            size = d.size or SP_HDR_SIZE
            bold = d.bold
            if bold == nil then bold = true end
        end
        local h = sp_line_h(font, size)
        windower.text.set_font(pr, font)
        windower.text.set_font_size(pr, size)
        windower.text.set_bold(pr, bold)
        windower.text.set_color(pr, 255, 255, 255, 255)
        -- Text outline (helps readability over a picture background).
        if SP_STROKE_WIDTH and SP_STROKE_WIDTH > 0 and SP_STROKE_COLOR then
            pcall(windower.text.set_stroke_width, pr, SP_STROKE_WIDTH)
            pcall(windower.text.set_stroke_color, pr, 255,
                  SP_STROKE_COLOR[1], SP_STROKE_COLOR[2],
                  SP_STROKE_COLOR[3])
        else
            pcall(windower.text.set_stroke_width, pr, 0)
        end
        windower.text.set_text(pr, d.text)
        if use_measured then
            mw[i], mh[i] = sp_measure_line(pr, d.text, font, size)
        else
            -- Legacy path: the proxy line height (v1.5.2).
            mw[i], mh[i] = 0, h
        end
        is_grid[i] = d.grid and true or false
    end
    -- Content size. Measured skins: the widest rendered line (any
    -- kind) sets the content width, the grid block's width is the
    -- widest grid line, and the height is the sum of the measured
    -- line heights. Default: the v1.5.2 proxy totals (SP_PANEL_W
    -- chars wide, proxy line heights tall).
    local content_w, grid_w, total_h = 0, 0, 0
    if use_measured then
        for i, d in ipairs(descs) do
            if is_grid[i] and mw[i] > grid_w then grid_w = mw[i] end
            if mw[i] > content_w then content_w = mw[i] end
            total_h = total_h + mh[i]
            if SP_LINE_SPACING and SP_LINE_SPACING > 0 and i < #descs then
                total_h = total_h + SP_LINE_SPACING
            end
        end
    else
        for i, d in ipairs(descs) do
            total_h = total_h + mh[i]
            if SP_LINE_SPACING and SP_LINE_SPACING > 0 and i < #descs then
                total_h = total_h + SP_LINE_SPACING
            end
        end
        content_w = SP_PANEL_W * sp_w_hdr
    end
    -- Grid-block centering (window skins): the whole grid block sits
    -- centered under the title/headers instead of anchoring at the
    -- left padding. The default skin keeps its left-anchored grid.
    local grid_dx = 0
    if SP_CENTER_GRID and content_w > grid_w then
        grid_dx = (content_w - grid_w) / 2
    end
    -- Pass 2: position every line. Grid lines position their cells
    -- by their own math (labels/values centered in-cell) and shift
    -- only by the grid-block offset; every other line is aligned in
    -- the full content width by its measured pixel width. 'left' is
    -- the classic behavior (no shift — title/headers keep their
    -- sp_center padding from sp_render, free text is left-aligned).
    local y = by + SP_PAD
    for i, d in ipairs(descs) do
        local pr = sp_line_prims[i]
        local lx = x0
        if is_grid[i] then
            lx = x0 + grid_dx
        elseif not d.noalign then
            local align = d.align or SP_TEXT_ALIGN
            if align == 'center' or align == 'right' then
                local line_w = mw[i]
                if align == 'center' then
                    lx = x0 + math.max(0, (content_w - line_w) / 2)
                else
                    lx = x0 + math.max(0, content_w - line_w)
                end
            end
        end
        windower.text.set_location(pr, lx, y)
        windower.text.set_visibility(pr, sp_settings.visible)
        sp_line_off[i] = y - by
        sp_line_off_x[i] = lx - bx
        y = y + mh[i]
        if SP_LINE_SPACING and SP_LINE_SPACING > 0 and i < #descs then
            y = y + SP_LINE_SPACING
        end
    end
    -- Hide any primitives beyond the current line count.
    for i = #descs + 1, #sp_line_prims do
        windower.text.set_visibility(sp_line_prims[i], false)
        sp_line_off[i] = nil
        sp_line_off_x[i] = nil
    end
    -- Size the background and panel. Measured skins: the bg covers
    -- the measured content (enough X's / lines at the header size)
    -- and the panel is exactly the content + padding, so no line can
    -- stick out past the border and the last line cannot clip.
    -- Default: the v1.5.2 proxy sizing (byte-identical).
    local n_bg, bg_text
    if use_measured then
        -- The fill is a sizing rectangle of X's at the header
        -- font/size: size it from the TRUE advance/line height
        -- (sp_true_hdr_metrics), not the stale sp_w_hdr/sp_h_hdr
        -- proxy, or the fill — and any borderless panel that
        -- inherits its size — comes out ~25% too wide/tall.
        local x_adv, line_h = sp_true_hdr_metrics()
        local n_x = math.max(1, math.ceil(content_w / x_adv))
        n_bg = math.max(1, math.ceil(total_h / line_h))
        bg_text = string.rep('X', n_x)
        if n_bg > 1 then bg_text = bg_text .. string.rep('\n', n_bg - 1) end
        sp_panel_w_px = math.ceil(content_w + 2 * SP_PAD)
        sp_panel_h_px = math.ceil(total_h + 2 * SP_PAD)
    else
        n_bg = math.max(1, math.ceil(total_h / sp_h_hdr))
        bg_text = string.rep('X', SP_PANEL_W)
        if n_bg > 1 then bg_text = bg_text .. string.rep('\n', n_bg - 1) end
        sp_panel_w_px = math.ceil(SP_PANEL_W * sp_w_hdr + 2 * SP_PAD)
        sp_panel_h_px = math.ceil(n_bg * sp_h_hdr + 2 * SP_PAD)
    end
    sp_bg:text(bg_text)
    if sp_settings.visible then sp_bg:show() else sp_bg:hide() end
    sp_last_bg_x, sp_last_bg_y = bx, by
    sp_sync_visuals_to_bg(bx, by, sp_settings.visible)
end

-- Show/hide the whole panel (background + every line primitive).
local function sp_show_panel(show)
    if show then sp_bg:show() else sp_bg:hide() end
    for _, pr in ipairs(sp_line_prims) do
        windower.text.set_visibility(pr, show)
    end
    local ok, bx, by = pcall(function() return sp_bg:pos() end)
    if ok and bx and by then sp_sync_visuals_to_bg(bx, by, show) end
end

-- Keep the line primitives glued to the background when it is dragged.
local function sp_sync_lines_to_bg()
    local ok, bx, by = pcall(function() return sp_bg:pos() end)
    if not ok or not bx or not by then return end
    if sp_last_bg_x == bx and sp_last_bg_y == by then return end
    sp_last_bg_x, sp_last_bg_y = bx, by
    for i, pr in ipairs(sp_line_prims) do
        local off = sp_line_off[i]
        if off then
            windower.text.set_location(pr,
                bx + (sp_line_off_x[i] or SP_PAD), by + off)
        end
    end
    sp_sync_visuals_to_bg(bx, by)
end

-- ── Load the GearInfo engine ───────────────────────────────────────────────
-- Sets the engine globals (player, Gear_info, Buffs_inform, Gifts, etc.)
-- and returns the _gi helper table (refresh_all, compute_player_stats,
-- prime_inventory, parse).
local _gi = nil
do
    local chunk, err = loadfile(windower.addon_path .. 'gearinfo/_loader.lua')
    if not chunk then
        windower.add_to_chat(123,
            '[stats] could not load gearinfo/_loader.lua: ' .. tostring(err))
    else
        local ok, result = pcall(chunk)
        if not ok then
            windower.add_to_chat(123,
                '[stats] engine failed to load: ' .. tostring(result))
        else
            _gi = result
        end
    end
end
-- The loader creates the global `settings` (GearInfo's own settings).
-- Keep a local handle so the //stats rank command can reach it.
local gi_settings = settings

local function sp_chat(msg, color)
    windower.add_to_chat(color or 207, '[stats] ' .. msg)
end

-- ── Wyvern tracking ───────────────────────────────────────────────────────
-- Spirit Link transfers wyvern EXP: each link grants (Empathy merits)
-- levels, capped at 5 levels, each worth +2% JA haste (cap +10%).
-- Without Empathy merits the wyvern never levels and there is no bonus.
-- The count is bound to one wyvern by its mob index — a fresh Call Wyvern
-- resets it.
local sp_wyvern = { links = 0, pet_index = nil }

local function sp_wyvern_note_spirit_link()
    local st = sp_wyvern
    local pet = windower.ffxi.get_mob_by_target
                and windower.ffxi.get_mob_by_target('pet')
    if not pet then return end
    if st.pet_index ~= pet.index then
        st.links = 0
        st.pet_index = pet.index
    end
    st.links = st.links + 1
end

local function sp_wyvern_ja_haste()
    local p = windower.ffxi.get_player()
    if not p or p.main_job ~= 'DRG' then return 0 end
    local st = sp_wyvern
    local pet = windower.ffxi.get_mob_by_target
                and windower.ffxi.get_mob_by_target('pet')
    if not pet or (tonumber(pet.hpp) or 0) <= 0 then
        st.links = 0
        st.pet_index = nil
        return 0
    end
    if st.pet_index ~= pet.index then
        st.links = 0
        st.pet_index = pet.index
        return 0
    end
    local emp = 0
    if type(p.merits) == 'table' then
        emp = tonumber(p.merits.empathy) or 0
    end
    if emp <= 0 or st.links <= 0 then return 0 end
    local lv = st.links * emp
    if lv > 5 then lv = 5 end
    return lv * 2
end

-- Wyvern level for display (0 when the bonus doesn't apply).
local function sp_wyvern_level()
    local p = windower.ffxi.get_player()
    if not p or p.main_job ~= 'DRG' then return 0 end
    local pet = windower.ffxi.get_mob_by_target
                and windower.ffxi.get_mob_by_target('pet')
    if not pet or (tonumber(pet.hpp) or 0) <= 0 then return 0 end
    if sp_wyvern.pet_index ~= pet.index then return 0 end
    local emp = 0
    if type(p.merits) == 'table' then
        emp = tonumber(p.merits.empathy) or 0
    end
    if emp <= 0 or sp_wyvern.links <= 0 then return 0 end
    local lv = sp_wyvern.links * emp
    if lv > 5 then lv = 5 end
    return lv
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Supplemental description parser
-- ═══════════════════════════════════════════════════════════════════════════
-- The GearInfo engine drops these stats (they have no key in its
-- stat_table), so stats reads them straight from item descriptions
-- and decoded augments. Pattern style: a non-digit key, optional colon, signed integer,
-- optional %); narrowed to the handful of stats the panel shows.
-- Movement speed is the MAX across items (gear movement speed does not
-- stack); everything else sums.
local SP_EXTRA_PATTERNS = {
    -- { output key, pattern (matched against lowercase text) }
    { 'weapon skill damage',     'weapon skill damage[^%d%+%-]*([%+%-]?%d+)' },
    { 'snapshot',                'snapshot[^%d%+%-]*([%+%-]?%d+)' },
    { 'enmity',                  'enmity[^%d%+%-]*([%+%-]?%d+)' },
    { 'quick magic',             'quick magic[^%d%+%-]*([%+%-]?%d+)' },
    { 'spell interruption rate', 'spell interruption rate[^%d%+%-]*([%+%-]?%d+)' },
    -- Movement speed is handled separately below (max, not sum — gear
    -- movement speed does not stack), so it is NOT in this list.
    { 'regen',                   'regen[^%d%+%-]*([%+%-]?%d+)' },
    { 'refresh',                 'refresh[^%d%+%-]*([%+%-]?%d+)' },
    -- "Cure potency II" is deliberately NOT swallowed by the engine's
    -- parser (Gear_Processing.lua ~685), so it is safe to add here.
    { 'cure potency ii',         'cure potency ii[^%d%+%-]*([%+%-]?%d+)' },
}

-- Pet-stat patterns, read from the "Pet:" / "Wyvern:" section of a
-- description (and from "Pet:"/"Wyvern:" augment strings). These are the
-- bonuses your gear gives the WYVERN, not you.
local SP_PET_PATTERNS = {
    { 'double attack',       'double attack[^%d%+%-]*([%+%-]?%d+)' },
    { 'triple attack',       'triple attack[^%d%+%-]*([%+%-]?%d+)' },
    { 'quadruple attack',    'quadruple attack[^%d%+%-]*([%+%-]?%d+)' },
    { 'critical hit rate',   'critical hit rate[^%d%+%-]*([%+%-]?%d+)' },
    { 'accuracy',            'accuracy[^%d%+%-]*([%+%-]?%d+)' },
    { 'attack',              'attack[^%d%+%-]*([%+%-]?%d+)' },
}

local function sp_parse_extra_line(tbl, text, patterns, is_max)
    if not text or text == '' then return end
    local lower = text:lower()
    for _, entry in ipairs(patterns) do
        local key, pat = entry[1], entry[2]
        local v = lower:match(pat)
        if v then
            local n = tonumber(v)
            if n then
                if is_max then
                    if not tbl[key] or n > tbl[key] then tbl[key] = n end
                else
                    tbl[key] = (tbl[key] or 0) + n
                end
            end
        end
    end
end

-- Elemental affinity glyphs. Item descriptions
-- carry affinity as a non-printable glyph byte (0xE0..0xE7, or the UTF-8
-- form U+E000..U+E007) followed by a signed integer.
local SP_ELEM_KEYS = {
    'fire', 'ice', 'wind', 'earth', 'thunder', 'water', 'light', 'dark',
}
local SP_ELEM_PATTERNS = {}
for i, key in ipairs(SP_ELEM_KEYS) do
    local b = 0xDF + i  -- 0xE0..0xE7
    SP_ELEM_PATTERNS[#SP_ELEM_PATTERNS + 1] = { pat = string.char(b), key = key }
    SP_ELEM_PATTERNS[#SP_ELEM_PATTERNS + 1] =
        { pat = string.char(0xEE, 0x80, 0x80 + (i - 1)), key = key }
end

local function sp_extract_elem_glyphs(tbl, text)
    if not text or text == '' then return end
    for _, p in ipairs(SP_ELEM_PATTERNS) do
        local i = 1
        while true do
            local s, e = text:find(p.pat, i, true)  -- plain match
            if not s then break end
            local rest = text:sub(e + 1)
            local num = rest:match('^%s*([%+%-]?%d+)')
            if num then
                local v = tonumber(num)
                if v then tbl[p.key] = (tbl[p.key] or 0) + v end
            end
            i = e + 1
        end
    end
end

-- Walk equipped gear and collect the extra stats. Returns two tables:
--   extra: master stats the engine can't see
--   pet:   "Pet:"/"Wyvern:" stats (bonuses your gear gives the pet)
-- Augments are decoded via Extdata so JSE cape / Odyssey-style augment
-- lines (e.g. "Weapon skill damage +10%") are caught too. Lines after a
-- "Pet:"/"Wyvern:" marker belong to the pet, never the master.
local SP_SLOTS = { 'main','sub','range','ammo','head','body','hands','legs',
                   'feet','neck','waist','left_ear','right_ear',
                   'left_ring','right_ring','back' }

local function sp_collect_extra_stats()
    local extra, pet = {}, {}
    -- NOTE: use get_items().equipment (the pseudo-bag), exactly as the
    -- engine's check_equipped() does — eq[slot] is the inventory slot
    -- index of the equipped item, eq[slot..'_bag'] its bag id.
    local items = windower.ffxi.get_items and windower.ffxi.get_items()
    local eq = items and items.equipment
    if not eq or not res or not res.item_descriptions then
        return extra, pet
    end
    for _, slot in ipairs(SP_SLOTS) do
        local bag = eq[slot .. '_bag']
        local idx = eq[slot]
        if idx and idx ~= 0 and bag then
            local item = windower.ffxi.get_items(bag, idx)
            if item and item.id and item.id ~= 0 then
                -- Description text.
                local desc = res.item_descriptions[item.id]
                local helptext = (desc and desc.english) or ''
                if helptext ~= '' then
                    sp_extract_elem_glyphs(extra, helptext)
                    -- Split at the pet marker: base stats before it,
                    -- pet stats after it.
                    local base_text, pet_text = helptext:match(
                        '^(.-)\n[Pp]et:%s*(.*)$')
                    if not base_text then
                        base_text = helptext:match(
                            '^(.-)\n[Ww]yvern:%s*(.*)$')
                        if base_text then
                            pet_text = helptext:match(
                                '\n[Ww]yvern:%s*(.*)$')
                        end
                    end
                    if not base_text then
                        base_text = helptext
                        pet_text = nil
                    end
                    for line in base_text:gmatch('[^\r\n]+') do
                        sp_parse_extra_line(extra, line, SP_EXTRA_PATTERNS, false)
                        -- Movement speed: max across items, not a sum.
                        local mv = line:lower():match(
                            'movement speed[^%d%+%-]*([%+%-]?%d+)')
                        if mv then
                            local n = tonumber(mv)
                            if n and (not extra['movement speed max']
                                     or n > extra['movement speed max']) then
                                extra['movement speed max'] = n
                            end
                        end
                    end
                    if pet_text and pet_text ~= '' then
                        for line in pet_text:gmatch('[^\r\n]+') do
                            sp_parse_extra_line(pet, line, SP_PET_PATTERNS, false)
                        end
                    end
                end
                -- Augments (decoded extdata). Master lines and pet lines
                -- are separated by their "Pet:"/"Wyvern:" prefix.
                if Extdata and item.extdata then
                    local ok, ext = pcall(Extdata.decode, item)
                    if ok and ext and type(ext.augments) == 'table' then
                        for _, a in ipairs(ext.augments) do
                            local s = tostring(a or '')
                            if s ~= '' and s:lower() ~= 'none' then
                                if s:find('Pet:') or s:find('Wyvern:') then
                                    local body = s:gsub('^.*:%s*', '')
                                    sp_parse_extra_line(pet, body, SP_PET_PATTERNS, false)
                                else
                                    sp_parse_extra_line(extra, s, SP_EXTRA_PATTERNS, false)
                                    local mv = s:lower():match(
                                        'movement speed[^%d%+%-]*([%+%-]?%d+)')
                                    if mv then
                                        local n = tonumber(mv)
                                        if n and (not extra['movement speed max']
                                                 or n > extra['movement speed max']) then
                                            extra['movement speed max'] = n
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    -- 'movement speed' in `extra` was summed by the generic pass; replace
    -- it with the max (gear movement speed does not stack).
    if extra['movement speed max'] then
        extra['movement speed'] = extra['movement speed max']
        extra['movement speed max'] = nil
    else
        extra['movement speed'] = nil
    end
    return extra, pet
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Job traits, job-point gifts, Protect, Flurry
-- (ported from the compute-stats logic; BG-wiki data)
-- ═══════════════════════════════════════════════════════════════════════════
local SP_JOB_TRAITS = {
    -- WAR: Double Attack
    WAR = { ['double attack'] = {{25,10},{50,12},{75,14},{85,16},{99,18}} },
    -- THF: Triple Attack
    THF = { ['triple attack'] = {{55,5},{95,6}} },
    -- RDM: Fast Cast (only job with the trait)
    RDM = { ['fast cast'] = {{15,10},{35,15},{55,20},{76,25},{89,30}} },
    -- Auto-Refresh: SMN (1 @25, 2 @90), PLD (1 @35)
    SMN = { ['refresh'] = {{25,1},{90,2}} },
    PLD = { ['refresh'] = {{35,1}} },
    -- Auto-Regen: WHM (1 @25, 2 @76), RUN (1 @35, 2 @65, 3 @95)
    WHM = { ['regen'] = {{25,1},{76,2}} },
    RUN = { ['regen'] = {{35,1},{65,2},{95,3}} },
    -- Subtle Blow (JP-gift tiers beyond these are not modeled)
    NIN = { ['subtle blow'] = {{15,5},{30,10},{45,15},{60,20},{75,25},{91,27}} },
    MNK = { ['subtle blow'] = {{5,5},{25,10},{40,15},{65,20},{91,25}} },
    DNC = { ['subtle blow'] = {{25,5},{45,10},{65,15},{86,20}} },
}

local function sp_trait_value(job, trait, level)
    local jt = SP_JOB_TRAITS[job]
    if not jt or not jt[trait] then return 0 end
    local best = 0
    for _, pair in ipairs(jt[trait]) do
        if (level or 0) >= pair[1] then best = pair[2] else break end
    end
    return best
end

-- Job-point gifts: ONLY these seven stats (the six-stat
-- allow-list, plus Weapon Skill Damage — see note below).
-- Everything else a gift grants is already covered by the engine's own
-- paths; applying the full gift set here double-counted Accuracy/Attack.
local SP_GIFT_MAP = {
    ["Double Attack Effect"]  = "double attack",
    ["Triple Attack Chance"]  = "triple attack",
    ["Fast Cast Effect"]      = "fast cast",
    ["Subtle Blow Effect"]    = "subtle blow",
    ["Magic Evasion Bonus"]   = "magic evasion",
    ["Snapshot Effect"]       = "snapshot",
    -- Deviation from the allow-list: "Weapon Skill Damage" gifts
    -- (e.g. +3% at 550 JP, +5% at 1200 JP) are added here. Nothing else
    -- in stats adds gift WSD — the engine only parses WSD from gear
    -- descriptions — so there is no double-count risk.
    ["Weapon Skill Damage"]   = "weapon skill damage",
}

local function sp_apply_gifts(S, p)
    local mjob = p and p.main_job
    if not mjob or not Gifts or not Gifts[mjob] or not Gifts[mjob]['Gifts'] then
        return
    end
    if not p.job_points then return end
    local jp_data = p.job_points[mjob:lower()]
    local jp_spent = (jp_data and tonumber(jp_data.jp_spent)) or 0
    for threshold, bonuses in pairs(Gifts[mjob]['Gifts']) do
        if threshold <= jp_spent then
            for name, val in pairs(bonuses) do
                local key = SP_GIFT_MAP[name]
                if key then
                    S[key] = (S[key] or 0) + (tonumber(val) or 0)
                end
            end
        end
    end
end

local function sp_apply_traits(S, p)
    if not p then return end
    local keys = { 'double attack', 'triple attack', 'subtle blow',
                   'fast cast', 'regen', 'refresh' }
    for _, trait in ipairs(keys) do
        local add = 0
        if p.main_job then
            add = add + sp_trait_value(p.main_job, trait,
                                       tonumber(p.main_job_level) or 0)
        end
        if p.sub_job then
            -- Windower already reports the effective subjob level
            -- (49 normally, higher with Master Levels) — use it as-is.
            add = add + sp_trait_value(p.sub_job, trait,
                                       tonumber(p.sub_job_level) or 0)
        end
        if add ~= 0 then S[trait] = (S[trait] or 0) + add end
    end
end

-- Protect DEF (ported from the send-stats logic). GearInfo's defense
-- does not include the Protect buff, so add it here. Tier is estimated
-- from your own job/level when the cast wasn't witnessed; DEF by tier:
-- I/II +50, III +90, IV +140, V +220. Buff id 40 = Protect.
local SP_PROTECT_DEF = { [1]=50, [2]=50, [3]=90, [4]=140, [5]=220 }
local SP_PROTECT_UNLOCK = {
    WHM = {7, 27, 47, 63, 76},
    RDM = {7, 27, 47, 63, 77},
    PLD = {10, 30, 50, 70, 90},
    SCH = {10, 30, 50, 66, 80},
    RUN = {20, 40, 60, 80},  -- RUN caps at IV
}

local function sp_protect_def(p)
    if not p or not p.buffs then return 0 end
    local has = false
    for _, bid in ipairs(p.buffs) do
        if bid == 40 then has = true break end
    end
    if not has then return 0 end
    local function tier_for(job, lvl)
        local tbl = SP_PROTECT_UNLOCK[job]
        if not tbl then return 0 end
        local t = 0
        for i, req in ipairs(tbl) do
            if (lvl or 0) >= req then t = i end
        end
        return t
    end
    local best = 0
    if p.main_job then
        best = math.max(best, tier_for(p.main_job, tonumber(p.main_job_level) or 0))
    end
    if p.sub_job then
        best = math.max(best, tier_for(p.sub_job, tonumber(p.sub_job_level) or 0))
    end
    return SP_PROTECT_DEF[best] or 0
end

-- Flurry I / II (ported from the compute-stats logic): ranged-attack
-- delay reduction, effectively a Snapshot bonus. Buff ids 265 (I) and
-- 581 (II); II overrides I. Values: I +15, II +30.
local SP_FLURRY_I, SP_FLURRY_II = 265, 581

local function sp_flurry_snapshot(p)
    if not p or not p.buffs then return 0 end
    local has_i, has_ii = false, false
    for _, bid in ipairs(p.buffs) do
        if bid == SP_FLURRY_I then has_i = true
        elseif bid == SP_FLURRY_II then has_ii = true end
    end
    if has_ii then return 30 end
    if has_i then return 15 end
    return 0
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Compute — rebuild the stats snapshot S
-- ═══════════════════════════════════════════════════════════════════════════
-- Layering mirrors the compute-stats, minus sim, food,
-- Gain/Boost, Unity/JSE native-rank overlays and Python-only bits:
--   gear (Gear_info) + buff (Buffs_inform) + job trait + JP gift
--   (+ "Pet Alive:" gear while a pet is out; + Protect DEF; + Flurry).
-- Acc/Att/Eva/Def come from the engine's compute_player_stats(), which
-- runs get_player_acc first on a SHARED working copy (it adds base stats
-- into the copy — the other three helpers must read that same copy, so
-- call them only through compute_player_stats, never separately).

local S = nil  -- last good snapshot (the renderer reads this)

local function sp_n(v) return tonumber(v) or 0 end

-- Total Store TP for display: gear + buff + job trait + merit + JP gift.
-- Mirrors the STP sum inside Calculator.get_tp_per_hit() (which uses the
-- same pieces for the TP/hit math but does not return the total).
local function sp_total_stp(p)
    local total = sp_n(Gear_info and Gear_info['Store TP'])
                + sp_n(Buffs_inform and Buffs_inform['Store TP'])
    local ok_dw, job_stp = pcall(determine_stp)
    if ok_dw then total = total + sp_n(job_stp) end
    if p and p.merits and p.merits.store_tp_effect then
        total = total + (tonumber(p.merits.store_tp_effect) or 0) * 2
    end
    if p and p.main_job and Gifts and Gifts[p.main_job]
       and Gifts[p.main_job]['Gifts'] and p.job_points then
        local jp_data = p.job_points[p.main_job:lower()]
        local jp_spent = (jp_data and tonumber(jp_data.jp_spent)) or 0
        for threshold, bonuses in pairs(Gifts[p.main_job]['Gifts']) do
            if threshold <= jp_spent then
                for name, val in pairs(bonuses) do
                    if name == 'Store TP Effect' then
                        total = total + (tonumber(val) or 0)
                    end
                end
            end
        end
    end
    return total
end


local function sp_compute()
    if not _gi then return nil end
    if not windower.ffxi.get_info().logged_in then return nil end

    local ok, err = _gi.refresh_all()
    if not ok then return nil end

    local p = player  -- global, freshly synced by refresh_all
    if not p then return nil end
    local gi = Gear_info or {}
    local bi = Buffs_inform or {}

    local cs = _gi.compute_player_stats() or {}
    local acc = cs.acc or {}
    local att = cs.att or {}

    local extra, pet_stats = sp_collect_extra_stats()
    local pet = windower.ffxi.get_mob_by_target
                and windower.ffxi.get_mob_by_target('pet')
    local pet_out = pet and (tonumber(pet.hpp) or 0) > 0

    local s = {}
    s.name           = p.name
    s.main_job       = p.main_job
    s.main_job_level = tonumber(p.main_job_level) or 0
    s.sub_job        = p.sub_job
    s.sub_job_level  = tonumber(p.sub_job_level) or 0

    -- Primary stats: base (player.stats, uppercase after refresh_all)
    -- + gear + buff.
    local base = (p.stats or {})
    s.str = sp_n(base.STR or base.str) + sp_n(gi['STR']) + sp_n(bi['STR'])
    s.dex = sp_n(base.DEX or base.dex) + sp_n(gi['DEX']) + sp_n(bi['DEX'])
    s.vit = sp_n(base.VIT or base.vit) + sp_n(gi['VIT']) + sp_n(bi['VIT'])
    s.agi = sp_n(base.AGI or base.agi) + sp_n(gi['AGI']) + sp_n(bi['AGI'])
    s.int = sp_n(base.INT or base['int']) + sp_n(gi['INT']) + sp_n(bi['INT'])
    s.mnd = sp_n(base.MND or base.mnd) + sp_n(gi['MND']) + sp_n(bi['MND'])
    s.chr = sp_n(base.CHR or base.chr) + sp_n(gi['CHR']) + sp_n(bi['CHR'])

    -- Acc / Att / Eva / Def (engine totals, base stats + gear + buffs).
    s.accuracy        = sp_n(acc.main)
    s.accuracy2       = sp_n(acc.sub)
    s.ranged_accuracy = sp_n(acc.range)
    s.attack          = sp_n(att.main)
    s.attack2         = sp_n(att.sub)
    s.ranged_attack   = sp_n(att.range)
    s.evasion         = sp_n(cs.eva)
    s.defense         = sp_n(cs.def) + sp_protect_def(p)

    -- Multi-hit / crit / subtle blow / fast cast: gear + buff.
    -- Traits + gifts are layered on below (sp_apply_traits/gifts).
    s['double attack']       = sp_n(gi['Double Attack']) + sp_n(bi['Double Attack'])
    s['triple attack']       = sp_n(gi['Triple Attack']) + sp_n(bi['Tripple Attack'])
    s['quadruple attack']    = sp_n(gi['Quadruple Attack']) + sp_n(bi['Quadruple Attack'])
    s['critical hit rate']   = sp_n(gi['Critical hit rate']) + sp_n(bi['Critical hit rate'])
    s['critical hit damage'] = sp_n(gi['Critical hit damage']) + sp_n(bi['Critical hit damage'])
    s['subtle blow']         = sp_n(gi['Subtle Blow']) + sp_n(bi['Subtle Blow'])
    s['fast cast']           = sp_n(gi['Fast Cast']) + sp_n(bi['Fast Cast'])
    -- "Pet Alive:" gear (e.g. Sroda pieces) grants the MASTER a bonus
    -- only while a pet is out. GearInfo parses it into 'Pet Alive <stat>'
    -- without deciding whether it applies — the decision is here.
    if pet_out then
        local pa_map = {
            ['double attack']       = 'Double Attack',
            ['triple attack']       = 'Triple Attack',
            ['quadruple attack']    = 'Quadruple Attack',
            ['critical hit rate']   = 'Critical hit rate',
            ['critical hit damage'] = 'Critical hit damage',
            ['subtle blow']         = 'Subtle Blow',
        }
        for key, gi_key in pairs(pa_map) do
            local pv = sp_n(gi['Pet Alive ' .. gi_key])
            if pv ~= 0 then s[key] = s[key] + pv end
        end
    end

    -- Store TP (total; see sp_total_stp).
    s['store tp'] = sp_total_stp(p)

    -- Caster / sustain.
    s['cure potency'] = sp_n(gi['Cure Potency']) + sp_n(bi['Cure Potency'])
                      + sp_n(extra['cure potency ii'])
    s['rapid shot']   = sp_n(gi['Rapid Shot']) + sp_n(bi['Rapid Shot'])
    s['regen']        = sp_n(extra['regen']) + sp_n(bi['Regen'])
    s['refresh']      = sp_n(extra['refresh']) + sp_n(bi['Refresh'])
    s['regain']       = sp_n(gi['Regain']) + sp_n(bi['Regain'])
    s['snapshot']     = sp_n(extra['snapshot']) + sp_n(bi['Snapshot'])
                      + sp_flurry_snapshot(p)
    s['enmity']       = sp_n(extra['enmity'])
    s['quick magic']  = sp_n(extra['quick magic'])
    s['spell interruption rate'] = sp_n(extra['spell interruption rate'])
    s['weapon skill damage']     = sp_n(extra['weapon skill damage'])

    -- Magic Accuracy / Magic Attack Bonus (the approximation:
    -- gear + buff, plus half your BASE int. Magic skill is not included.)
    local base_int = sp_n(base.INT or base['int'])
    s['magic accuracy'] = math.floor(base_int / 2)
        + sp_n(gi['Magic Accuracy']) + sp_n(bi['Magic Accuracy'])
    s['magic attack bonus'] = math.floor(base_int / 2)
        + sp_n(gi['Magic Atk. Bonus']) + sp_n(bi['Magic Atk. Bonus'])

    -- Damage taken / defenses. Generic "Damage Taken" applies to every
    -- damage type, so it is added into PDT/MDT/BDT — wearing only DT
    -- gear still reduces physical, magical and breath damage.
    s['damage taken']          = sp_n(gi['DT']) + sp_n(bi['DT'])
    s['physical damage taken'] = sp_n(gi['PDT']) + sp_n(bi['PDT']) + s['damage taken']
    s['magic damage taken']    = sp_n(gi['MDT']) + sp_n(bi['MDT']) + s['damage taken']
    s['breath damage taken']   = sp_n(gi['BDT']) + sp_n(bi['BDT']) + s['damage taken']
    s['magic evasion']         = sp_n(gi['Magic Evasion']) + sp_n(bi['Magic Evasion'])
    s['magic def. bonus']      = sp_n(gi['Magic Def. Bonus']) + sp_n(bi['Magic Def. Bonus'])

    -- Elemental affinity (gear glyphs) and resistances (game-reported).
    for _, elem in ipairs(SP_ELEM_KEYS) do
        s[elem] = sp_n(extra[elem])
    end
    s.resist = {}
    local pr = windower.ffxi.get_player()
    if pr and pr.resist then
        for _, elem in ipairs(SP_ELEM_KEYS) do
            s.resist[elem] = sp_n(pr.resist[elem])
        end
    end

    -- Movement speed (gear max only — the full formula with
    -- Bolter's Roll / Mazurka / Quickening is not ported).
    s['movement speed'] = sp_n(extra['movement speed'])

    -- Job traits, then JP gifts (allow-list only).
    sp_apply_traits(s, p)
    sp_apply_gifts(s, p)

    -- Haste (values are /1024 in the engine; caps 25 / 43.75 / 25, total 80).
    local wy_ja_pct = sp_wyvern_ja_haste()
    local gear_h = math.min(sp_n(gi['Haste']), 256)
    local ma_h   = math.min(sp_n(bi.ma_haste), 448)
    local ja_h   = math.min(sp_n(bi.ja_haste) + wy_ja_pct * 10.24, 256)
    s['gear haste']  = gear_h / 10.24
    s['magic haste'] = ma_h / 10.24
    s['ja haste']    = ja_h / 10.24
    s['total haste'] = math.min(
        s['gear haste'] + s['magic haste'] + s['ja haste'], 80)

    -- Wyvern at max Spirit Link level (5) also grants the DRG Double
    -- Attack +10% — the Gift effect when the wyvern is max level
    -- (Attack+20% / Defense+20% / Haste+10% come with it; the Haste is
    -- the JA haste already added above). Same condition as max JA haste.
    if sp_wyvern_level() == 5 then
        s['double attack'] = s['double attack'] + 10
    end

    -- Dual Wield: gear + buff, trait, and what is still needed for cap.
    s['dual wield'] = sp_n(gi['Dual Wield']) + sp_n(bi['Dual Wield'])
    local ok_dw, trait_dw = pcall(determine_DW)
    s['dw trait'] = ok_dw and sp_n(trait_dw) or 0
    local ok_need, dw_need = pcall(dual_wield_needed)
    s['dw needed'] = ok_need and sp_n(dw_need) or 0
    if s['dw needed'] < 0 then s['dw needed'] = 0 end

    -- TP per hit / hits to WS.
    local ok_tp, tp = pcall(get_tp_per_hit)
    if ok_tp and tp then
        s['tp per hit'] = sp_n(tp.tp_per_hit_melee)
        s['tp per hit range'] = sp_n(tp.tp_per_hit_range)
        s['hits to ws'] = s['tp per hit'] > 0
            and math.ceil(1000 / s['tp per hit']) or 0
    else
        s['tp per hit'] = 0
        s['tp per hit range'] = 0
        s['hits to ws'] = 0
    end

    -- ── Pet section ──────────────────────────────────────────────────────
    if pet_out then
        local buffs = {}
        -- Windower exposes the pet's buffs on the mob object when the
        -- build supports it; if not, the list stays empty (README).
        if type(pet.buffs) == 'table' then
            for _, bid in pairs(pet.buffs) do
                if type(bid) == 'number' and bid > 0 and bid < 2000 then
                    local b = res and res.buffs and res.buffs[bid]
                    local name = b and (b.en or b.name)
                    if name then buffs[#buffs + 1] = name end
                end
            end
        end
        s.pet = {
            name         = pet.name or 'Pet',
            hpp          = tonumber(pet.hpp) or 0,
            tp           = tonumber(pet.tp) or 0,
            buffs        = buffs,
            wyvern_level = sp_wyvern_level(),
            wyvern_ja    = wy_ja_pct,
            -- Bonuses your gear gives the pet ("Pet:" / "Wyvern:" lines).
            -- NOTE: the wyvern's Double Attack from job points / wyvern
            -- level ("+3% DA per wyvern level at 1200 JP") is an
            -- UNVERIFIED claim in the source — it is NOT added.
            ['double attack']     = sp_n(pet_stats['double attack']),
            ['triple attack']     = sp_n(pet_stats['triple attack']),
            ['quadruple attack']  = sp_n(pet_stats['quadruple attack']),
            ['critical hit rate'] = sp_n(pet_stats['critical hit rate']),
            ['accuracy']          = sp_n(pet_stats['accuracy']),
            ['attack']            = sp_n(pet_stats['attack']),
        }
    else
        s.pet = nil
    end

    return s
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Render — GearInfo-style grid: label above value, category colors
-- ═══════════════════════════════════════════════════════════════════════════
local function sp_fmt_pct(v, decimals)
    if decimals and decimals > 0 then
        -- Lua 5.1 string.format does NOT support '%.*f' (the '*' precision
        -- is not a valid option there) — build the precision in literally.
        return string.format('%.' .. math.floor(tonumber(decimals) or 0) .. 'f%%', v)
    end
    return string.format('%d%%', math.floor(v + 0.5))
end


-- ── Grid ───────────────────────────────────────────────────────────────────
-- A cell is { label, value, lc, vc } (lc/vc are {r,g,b} colors).
-- The grid is 4 columns; each row of cells renders as TWO text lines: a
-- label line (category-colored) over a value line. That's the GearInfo
-- box look, minus the box borders — a single `texts` string can't draw
-- borders, but the stacked label/value + colors give the same scannability.
-- (Grid constants SP_COLS / SP_CELL_W / SP_GAP / SP_PANEL_W live near the
-- top of the file, before the display section — sp_apply_lines needs
-- SP_PANEL_W and Lua locals only exist after their declaration.)

-- Palette (active skin's values; sp_apply_skin() reassigns these).
local _pal = SP_DEFAULT_SKIN.palette
local C_WHITE  = _pal.white
local C_DIM    = _pal.dim
local C_BLUE   = _pal.blue
local C_AMBER  = _pal.amber
local C_RED    = _pal.red
local C_GREEN  = _pal.green
local C_CYAN   = _pal.cyan
local C_PURP   = _pal.purple
local C_ORANGE = _pal.orange
local C_ROSE   = _pal.rose
local C_HDR    = _pal.header

local function sp_cs(c)
    return '\\cs(' .. c[1] .. ',' .. c[2] .. ',' .. c[3] .. ')'
end

-- Center a plain (ASCII) string in a cell `width` characters wide.
-- The padding is computed in PIXELS, not characters: in a proportional
-- font a space is much narrower than 'X', so padding by character count
-- leaves the string visibly left of center. The cell is width * sp_w_hdr
-- pixels wide and the string is estimated at #s * sp_w_hdr pixels (an
-- 'X' average — exact for monospace fonts, a good estimate otherwise);
-- the leftover pixels are filled with spaces at the measured space
-- width. For a monospace font the space width equals the character
-- width, so this is byte-identical to the old character-count padding
-- (left = floor(pad/2), the extra space on the right when pad is odd).
local function sp_center(s, width)
    s = tostring(s)
    -- The padding width: (width - #s) is an exact integer subtraction,
    -- while width*x - #s*x loses a hair to floating-point cancellation
    -- and can drop a centered label a whole space left (Courier New 14:
    -- 'STR' in an 11-char cell centered at 3 spaces instead of 4).
    -- The corrected form is used only by measured skins; the default
    -- skin keeps the v1.5.2 formula byte-for-byte (its Haste line
    -- relies on the old rounding).
    local pad_px
    if SP_USE_MEASURED then
        pad_px = (width - #s) * sp_w_hdr
    else
        pad_px = width * sp_w_hdr - #s * sp_w_hdr
    end
    if pad_px <= 0 then return s end
    local space_w = (sp_w_space_hdr and sp_w_space_hdr > 0)
                    and sp_w_space_hdr or sp_w_hdr
    local left = math.floor((pad_px / 2) / space_w)
    local right = math.floor((pad_px - left * space_w) / space_w)
    return string.rep(' ', left) .. s .. string.rep(' ', right)
end

-- Pull the number out of a value string ('25.0%', '-33%', '+25%', '1305').
-- Returns nil for non-numeric values ('ready', '').
local function sp_num(v)
    local num = tostring(v):match('^%+?(-?[%d%.]+)%%?$')
    return num and tonumber(num) or nil
end

-- Value color: dim when zero, green for negative damage-taken, cyan when a
-- haste value is at its cap, the skin's value_color otherwise.
local function sp_vc(v, kind, cap)
    local n = sp_num(v)
    if n == nil then return SP_VALUE_COLOR or C_WHITE end
    if kind == 'dt' then
        if n < 0 then return C_GREEN end
        if n == 0 then return C_DIM end
        return SP_VALUE_COLOR or C_WHITE
    end
    if kind == 'haste' and cap and n >= cap then return C_CYAN end
    if n == 0 then return C_DIM end
    return SP_VALUE_COLOR or C_WHITE
end

-- label, value, label-color, kind ('dt', 'haste', or nil) + optional cap.
-- A cell with no label color uses the skin's label_color.
local function sp_cell(label, value, lc, kind, cap)
    return { label = tostring(label), value = tostring(value),
             lc = lc or SP_LABEL_COLOR or C_WHITE,
             vc = sp_vc(value, kind, cap) }
end

-- Build a value line whose values sit directly under their labels.
-- Labels are laid out by character count at the header size, so label
-- cell j (0-based) is centered at (j*13 + 6) * sp_w_hdr pixels from the
-- line start. Values are a smaller size with a narrower advance, so
-- centering them by character count drifts them left of their labels
-- (worse toward the right edge). Instead each value is placed by pixel:
-- spaces are inserted until its center lands on its label's center.
-- The spaces are counted at the measured SPACE width (not the character
-- width — in a proportional font a space is much narrower than 'X', so
-- counting spaces at the character width would land the values left of
-- their labels). One more nudge: sp_center pads odd-length labels with
-- the extra space on the right, so those labels sit half a header-char
-- left of their cell center — the values are shifted left by that
-- half-char to match.
local function sp_value_line(cells, i)
    local parts = {}
    local cur_x = 0
    local space_w = (sp_w_space_val and sp_w_space_val > 0)
                    and sp_w_space_val or sp_w_val
    for j = 0, SP_COLS - 1 do
        local c = cells[i + j] or sp_cell('', '', C_WHITE, C_WHITE)
        local center_x = (j * (SP_CELL_W + #SP_GAP) + SP_CELL_W / 2) * sp_w_hdr
                         - sp_w_hdr / 2
        local vtext = tostring(c.value)
        local v_w = #vtext * sp_w_val
        local start_x = center_x - v_w / 2
        local spaces = math.max(0, math.floor((start_x - cur_x) / space_w + 0.5))
        parts[#parts + 1] = string.rep(' ', spaces)
        parts[#parts + 1] = sp_cs(c.vc) .. vtext
        cur_x = cur_x + spaces * space_w + v_w
    end
    return table.concat(parts) .. sp_cs(C_WHITE)
end

-- Render a group of cells into `lines` as label/value line pairs.
-- Each group starts on a fresh row; a short last row is padded with blanks.
-- Lines are descriptors: { text = "...", kind = "label"|"value" }.
-- Grid lines carry grid = true: their cells are positioned by their own
-- math (labels/values centered in-cell), so text_align never shifts the
-- whole line (that would pull the values out from under their labels).
local function sp_grid(lines, cells)
    local i = 1
    while i <= #cells do
        local lab, val = {}, {}
        for j = 0, SP_COLS - 1 do
            local c = cells[i + j] or sp_cell('', '', C_WHITE, C_WHITE)
            lab[#lab + 1] = sp_cs(c.lc) .. sp_center(c.label, SP_CELL_W)
        end
        lines[#lines + 1] = { text = table.concat(lab, SP_GAP) .. sp_cs(C_WHITE), kind = 'label', grid = true }
        lines[#lines + 1] = { text = sp_value_line(cells, i), kind = 'value', grid = true }
        i = i + SP_COLS
    end
end

-- ── Sections ─────────────────────────────────────────────────────────────
-- The panel's stats, grouped into named sections in the panel's existing
-- order. Each section is { name, color, groups, buffs, pet } where groups
-- is a list of cell lists (one sp_grid call each — kept separate so a
-- short last row pads exactly as it did before) and buffs is an optional
-- trailing line (pet buffs). A section is only included when it has at
-- least one cell. The flat grid layout renders the sections in this
-- order with no headers, which reproduces the v1.3.0 panel exactly;
-- the sections layout adds a title divider + a header line per section.
local function sp_build_sections()
    local secs = {}
    local function add(name, color, groups, buffs, pet)
        -- Only keep sections that actually have cells.
        local n = 0
        for _, g in ipairs(groups) do n = n + #g end
        if n == 0 then return end
        secs[#secs + 1] = { name = name, color = color, groups = groups,
                            buffs = buffs, pet = pet or false }
    end

    -- Primary stats.
    add('Attributes', C_ROSE, {{
        sp_cell('STR', S.str, C_ROSE), sp_cell('DEX', S.dex, C_ROSE),
        sp_cell('VIT', S.vit, C_ROSE), sp_cell('AGI', S.agi, C_ROSE),
        sp_cell('INT', S.int, C_ROSE), sp_cell('MND', S.mnd, C_ROSE),
        sp_cell('CHR', S.chr, C_ROSE),
    }})

    -- Accuracy / Attack / Evasion / Defense.
    local accatt = {
        sp_cell('Acc', S.accuracy, C_BLUE),
        sp_cell('Att', S.attack, C_BLUE),
        sp_cell('Eva', S.evasion, C_BLUE),
        sp_cell('Def', S.defense, C_BLUE),
    }
    if (S.accuracy2 or 0) ~= 0 or (S.attack2 or 0) ~= 0 then
        accatt[#accatt + 1] = sp_cell('Acc.2', S.accuracy2, C_BLUE)
        accatt[#accatt + 1] = sp_cell('Att.2', S.attack2, C_BLUE)
    end
    add('Melee', C_BLUE, {accatt})

    -- Multi-attack / crit / TP economy.
    add('Multi-Attack', C_AMBER, {{
        sp_cell('DA', sp_fmt_pct(S['double attack']), C_AMBER),
        sp_cell('TA', sp_fmt_pct(S['triple attack']), C_AMBER),
        sp_cell('QA', sp_fmt_pct(S['quadruple attack']), C_AMBER),
        sp_cell('Crit', sp_fmt_pct(S['critical hit rate']), C_AMBER),
        sp_cell('CritDmg', '+' .. sp_fmt_pct(S['critical hit damage']), C_AMBER),
        sp_cell('STP', S['store tp'], C_AMBER),
        sp_cell('S.Blow', S['subtle blow'], C_AMBER),
    }})

    -- Haste (GearInfo labels: G/M/JA/Total).
    add('Haste', C_RED, {{
        sp_cell('G-Haste', sp_fmt_pct(S['gear haste'], 1), C_RED, 'haste', 25),
        sp_cell('M-Haste', sp_fmt_pct(S['magic haste'], 1), C_RED, 'haste', 43.75),
        sp_cell('JA-Haste', sp_fmt_pct(S['ja haste'], 1), C_RED, 'haste', 25),
        sp_cell('Total', sp_fmt_pct(S['total haste'], 1), C_RED, 'haste', 80),
    }})

    -- TP / Dual Wield.
    local tp_dw = {
        sp_cell('TP/swing', S['tp per hit'], C_GREEN),
        sp_cell('X-hit', S['hits to ws'], C_GREEN),
        sp_cell('DW', sp_fmt_pct(S['dual wield']), C_GREEN),
        sp_cell('DW Tr.', sp_fmt_pct(S['dw trait']), C_GREEN),
    }
    if (S['dw needed'] or 0) > 0 then
        tp_dw[#tp_dw + 1] = sp_cell('Needed', sp_fmt_pct(S['dw needed']), C_GREEN)
    end
    add('TP & Dual Wield', C_GREEN, {tp_dw})

    -- Caster / sustain. Fast Cast lives here (v1.5.3), not in
    -- Multi-Attack — it is a casting stat.
    local caster = {
        sp_cell('MAcc', S['magic accuracy'], C_CYAN),
        sp_cell('MAB', S['magic attack bonus'], C_CYAN),
        sp_cell('CurePot', sp_fmt_pct(S['cure potency']), C_CYAN),
        sp_cell('FC', sp_fmt_pct(S['fast cast']), C_CYAN),
    }
    if (S['regen'] or 0) ~= 0 then caster[#caster + 1] = sp_cell('Regen', S['regen'], C_CYAN) end
    if (S['refresh'] or 0) ~= 0 then caster[#caster + 1] = sp_cell('Refresh', S['refresh'], C_CYAN) end
    if (S['regain'] or 0) ~= 0 then caster[#caster + 1] = sp_cell('Regain', S['regain'], C_CYAN) end
    if (S['quick magic'] or 0) ~= 0 then
        caster[#caster + 1] = sp_cell('QuickMag', sp_fmt_pct(S['quick magic']), C_CYAN)
    end
    if (S['spell interruption rate'] or 0) ~= 0 then
        caster[#caster + 1] = sp_cell('S.Int', S['spell interruption rate'] .. '%', C_CYAN)
    end
    add('Magic', C_CYAN, {caster})

    -- Damage taken / defenses.
    local def = {
        sp_cell('DT', sp_fmt_pct(S['damage taken']), C_PURP, 'dt'),
        sp_cell('PDT', sp_fmt_pct(S['physical damage taken']), C_PURP, 'dt'),
        sp_cell('MDT', sp_fmt_pct(S['magic damage taken']), C_PURP, 'dt'),
        sp_cell('BDT', sp_fmt_pct(S['breath damage taken']), C_PURP, 'dt'),
        sp_cell('MEva', S['magic evasion'], C_PURP),
        sp_cell('MDB', S['magic def. bonus'], C_PURP),
    }
    if (S['enmity'] or 0) ~= 0 then def[#def + 1] = sp_cell('Enmity', S['enmity'], C_PURP) end
    add('Defense', C_PURP, {def})

    -- Ranged (only when something there is nonzero).
    if (S.ranged_accuracy or 0) ~= 0 or (S.ranged_attack or 0) ~= 0
       or (S['tp per hit range'] or 0) ~= 0 or (S.snapshot or 0) ~= 0 then
        local rng = {
            sp_cell('R.Acc', S.ranged_accuracy, C_BLUE),
            sp_cell('R.Att', S.ranged_attack, C_BLUE),
            sp_cell('Snapshot', sp_fmt_pct(S.snapshot), C_BLUE),
        }
        if (S['tp per hit range'] or 0) ~= 0 then
            rng[#rng + 1] = sp_cell('TP/shot', S['tp per hit range'], C_BLUE)
        end
        add('Ranged', C_BLUE, {rng})
    end

    -- Elemental affinity (only when nonzero).
    local elems = {}
    for _, elem in ipairs(SP_ELEM_KEYS) do
        if (S[elem] or 0) ~= 0 then
            elems[#elems + 1] = sp_cell(
                elem:sub(1, 1):upper() .. elem:sub(2), '+' .. tostring(S[elem]), C_ORANGE)
        end
    end
    if #elems > 0 then add('Elements', C_ORANGE, {elems}) end

    -- Resistances (game-reported; only when nonzero). The label is
    -- the bare element name in the sections layout — the section
    -- header already says 'Resistances', so the 'Res ' prefix is
    -- redundant there, and dropping it keeps every label within the
    -- 9-char cell (v1.5.4). In the flat grid layout there are no
    -- headers, so the prefix stays: without it the row would be
    -- indistinguishable from Elements.
    local resists = {}
    if S.resist then
        for _, elem in ipairs(SP_ELEM_KEYS) do
            if (S.resist[elem] or 0) ~= 0 then
                local elem_name = elem:sub(1, 1):upper() .. elem:sub(2)
                local label = elem_name
                if SP_LAYOUT ~= 'sections' then
                    label = 'Res ' .. elem_name
                end
                resists[#resists + 1] = sp_cell(
                    label, '+' .. tostring(S.resist[elem]), C_ORANGE)
            end
        end
    end
    if #resists > 0 then add('Resistances', C_ORANGE, {resists}) end

    -- Extras (v1.5.3): Weapon Skill Damage and Movement Speed in one
    -- section at the end of the main sections (where Movement was),
    -- before the Pet section. Only renders when at least one is
    -- nonzero.
    do
        local extra = {}
        if (S['weapon skill damage'] or 0) ~= 0 then
            extra[#extra + 1] = sp_cell('WSD',
                sp_fmt_pct(S['weapon skill damage']), C_AMBER)
        end
        if (S['movement speed'] or 0) ~= 0 then
            extra[#extra + 1] = sp_cell('SPEED',
                '+' .. sp_fmt_pct(S['movement speed']), C_WHITE)
        end
        if #extra > 0 then add('Extras', C_AMBER, {extra}) end
    end

    -- ── Pet section ──────────────────────────────────────────────────
    if S.pet then
        local pt = S.pet
        local prow = {
            sp_cell('HP', sp_fmt_pct(pt.hpp), C_AMBER),
            sp_cell('TP', pt.tp, C_AMBER),
        }
        if (pt.wyvern_level or 0) > 0 then
            prow[#prow + 1] = sp_cell('Wyvern Lv', pt.wyvern_level, C_AMBER)
            prow[#prow + 1] = sp_cell('JA Haste',
                '+' .. sp_fmt_pct(pt.wyvern_ja or 0), C_AMBER)
        end
        local groups = {prow}
        local pstat = {}
        if (pt['double attack'] or 0) ~= 0 then
            pstat[#pstat + 1] = sp_cell('Pet DA', sp_fmt_pct(pt['double attack']), C_AMBER)
        end
        if (pt['triple attack'] or 0) ~= 0 then
            pstat[#pstat + 1] = sp_cell('Pet TA', sp_fmt_pct(pt['triple attack']), C_AMBER)
        end
        if (pt['quadruple attack'] or 0) ~= 0 then
            pstat[#pstat + 1] = sp_cell('Pet QA', sp_fmt_pct(pt['quadruple attack']), C_AMBER)
        end
        if (pt['critical hit rate'] or 0) ~= 0 then
            pstat[#pstat + 1] = sp_cell('Pet Crit', sp_fmt_pct(pt['critical hit rate']), C_AMBER)
        end
        if (pt['accuracy'] or 0) ~= 0 then
            pstat[#pstat + 1] = sp_cell('Pet Acc', pt['accuracy'], C_AMBER)
        end
        if (pt['attack'] or 0) ~= 0 then
            pstat[#pstat + 1] = sp_cell('Pet Att', pt['attack'], C_AMBER)
        end
        if #pstat > 0 then groups[#groups + 1] = pstat end
        local buffs = nil
        if pt.buffs and #pt.buffs > 0 then
            buffs = 'Buffs: ' .. table.concat(pt.buffs, ', ')
        end
        add(tostring(pt.name), C_AMBER, groups, buffs, true)
    end

    return secs
end

-- Format a section name per the skin's section_header_style.
local function sp_section_header_text(name)
    if SP_SECTION_STYLE == 'brackets' then
        return '[ ' .. name .. ' ]'
    elseif SP_SECTION_STYLE == 'plain' then
        return name
    elseif SP_SECTION_STYLE == 'line' then
        return '=== ' .. name .. ' ==='
    else
        return '-- ' .. name .. ' --'
    end
end

-- Hide sections in hidden_sections and apply section_order (both
-- matched by display name, case-insensitive; 'pet' matches the pet
-- section, whose display name is the pet's name). Unknown names are
-- ignored. Sections not listed in section_order keep their normal
-- order after the listed ones.
local function sp_filter_sections(secs)
    local out = {}
    for _, sec in ipairs(secs) do
        local key = sec.name:lower()
        if not SP_HIDDEN[key] and not (sec.pet and SP_HIDDEN['pet']) then
            out[#out + 1] = sec
        end
    end
    if SP_ORDER and #SP_ORDER > 0 then
        local ordered, placed = {}, {}
        for _, want in ipairs(SP_ORDER) do
            for _, sec in ipairs(out) do
                local key = sec.name:lower()
                if not placed[sec]
                   and (key == want or (sec.pet and want == 'pet')) then
                    ordered[#ordered + 1] = sec
                    placed[sec] = true
                    break
                end
            end
        end
        for _, sec in ipairs(out) do
            if not placed[sec] then ordered[#ordered + 1] = sec end
        end
        return ordered
    end
    return out
end

local function sp_render()
    if not S then
        sp_apply_lines({
            { text = 'stats — waiting for data…', kind = 'value' },
            { text = '//stats to toggle, //stats help for commands', kind = 'value' },
        })
        return
    end
    local lines = {}

    -- Window title: the skin's title, or (as always) your character
    -- name + job / subjob / levels. In 'left' mode the title keeps its
    -- classic sp_center padding (the v1.5.0 look); in 'center'/'right'
    -- mode the raw text is aligned by pixel measurement in
    -- sp_apply_lines, which is exact for proportional fonts (sp_center
    -- pads with spaces, and a space is much narrower than 'X' in
    -- Times New Roman, so the padded title sat visibly off-center).
    if SP_SHOW_TITLE then
        local header = SP_TITLE
        if not header then
            header = tostring(S.name or 'stats')
            if S.main_job then
                header = header .. '  ' .. tostring(S.main_job)
                           .. tostring(S.main_job_level or '')
                if S.sub_job then
                    header = header .. ' / ' .. tostring(S.sub_job)
                               .. tostring(S.sub_job_level or '')
                end
            end
        end
        local title_text = header
        if SP_TEXT_ALIGN == 'left' then
            title_text = sp_center(header, SP_PANEL_W)
        end
        lines[#lines + 1] = { text = sp_cs(SP_TITLE_COLOR or C_HDR)
            .. title_text .. sp_cs(C_WHITE),
            kind = 'header', font = SP_TITLE_FONT or SP_FONT,
            size = SP_TITLE_SIZE or SP_HDR_SIZE }
    end

    local secs = sp_filter_sections(sp_build_sections())
    if SP_LAYOUT == 'sections' then
        -- FFXIV-window look: a divider under the title, then each
        -- section with its own header line over its cells. The divider
        -- never shifts for text_align (it spans the panel by design).
        if SP_SHOW_TITLE then
            lines[#lines + 1] = { text = sp_cs(C_DIM)
                .. string.rep('-', SP_PANEL_W) .. sp_cs(C_WHITE),
                kind = 'label', noalign = true }
        end
        for si, sec in ipairs(secs) do
            if SP_SHOW_SECTION_HEADERS then
                local hdr_text = sp_section_header_text(sec.name)
                if SP_TEXT_ALIGN == 'left' then
                    hdr_text = sp_center(hdr_text, SP_PANEL_W)
                end
                lines[#lines + 1] = { text = sp_cs(SP_SECTION_COLOR or C_HDR)
                    .. hdr_text
                    .. sp_cs(C_WHITE), kind = 'header',
                    font = SP_SECTION_FONT or SP_FONT,
                    size = SP_SECTION_SIZE or SP_HDR_SIZE }
            end
            for _, g in ipairs(sec.groups) do
                sp_grid(lines, g)
            end
            if sec.buffs then
                lines[#lines + 1] = { text = sec.buffs, kind = 'value' }
            end
            -- Blank lines between sections (not after the last one).
            if SP_SECTION_SPACING and SP_SECTION_SPACING > 0
               and si < #secs then
                for _ = 1, SP_SECTION_SPACING do
                    lines[#lines + 1] = { text = '', kind = 'value' }
                end
            end
        end
    else
        -- Flat grid (v1.3.0): sections in order, no headers — except
        -- the pet section, which keeps its header line.
        for _, sec in ipairs(secs) do
            if sec.pet and SP_SHOW_SECTION_HEADERS then
                lines[#lines + 1] = { text = sp_cs(C_AMBER)
                    .. sp_section_header_text(sec.name)
                    .. sp_cs(C_WHITE), kind = 'header' }
            end
            for _, g in ipairs(sec.groups) do
                sp_grid(lines, g)
            end
            if sec.buffs then
                lines[#lines + 1] = { text = sec.buffs, kind = 'value' }
            end
        end
    end

    sp_apply_lines(lines)
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Skins — load + switch
-- ═══════════════════════════════════════════════════════════════════════════
local sp_skins = {}       -- name (lowercase) -> merged skin table
local sp_skin_names = {}  -- sorted skin names (for //stats skins)
local sp_skin = SP_DEFAULT_SKIN  -- active skin

-- Merge a skin file's table over the default: any field the file omits
-- falls back to the default skin's value (bg / palette merge per-key, so
-- a skin can override a single color). Numbers are sanitized so a bad
-- value can't break the layout math.
local function sp_merge_skin(tbl)
    local s = {}
    for k, v in pairs(SP_DEFAULT_SKIN) do s[k] = v end
    if type(tbl) == 'table' then
        for k, v in pairs(tbl) do s[k] = v end
        if type(tbl.bg) == 'table' then
            local bg = {}
            for k, v in pairs(SP_DEFAULT_SKIN.bg) do bg[k] = v end
            for k, v in pairs(tbl.bg) do bg[k] = v end
            s.bg = bg
        end
        if type(tbl.palette) == 'table' then
            local pal = {}
            for k, v in pairs(SP_DEFAULT_SKIN.palette) do pal[k] = v end
            for k, v in pairs(tbl.palette) do pal[k] = v end
            s.palette = pal
        end
    end
    local function num(v, fb, lo, hi)
        v = tonumber(v)
        if not v then return fb end
        if lo and v < lo then v = lo end
        if hi and v > hi then v = hi end
        return v
    end
    s.font = type(s.font) == 'string' and s.font ~= '' and s.font
             or SP_DEFAULT_SKIN.font
    s.hdr_size = num(s.hdr_size, SP_DEFAULT_SKIN.hdr_size, 8, 32)
    s.val_size = num(s.val_size, SP_DEFAULT_SKIN.val_size, 8, 32)
    s.pad = num(s.pad, SP_DEFAULT_SKIN.pad, 0, 40)
    s.cols = math.floor(num(s.cols, SP_DEFAULT_SKIN.cols, 1, 8))
    s.cell_w = math.floor(num(s.cell_w, SP_DEFAULT_SKIN.cell_w, 4, 40))
    -- Layout: only 'grid' or 'sections' are valid; anything else (or a
    -- missing field) falls back to the flat grid.
    s.layout = (s.layout == 'sections') and 'sections' or 'grid'
    -- Border: size 0 = no border; color is a plain {r, g, b} table.
    s.border_size = math.floor(num(s.border_size, 0, 0, 8))
    local function rgb(v, fb)
        if type(v) ~= 'table' then return nil end
        -- Accept {r, g, b} or {r = .., g = .., b = ..}.
        local r = v[1] ~= nil and v[1] or v.r
        local g = v[2] ~= nil and v[2] or v.g
        local b = v[3] ~= nil and v[3] or v.b
        return { num(r, fb, 0, 255), num(g, fb, 0, 255),
                 num(b, fb, 0, 255) }
    end
    s.border_color = rgb(s.border_color, 255)
    -- Background picture: path relative to the addon folder.
    s.background_image = (type(s.background_image) == 'string'
        and s.background_image ~= '') and s.background_image or nil
    -- image_alpha: 0-255, or a 0-1 fraction. nil = bg.alpha.
    if s.image_alpha ~= nil then
        local a = tonumber(s.image_alpha)
        if a then
            if a > 0 and a <= 1 then a = a * 255 end
            s.image_alpha = math.floor(math.max(0, math.min(255, a)))
        else
            s.image_alpha = nil
        end
    end
    -- Title: nil = character name + job (as always).
    s.title = (type(s.title) == 'string' and s.title ~= '')
              and s.title or nil
    s.title_color = rgb(s.title_color, 255)
    s.title_font = (type(s.title_font) == 'string'
        and s.title_font ~= '') and s.title_font or nil
    s.title_size = s.title_size ~= nil
        and num(s.title_size, SP_DEFAULT_SKIN.hdr_size, 8, 32) or nil
    s.show_title = s.show_title ~= false
    -- Section headers.
    s.section_header_color = rgb(s.section_header_color, 255)
    s.section_header_font = (type(s.section_header_font) == 'string'
        and s.section_header_font ~= '') and s.section_header_font or nil
    s.section_header_size = s.section_header_size ~= nil
        and num(s.section_header_size, SP_DEFAULT_SKIN.hdr_size, 8, 32)
        or nil
    local styles = { dashes = true, brackets = true, plain = true,
                     line = true }
    s.section_header_style = styles[s.section_header_style]
        and s.section_header_style or 'dashes'
    s.show_section_headers = s.show_section_headers ~= false
    -- Base label/value colors and value font.
    s.label_color = rgb(s.label_color, 255)
    s.value_color = rgb(s.value_color, 255)
    s.value_font = (type(s.value_font) == 'string'
        and s.value_font ~= '') and s.value_font or nil
    s.line_spacing = num(s.line_spacing, 0, 0, 40)
    s.section_spacing = math.floor(num(s.section_spacing, 0, 0, 5))
    -- hidden_sections / section_order: lists of names (copied, so the
    -- skin file's table is never mutated).
    local function namelist(v)
        if type(v) ~= 'table' then return nil end
        local out = {}
        for _, n in ipairs(v) do
            if type(n) == 'string' and n ~= '' then
                out[#out + 1] = n
            end
        end
        if #out == 0 then return nil end
        return out
    end
    s.hidden_sections = namelist(s.hidden_sections)
    s.section_order = namelist(s.section_order)
    -- Text outline: width 0 = no outline.
    s.stroke_width = num(s.stroke_width, 0, 0, 10)
    s.stroke_color = rgb(s.stroke_color, 0)
    -- Rounded corners: 0 = square corners. Any positive value uses the
    -- shipped rounded assets (the rendered radius is ~10px at a typical
    -- panel size and scales slightly with the panel).
    s.corner_radius = math.floor(num(s.corner_radius, 0, 0, 40))
    -- Text alignment: 'left' (classic), 'center', or 'right'.
    local aligns = { left = true, center = true, right = true }
    s.text_align = aligns[s.text_align] and s.text_align or 'left'
    s.bg.r = num(s.bg.r, 0, 0, 255)
    s.bg.g = num(s.bg.g, 0, 0, 255)
    s.bg.b = num(s.bg.b, 0, 0, 255)
    s.bg.alpha = num(s.bg.alpha, SP_DEFAULT_SKIN.bg.alpha, 0, 255)
    return s
end

-- Load every skins/*.lua (files starting with '_' are skipped — that's
-- where the template lives). A malformed file is skipped with a chat
-- warning, never a crash; the built-in default is always available.
local function sp_load_skins()
    sp_skins, sp_skin_names = {}, {}
    local dir = windower.addon_path .. 'skins/'
    local files = nil
    if windower.dir then
        local ok, list = pcall(windower.dir, dir)
        if ok and type(list) == 'table' then files = list end
    end
    if not files then files = { 'default.lua', 'xiv.lua', 'ffxi.lua',
                                 'ff1.lua' } end
    for _, fname in ipairs(files) do
        if type(fname) == 'string' then
            local base = fname:match('([^/\\]+)$') or fname
            if base:sub(-4) == '.lua' and base:sub(1, 1) ~= '_' then
                local name = base:sub(1, -5):lower()
                local chunk, err = loadfile(dir .. base)
                if not chunk then
                    sp_chat('skin "' .. name .. '" failed to load: '
                        .. tostring(err))
                else
                    local ok, tbl = pcall(chunk)
                    if not ok then
                        sp_chat('skin "' .. name .. '" error: '
                            .. tostring(tbl))
                    elseif type(tbl) ~= 'table' then
                        sp_chat('skin "' .. name
                            .. '" did not return a table — skipped')
                    else
                        local s = sp_merge_skin(tbl)
                        s.name = type(s.name) == 'string' and s.name ~= ''
                                 and s.name or name
                        sp_skins[name] = s
                        sp_skin_names[#sp_skin_names + 1] = name
                    end
                end
            end
        end
    end
    table.sort(sp_skin_names)
    if not sp_skins['default'] then
        sp_skins['default'] = sp_merge_skin(SP_DEFAULT_SKIN)
        sp_skin_names[#sp_skin_names + 1] = 'default'
        table.sort(sp_skin_names)
    end
end

-- Re-read ONE skin file from disk (hot reload): //stats skin <name>
-- picks up an edit without //lua r stats. On failure the previously
-- loaded version stays in sp_skins (the caller falls back to it with a
-- warning); a brand-new file is added to the skin list.
-- Returns true on success, or false + an error message.
local function sp_reload_skin_file(name)
    local key = tostring(name):lower()
    local dir = windower.addon_path .. 'skins/'
    local chunk, err = loadfile(dir .. key .. '.lua')
    if not chunk then return false, err end
    local ok, tbl = pcall(chunk)
    if not ok then return false, tbl end
    if type(tbl) ~= 'table' then
        return false, 'did not return a table'
    end
    local s = sp_merge_skin(tbl)
    s.name = type(s.name) == 'string' and s.name ~= ''
             and s.name or key
    sp_skins[key] = s
    local found = false
    for _, n in ipairs(sp_skin_names) do
        if n == key then found = true break end
    end
    if not found then
        sp_skin_names[#sp_skin_names + 1] = key
        table.sort(sp_skin_names)
    end
    return true
end

-- Assign the active palette to the C_* color locals. (A separate
-- function so sp_apply_skin stays under Lua 5.1's 60-upvalue limit —
-- the palette alone is eleven locals.)
local function sp_apply_palette(pal)
    C_WHITE, C_DIM, C_BLUE, C_AMBER = pal.white, pal.dim, pal.blue, pal.amber
    C_RED, C_GREEN, C_CYAN, C_PURP = pal.red, pal.green, pal.cyan, pal.purple
    C_ORANGE, C_ROSE, C_HDR = pal.orange, pal.rose, pal.header
end

-- ── Hiding sections (skin file + //stats hide/show) ───────────────────
-- Canonical section names (the 12 fixed sections + 'Pet' for the pet
-- section, whose display name is the pet's name). Used for matching
-- //stats hide/show arguments and for printing hidden lists.
local SP_SECTION_NAMES = { 'Attributes', 'Melee', 'Multi-Attack', 'Haste',
    'TP & Dual Wield', 'Magic', 'Defense', 'Ranged',
    'Elements', 'Resistances', 'Extras', 'Pet' }

-- The active skin's hidden_sections as a lowercase-key set.
local function sp_skin_hidden_keys()
    local out = {}
    local sh = sp_skin and sp_skin.hidden_sections
    if type(sh) == 'table' then
        for _, n in ipairs(sh) do
            out[tostring(n):lower()] = true
        end
    end
    return out
end

-- Effective hidden set = the skin file's list UNION the command-managed
-- list. Rebuilt whenever either changes (skin switch or hide/show).
local function sp_rebuild_hidden()
    SP_HIDDEN = {}
    for k in pairs(sp_skin_hidden_keys()) do SP_HIDDEN[k] = true end
    for k in pairs(SP_CMD_HIDDEN) do SP_HIDDEN[k] = true end
end

-- Persist the command-managed hidden set to sp_settings.hidden.
local function sp_persist_cmd_hidden()
    local list = {}
    for k in pairs(SP_CMD_HIDDEN) do list[#list + 1] = k end
    table.sort(list)
    sp_settings.hidden = list
    pcall(config.save, sp_settings)
end

-- Display name for a lowercase hidden key ('elements' -> 'Elements',
-- 'pet' -> 'Pet'); the pet's display name also reads as 'Pet'.
-- Unknown keys (e.g. a name a skin file listed that matches no
-- section) print as-is.
local function sp_section_display(key)
    for _, n in ipairs(SP_SECTION_NAMES) do
        if n:lower() == key then return n end
    end
    if S and S.pet and S.pet.name
       and tostring(S.pet.name):lower() == key then
        return 'Pet'
    end
    return key
end

-- True if a lowercase hidden key actually hides a section right now
-- (a canonical name, or the current pet's display name). The filter
-- ignores unknown names, so they are not real hidden sections.
local function sp_key_hides_section(key)
    for _, n in ipairs(SP_SECTION_NAMES) do
        if n:lower() == key then return true end
    end
    if S and S.pet and S.pet.name
       and tostring(S.pet.name):lower() == key then
        return true
    end
    return false
end

-- Match a //stats hide/show argument to one section. Returns
-- (key, display, reason, candidates): on a unique match the canonical
-- lowercase key + display name (reason/candidates nil); otherwise
-- nil, nil + a reason ('none' / 'ambiguous') + candidate display names.
-- Exact display-name match first, then a unique prefix match, then a
-- unique substring match. The pet section matches 'pet' and, while a
-- pet is out, its display name too.
local function sp_match_section(query)
    local q = tostring(query or ''):lower()
    q = q:gsub('^%s+', ''):gsub('%s+$', '')
    if q == '' then return nil, nil, 'none' end
    local cands = {}
    for _, n in ipairs(SP_SECTION_NAMES) do
        cands[#cands + 1] = { key = n:lower(), disp = n }
    end
    if S and S.pet and S.pet.name then
        local pn = tostring(S.pet.name)
        if pn ~= '' and pn:lower() ~= 'pet' then
            cands[#cands + 1] = { key = 'pet', disp = pn }
        end
    end
    for _, c in ipairs(cands) do
        if c.disp:lower() == q then return c.key, c.disp end
    end
    local function collect(pred)
        local out = {}
        for _, c in ipairs(cands) do
            if pred(c.disp:lower()) then out[#out + 1] = c end
        end
        return out
    end
    local pref = collect(function(l) return l:sub(1, #q) == q end)
    if #pref == 1 then return pref[1].key, pref[1].disp end
    if #pref > 1 then
        local names = {}
        for _, c in ipairs(pref) do names[#names + 1] = c.disp end
        return nil, nil, 'ambiguous', names
    end
    local sub = collect(function(l) return l:find(q, 1, true) ~= nil end)
    if #sub == 1 then return sub[1].key, sub[1].disp end
    if #sub > 1 then
        local names = {}
        for _, c in ipairs(sub) do names[#names + 1] = c.disp end
        return nil, nil, 'ambiguous', names
    end
    return nil, nil, 'none'
end

-- List the sections currently hidden, labeled by where the hiding came
-- from (the command or the skin file).
local function sp_print_hidden()
    local cmd_list, skin_list = {}, {}
    for k in pairs(SP_CMD_HIDDEN) do
        cmd_list[#cmd_list + 1] = sp_section_display(k)
    end
    for k in pairs(sp_skin_hidden_keys()) do
        -- Only list keys that actually hide something (the filter
        -- ignores unknown names, so listing them would mislead).
        if sp_key_hides_section(k) then
            skin_list[#skin_list + 1] = sp_section_display(k)
        end
    end
    table.sort(cmd_list)
    table.sort(skin_list)
    if #cmd_list == 0 and #skin_list == 0 then
        sp_chat('no sections hidden')
        return
    end
    if #cmd_list > 0 then
        sp_chat('hidden (//stats hide): ' .. table.concat(cmd_list, ', '))
    end
    if #skin_list > 0 then
        sp_chat('hidden (skin file): ' .. table.concat(skin_list, ', '))
    end
end

-- Shared "no match / ambiguous" message for hide/show.
local function sp_match_error(query, reason, cands)
    if reason == 'ambiguous' then
        sp_chat('"' .. tostring(query) .. '" matches more than one section: '
            .. table.concat(cands, ', ') .. ' — be more specific')
    else
        sp_chat('no section named "' .. tostring(query) .. '" — available: '
            .. table.concat(SP_SECTION_NAMES, ', '))
    end
end

-- Hide one section (command-managed, persisted). The panel re-renders
-- at once, the same way a skin switch does.
local function sp_hide_section(query)
    local key, disp, reason, cands = sp_match_section(query)
    if not key then
        sp_match_error(query, reason, cands)
        return
    end
    if SP_CMD_HIDDEN[key] then
        sp_chat(disp .. ' is already hidden')
        return
    end
    if sp_skin_hidden_keys()[key] then
        sp_chat(disp .. ' is already hidden by the skin file')
        return
    end
    SP_CMD_HIDDEN[key] = true
    sp_persist_cmd_hidden()
    sp_rebuild_hidden()
    sp_render()
    sp_chat(disp .. ' hidden')
end

-- Unhide one section (removes it from the command-managed list only —
-- if the skin file also hides it, it stays hidden and the message
-- says so).
local function sp_show_section(query)
    local key, disp, reason, cands = sp_match_section(query)
    if not key then
        sp_match_error(query, reason, cands)
        return
    end
    if SP_CMD_HIDDEN[key] then
        SP_CMD_HIDDEN[key] = nil
        sp_persist_cmd_hidden()
        sp_rebuild_hidden()
        sp_render()
        sp_chat(disp .. ' shown')
    elseif sp_skin_hidden_keys()[key] then
        sp_chat(disp .. ' is hidden by the skin file (hidden_sections) — '
            .. 'remove it there or switch skins to show it')
    else
        sp_chat(disp .. ' is not hidden')
    end
end

-- Unhide everything the command hid (the skin file's list is untouched).
local function sp_show_all_sections()
    if next(SP_CMD_HIDDEN) == nil then
        sp_chat('no sections hidden by command')
        return
    end
    SP_CMD_HIDDEN = {}
    sp_persist_cmd_hidden()
    sp_rebuild_hidden()
    sp_render()
    sp_chat('all sections shown')
end

-- Apply a skin immediately: display constants + palette, font metrics,
-- the background object, then re-render. The choice persists via
-- sp_settings (saved at once, not just on unload).
local function sp_apply_skin(name, quiet)
    local key = name and tostring(name):lower() or 'default'
    local s = sp_skins[key]
    if not s then
        if not quiet then
            sp_chat('unknown skin "' .. tostring(name) .. '" — available: '
                .. table.concat(sp_skin_names, ', '))
        end
        return false
    end
    sp_skin = s
    SP_FONT = s.font
    SP_HDR_SIZE = s.hdr_size
    SP_VAL_SIZE = s.val_size
    SP_PAD = s.pad
    SP_COLS = s.cols
    SP_CELL_W = s.cell_w
    SP_PANEL_W = SP_COLS * SP_CELL_W + (SP_COLS - 1) * #SP_GAP
    SP_LAYOUT = s.layout or 'grid'
    sp_apply_palette(s.palette)
    -- New skin fields (nil fields fall back to the palette / base values).
    SP_BORDER_SIZE = s.border_size or 0
    SP_BORDER_COLOR = s.border_color
    SP_CORNER_RADIUS = s.corner_radius or 0
    SP_TEXT_ALIGN = s.text_align or 'left'
    SP_CENTER_GRID = s.center_grid and true or false
    -- The built-in 'default' skin keeps the v1.5.2 proxy sizing
    -- exactly (byte-identical); every other skin is sized from the
    -- measured rendered lines.
    SP_USE_MEASURED = key ~= 'default'
    SP_BG_R, SP_BG_G, SP_BG_B = s.bg.r, s.bg.g, s.bg.b
    SP_TITLE = s.title
    SP_TITLE_COLOR = s.title_color or C_HDR
    SP_TITLE_FONT = s.title_font or s.font
    SP_TITLE_SIZE = s.title_size or s.hdr_size
    SP_SHOW_TITLE = s.show_title ~= false
    SP_SECTION_COLOR = s.section_header_color or C_HDR
    SP_SECTION_FONT = s.section_header_font or s.font
    SP_SECTION_SIZE = s.section_header_size or s.hdr_size
    SP_SECTION_STYLE = s.section_header_style or 'dashes'
    SP_SHOW_SECTION_HEADERS = s.show_section_headers ~= false
    SP_LABEL_COLOR = s.label_color or C_WHITE
    SP_VALUE_COLOR = s.value_color or C_WHITE
    SP_VALUE_FONT = s.value_font or s.font
    SP_LINE_SPACING = s.line_spacing or 0
    SP_SECTION_SPACING = s.section_spacing or 0
    -- Effective hidden set: the skin file's list UNION the
    -- command-managed list (//stats hide/show, persisted in settings).
    sp_rebuild_hidden()
    SP_ORDER = {}
    if type(s.section_order) == 'table' then
        for _, n in ipairs(s.section_order) do
            SP_ORDER[#SP_ORDER + 1] = tostring(n):lower()
        end
    end
    SP_STROKE_COLOR = s.stroke_color
    SP_STROKE_WIDTH = s.stroke_width or 0
    SP_BG_IMAGE = s.background_image
    SP_IMAGE_ALPHA = s.image_alpha or s.bg.alpha
    SP_BG_ALPHA = s.bg.alpha
    sp_measure_font()
    -- Update the background object (pcall: older texts builds may lack
    -- a setter — the re-render below still picks up the new metrics).
    pcall(function() sp_bg:bg_color(s.bg.r, s.bg.g, s.bg.b) end)
    pcall(function() sp_bg:bg_alpha(s.bg.alpha) end)
    pcall(function() sp_bg:padding(s.pad) end)
    pcall(function() sp_bg:font(s.font) end)
    pcall(function() sp_bg:size(s.hdr_size) end)
    -- Background picture + border frame for this skin (overrides the
    -- bg alpha above when a picture is shown — see sp_sync_skin_visuals).
    sp_sync_skin_visuals()
    sp_settings.skin = key
    pcall(config.save, sp_settings)
    if S then
        sp_render()
    else
        sp_apply_lines({{ text = 'stats — loading…', kind = 'value' }})
    end
    if not quiet then sp_chat('skin: ' .. (s.name or key)) end
    return true
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Change detection + event wiring
-- ═══════════════════════════════════════════════════════════════════════════
-- There is no native "gear changed" event in Windower, so stats
-- watches a cheap signature (equipped item ids + buff ids + job + pet
-- presence + JP spent) twice a second. The expensive recompute runs ONLY
-- when the signature actually changes; buff/job/zone events set the
-- dirty flag immediately so the panel reacts without waiting for the
-- next signature check.
local sp_dirty = true
local sp_last_sig = nil
local sp_primed = false

local function sp_signature()
    local parts = {}
    -- Gear fingerprint: equipped ITEM IDs (not slot indices — two
    -- different items can sit in the same inventory slot over time).
    -- Same pseudo-bag shape the engine's check_equipped() reads.
    local items = windower.ffxi.get_items and windower.ffxi.get_items()
    local eq = items and items.equipment
    if eq then
        for _, slot in ipairs(SP_SLOTS) do
            local id = 0
            local idx = eq[slot]
            local bag = eq[slot .. '_bag']
            if idx and idx ~= 0 and bag then
                local it = windower.ffxi.get_items(bag, idx)
                if it then id = it.id or 0 end
            end
            parts[#parts + 1] = tostring(id)
        end
    end
    local p = windower.ffxi.get_player()
    if p then
        parts[#parts + 1] = tostring(p.main_job or '')
        parts[#parts + 1] = tostring(p.main_job_level or 0)
        parts[#parts + 1] = tostring(p.sub_job or '')
        if p.job_points and p.main_job then
            local jd = p.job_points[p.main_job:lower()]
            parts[#parts + 1] = tostring(jd and jd.jp_spent or 0)
        end
        if p.buffs then
            local ids = {}
            for _, bid in pairs(p.buffs) do
                if type(bid) == 'number' then ids[#ids + 1] = bid end
            end
            table.sort(ids)
            for _, bid in ipairs(ids) do parts[#parts + 1] = tostring(bid) end
        end
        local pet = windower.ffxi.get_mob_by_target
                    and windower.ffxi.get_mob_by_target('pet')
        parts[#parts + 1] = pet and ('pet:' .. tostring(pet.index)) or 'nopet'
        parts[#parts + 1] = tostring(sp_wyvern.links)
    end
    return table.concat(parts, ',')
end

local function sp_refresh_if_needed(force)
    if not _gi then return end
    if not windower.ffxi.get_info().logged_in then
        if S ~= nil then
            S = nil
            sp_apply_lines({{ text = 'stats — not logged in', kind = 'value' }})
        end
        return
    end
    if not sp_primed then
        -- First successful run after login: prime the item cache so
        -- set bonuses etc. resolve without re-parsing every piece.
        pcall(_gi.prime_inventory)
        sp_primed = true
    end
    local sig = sp_signature()
    if force or sp_dirty or sig ~= sp_last_sig then
        sp_last_sig = sig
        sp_dirty = false
        local new_s = sp_compute()
        if new_s then
            S = new_s
            sp_render()
        end
    end
end

-- Side panel state/functions are defined below the event handlers that
-- call them, so forward-declare the locals here; otherwise the handlers
-- capture nil globals (v1.6.0 sp_side_sample spam).
local SP_SIDE = { buffs = {}, ws = {}, start = os.time(), last = 0,
                  elapsed = 0, box = nil,
                  dmg = { melee = 0, ws = 0, hits = 0, swings = 0,
                          combat = 0, last_dmg = 0 } }
local sp_side_reset, sp_side_sample, sp_side_lines, sp_side_render, sp_side_sync

-- Prerender loop: signature check twice a second, text re-render once a
-- second (so the Call Wyvern countdown ticks even when stats don't change).
local sp_last_check = 0
local sp_last_render = 0
windower.register_event('prerender', function()
    if not _gi then return end
    -- Keep the line primitives glued to the background while it is dragged.
    sp_sync_lines_to_bg()
    if sp_side_sync then sp_side_sync() end
    local now = os.clock()
    if now - sp_last_check >= 0.5 then
        sp_last_check = now
        sp_refresh_if_needed(false)
    end
    if now - sp_last_render >= 1.0 then
        sp_last_render = now
        if S and sp_settings.visible then sp_render() end
        sp_side_sample()
        sp_side_render()
    end
end)

windower.register_event('gain buff', function() sp_dirty = true end)
windower.register_event('lose buff', function() sp_dirty = true end)

windower.register_event('job change', function()
    sp_wyvern.links = 0
    sp_wyvern.pet_index = nil
    sp_dirty = true
end)

windower.register_event('zone change', function()
    sp_wyvern.links = 0
    sp_wyvern.pet_index = nil
    sp_dirty = true
end)

-- Incoming packets the engine needs (party/stats/buffs). The engine's
-- parse.i handlers keep member_table and player.stats fresh, which
-- check_buffs() reads for song/geo/roll potency.
windower.register_event('incoming chunk', function(id, data)
    if not _gi or not _gi.parse or not _gi.parse.i then return end
    local handler = _gi.parse.i[id]
    if handler then
        pcall(handler, data)
        sp_dirty = true
    end
end)

-- Spirit Link detection for the wyvern level counter. Windower's 'action' event passes one
-- table: category 6 = job ability, param = ability id. Only our own
-- casts count; the id is resolved by NAME so no hardcoded id.
windower.register_event('action', function(act)
    if not act or act.category ~= 6 or not act.param then return end
    local me = windower.ffxi.get_player()
    if not me or act.actor_id ~= me.id then return end
    local ab = res and res.job_abilities and res.job_abilities[act.param]
    if ab and ab.en == 'Spirit Link' then
        sp_wyvern_note_spirit_link()
        sp_dirty = true
    end
end)

windower.register_event('unload', function()
    -- Persist panel position (texts mutates settings.pos on drag; write
    -- it back explicitly so a drag always survives a reload).
    local ok, x, y = pcall(function() return sp_bg:pos() end)
    if ok and x and y then
        sp_settings.pos.x = x
        sp_settings.pos.y = y
    end
    if SP_SIDE.box then
        local ok2, x2, y2 = pcall(function() return SP_SIDE.box:pos() end)
        if ok2 and x2 and y2 then
            sp_settings.side_pos.x, sp_settings.side_pos.y = x2, y2
        end
        SP_SIDE.box:visible(false)
    end
    if SP_SIDE.row_texts then
        for _, rt in pairs(SP_SIDE.row_texts) do
            pcall(function() rt.name:visible(false) end)
            pcall(function() rt.pct:visible(false) end)
        end
    end
    if SP_SIDE.visuals then
        for _, img in pairs(SP_SIDE.visuals) do
            if type(img) == 'table' then
                for _, e in pairs(img) do pcall(function() e:visible(false) end) end
            else
                pcall(function() img:visible(false) end)
            end
        end
    end
    pcall(config.save, sp_settings)
    sp_show_panel(false)
    sp_destroy_visuals()
    -- Delete the line primitives so no orphan text survives the unload.
    for _, pr in ipairs(sp_line_prims) do
        pcall(windower.text.delete, pr)
    end
end)


-- Side panel (v1.6.0; icons + skin + drawn bars v1.6.2;
-- pixel-aligned columns v1.6.3):
-- buff uptime + weaponskill breakdown. Separate draggable window,
-- off by default, //stats panel on|off. The side panel follows the
-- active main-panel skin: font, value size, padding, background
-- color/alpha (or background picture), border, and palette colors
-- for headers/labels/values/bars all come from the same SP_* skin
-- state, so //stats skin <name> restyles both panels together.
-- Buff rows draw the status icon (when found) and a real uptime
-- bar (track + fill image prims) instead of the old '#' text bar.
-- Icon lookup, first hit wins:
--   1. stats/icons/status/<buff id>.png|.bmp  (drop your own pack in)
--   2. ../XivParty/assets/buffIcons/<buff id>.png
--   3. ../OmniWatch/icons/status/<buff id>.png|.bmp
--   4. extracted from the game DATs via the optional icon_extractor
--      library (buff_by_id) into stats/icons/status/<id>.bmp
-- No icon / no images library: the row falls back to plain text
-- with the '#' bar, exactly as v1.6.1 drew it.
-- Buff uptime is sampled once a second from player.buffs (robust to
-- missed gain/lose events); denominator is time since last reset.
-- WS rows come from category-3 action packets: landed vs miss
-- message, crit from the action effect flag (2 = critical hit).
-- Packet-level: a multi-hit WS is one landed/missed result, not
-- per-hit accuracy.
local SP_SIDE_ICON = 14          -- icon edge, px
local SP_SIDE_BAR_W = 60         -- uptime bar width, px
local SP_SIDE_BAR_H = 6          -- uptime bar height, px
local SP_SIDE_NAME_W = 92        -- fallback buff-name column width, px
local SP_SIDE_GAP = 6            -- name->bar and bar->% gap, px
SP_SIDE.icon_cache = {}          -- buff id -> path or false
SP_SIDE.rows = {}                -- last rendered buff rows {bid,pct}
SP_SIDE.visuals = {}             -- bg/border/icon/bar image prims
SP_SIDE.row_texts = {}           -- per-row name/% text objects (drawn mode)
SP_SIDE.name_w = SP_SIDE_NAME_W  -- measured widest displayed buff name, px
SP_SIDE.text_w_cache = {}        -- font|size|string -> measured width, px
SP_SIDE.skin_key = nil
SP_SIDE.last_x, SP_SIDE.last_y = nil, nil

-- 1x1 white BMP written at runtime: the tintable texture for the
-- side-panel background, border, and bar track/fill. (Auto-update
-- ships Lua only, so no PNG asset can be assumed present.)
local function sp_side_white_tex()
    local path = windower.addon_path .. 'icons/white.bmp'
    if sp_file_exists(path) then return path end
    pcall(os.execute, 'mkdir "' ..
        (windower.addon_path .. 'icons'):gsub('/', '\\') .. '" 2>nul')
    local f = io.open(path, 'wb')
    if not f then return nil end
    -- BITMAPFILEHEADER + BITMAPINFOHEADER + one white BGR pixel + pad
    f:write('BM' .. string.char(58,0,0,0, 0,0,0,0, 54,0,0,0,
        40,0,0,0, 1,0,0,0, 1,0,0,0, 1,0, 24,0, 0,0,0,0,
        4,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,0, 255,255,255,0))
    f:close()
    return sp_file_exists(path) and path or nil
end

local function sp_side_make_image(path, color, alpha)
    if not images or not path then return nil end
    local ok, img = pcall(images.new, {
        pos = { x = 0, y = 0 },
        size = { width = 1, height = 1 },
        color = { alpha = alpha or 255,
                  red = color and color[1] or 255,
                  green = color and color[2] or 255,
                  blue = color and color[3] or 255 },
        texture = { path = path, fit = false },
        draggable = false,
        visible = false,
    })
    if not ok or not img then return nil end
    return img
end

-- Optional DAT extraction, loaded once, failure = no extraction.
local sp_side_extractor, sp_side_extractor_tried = nil, false
local function sp_side_extract(bid)
    if not sp_side_extractor_tried then
        sp_side_extractor_tried = true
        local ok, mod = pcall(require, 'icon_extractor')
        if ok and type(mod) == 'table' and mod.buff_by_id then
            sp_side_extractor = mod
            if mod.ffxi_path and windower.ffxi_path then
                pcall(mod.ffxi_path, windower.ffxi_path)
            end
        end
    end
    if not sp_side_extractor then return nil end
    local dir = windower.addon_path .. 'icons/status/'
    pcall(os.execute, 'mkdir "' .. dir:gsub('/', '\\') .. '" 2>nul')
    local path = dir .. bid .. '.bmp'
    local co = coroutine.create(function()
        sp_side_extractor.buff_by_id(bid, path)
    end)
    local ok = coroutine.resume(co)
    if ok and coroutine.status(co) == 'suspended' then
        coroutine.resume(co)
    end
    return sp_file_exists(path) and path or nil
end

local function sp_side_icon_path(bid)
    local cached = SP_SIDE.icon_cache[bid]
    if cached ~= nil then return cached or nil end
    local base = windower.addon_path
    local candidates = {
        base .. 'icons/status/' .. bid .. '.png',
        base .. 'icons/status/' .. bid .. '.bmp',
        base .. '../XivParty/assets/buffIcons/' .. bid .. '.png',
        base .. '../OmniWatch/icons/status/' .. bid .. '.png',
        base .. '../OmniWatch/icons/status/' .. bid .. '.bmp',
    }
    local found = nil
    for _, path in ipairs(candidates) do
        if sp_file_exists(path) then found = path break end
    end
    if not found then found = sp_side_extract(bid) end
    SP_SIDE.icon_cache[bid] = found or false
    return found
end

sp_side_reset = function()
    SP_SIDE.buffs, SP_SIDE.ws = {}, {}
    SP_SIDE.start, SP_SIDE.elapsed = os.time(), 0
    SP_SIDE.dmg = { melee = 0, ws = 0, hits = 0, swings = 0,
                    combat = 0, last_dmg = 0 }
end
sp_side_sample = function()
    local now = os.time()
    if now == SP_SIDE.last then return end
    local dt = SP_SIDE.last > 0 and math.min(now - SP_SIDE.last, 5) or 0
    SP_SIDE.last = now
    if dt <= 0 then return end
    SP_SIDE.elapsed = SP_SIDE.elapsed + dt
    local me = windower.ffxi.get_player()
    -- Combat time: engaged, or damage dealt in the last 3 seconds
    -- (covers WS-from-idle and status flicker between targets).
    if me and (me.status == 1
               or now - (SP_SIDE.dmg.last_dmg or 0) <= 3) then
        SP_SIDE.dmg.combat = SP_SIDE.dmg.combat + dt
    end
    if not me or not me.buffs then return end
    local seen = {}
    for _, bid in pairs(me.buffs) do
        if type(bid) == 'number' and bid > 0 and not seen[bid] then
            seen[bid] = true
            SP_SIDE.buffs[bid] = (SP_SIDE.buffs[bid] or 0) + dt
        end
    end
end

-- Spaces needed to advance roughly `px` pixels in the side font.
local function sp_side_spaces(px)
    local w = sp_w_space_val
    if not w or w <= 0 then w = (SP_VAL_SIZE or 9) * 0.6 end
    return string.rep(' ', math.max(0, math.floor(px / w + 0.5)))
end

-- Measured pixel width of a string in the side-panel font. The
-- drawn columns are positioned in pixels (name/bar/% are separate
-- prims), never by space padding: in a proportional skin font the
-- space advance does not match the measured estimate, which left
-- the bar column and % drifting far right of the names (v1.6.2).
-- The scratch prim is PERSISTENT and its font/size are only re-set
-- when they change: a throwaway prim created, re-fonted, and read
-- in the same breath reports extents ~30% small (the font/size
-- change has not applied yet — same trap sp_true_hdr_metrics
-- documents), which put the bar column on top of long buff names
-- like Counterstance / Perfect Counter (v1.6.3). A measurement
-- taken right after a font/size change is therefore never cached,
-- so the next render re-measures with the metrics settled.
-- Buff-name widths do not rely on this at all — sp_side_render
-- measures the actual row text prims (see there).
local function sp_side_text_w(str)
    local key = SP_FONT .. '|' .. SP_VAL_SIZE .. '|' .. str
    local cached = SP_SIDE.text_w_cache[key]
    if cached then return cached end
    local w = #str * (SP_VAL_SIZE or 9) * 0.95
    local settled = SP_SIDE.measure_font == SP_FONT
        and SP_SIDE.measure_size == SP_VAL_SIZE
    pcall(function()
        if not SP_SIDE.measure_prim then
            SP_SIDE.measure_prim = 'stats_side_measure_tmp'
            windower.text.create(SP_SIDE.measure_prim)
            windower.text.set_visibility(SP_SIDE.measure_prim, false)
        end
        if not settled then
            windower.text.set_font(SP_SIDE.measure_prim, SP_FONT)
            windower.text.set_font_size(SP_SIDE.measure_prim,
                                        SP_VAL_SIZE)
            SP_SIDE.measure_font, SP_SIDE.measure_size =
                SP_FONT, SP_VAL_SIZE
        end
        windower.text.set_text(SP_SIDE.measure_prim, str)
        local ew = windower.text.get_extents(SP_SIDE.measure_prim)
        if ew and ew > 0 then w = math.max(w, ew) end
    end)
    if settled then SP_SIDE.text_w_cache[key] = w end
    return w
end

-- Analytic floor for a buff-name width, px: characters x a
-- per-character advance in units of the font size. Rendered
-- advances run ~0.9x the nominal size for the proportional skin
-- fonts (Times New Roman at 8.5: 'Perfect Counter' renders
-- ~116px, 0.91x size per char) and less for the monospace ones,
-- so the floor only ever widens the column past a stale/small
-- measurement — it never lets the bar overlap the name.
local function sp_side_name_floor(str)
    local f = (SP_FONT or ''):lower()
    local per = 0.95
    if f:find('consolas', 1, true) then per = 0.78
    elseif f:find('courier', 1, true) then per = 0.85 end
    return #str * (SP_VAL_SIZE or 9) * per
end

-- Sorted buff rows (top 12) + whether drawn visuals are possible.
local function sp_side_buff_rows()
    local rows = {}
    for bid, secs in pairs(SP_SIDE.buffs) do
        local b = res and res.buffs and res.buffs[bid]
        rows[#rows + 1] = { bid = bid,
            name = (b and b.en) or ('buff ' .. bid),
            pct = SP_SIDE.elapsed > 0
                  and secs * 100 / SP_SIDE.elapsed or 0 }
    end
    table.sort(rows, function(a, b) return a.pct > b.pct end)
    while #rows > 12 do rows[#rows] = nil end
    return rows
end

-- Actual vs projected DPS (v1.7.0). Actual: own melee + WS damage
-- over combat time. Projected is an ESTIMATE from current stats:
-- observed average melee hit and WS damage, expected multi-attack
-- hits per swing, hit rate, weapon delay with haste/Dual Wield
-- (80% delay-reduction cap), and TP/swing cycle time. It assumes
-- you stay engaged on target and WS at 1000 TP, so real fights
-- (movement, target swaps, holding TP) run under it.
local function sp_side_dps()
    local d = SP_SIDE.dmg
    local actual = nil
    if d.combat >= 5 and (d.melee + d.ws) > 0 then
        actual = (d.melee + d.ws) / d.combat
    end
    local proj, proj_note = nil, nil
    if S and d.hits >= 10 then
        local ok, wd = pcall(determine_Weapon_Delay)
        local delay = ok and wd and tonumber(wd.melee_delay) or 0
        local haste = math.min(sp_n(S['total haste']), 80) / 100
        local dw = 0
        if ok and wd and wd.sub then
            dw = math.min(sp_n(S['dual wield']) + sp_n(S['dw trait']), 80) / 100
        end
        local factor = math.max(0.2, (1 - dw) * (1 - haste))
        local interval = delay > 0 and delay / 60 * factor or 0
        if interval > 0 then
            local da = math.min(sp_n(S['double attack']), 100) / 100
            local ta = math.min(sp_n(S['triple attack']), 100) / 100
            local qa = math.min(sp_n(S['quadruple attack']), 100) / 100
            -- Expected attempts per swing, QA > TA > DA priority.
            local attempts = 1 + qa * 3 + (1 - qa) * ta * 2
                             + (1 - qa) * (1 - ta) * da
            local hands = 1
            if wd and wd.sub then hands = 2 end
            if player and player.equipment and player.equipment.main
               and player.equipment.main.skill == 'Hand-to-Hand' then
                hands = 2
            end
            attempts = attempts * hands
            local hit_rate = d.swings > 0
                and math.min(d.hits / d.swings, 1) or 0.95
            local landed = attempts * hit_rate
            local avg_hit = d.melee / d.hits
            proj = avg_hit * landed / interval
            local ws_dmg, ws_landed = 0, 0
            for _, w in pairs(SP_SIDE.ws) do
                ws_dmg = ws_dmg + w.dmg
                ws_landed = ws_landed + w.landed
            end
            local hits_ws = sp_n(S['hits to ws'])
            if ws_landed > 0 and hits_ws > 0 and landed > 0 then
                local cycle = hits_ws / landed * interval
                if cycle > 0 then
                    proj = proj + (ws_dmg / ws_landed) / cycle
                end
            else
                proj_note = 'melee only, no WS yet'
            end
        end
    end
    return actual, proj, proj_note
end

sp_side_lines = function(rows, drawn)
    local hdr = SP_SECTION_COLOR or C_HDR
    local lab = SP_LABEL_COLOR or C_WHITE
    local val = SP_VALUE_COLOR or C_WHITE
    local lines = { sp_cs(hdr) .. '-- Buff uptime / WS --' }
    if #rows == 0 then
        lines[#lines + 1] = sp_cs(lab) .. 'buffs: (none yet)'
    end
    for _, r in ipairs(rows) do
        if drawn then
            -- Blank placeholder line: icon, name, bar, and % are
            -- pixel-positioned prims (see sp_side_sync), so no
            -- space padding can drift the columns apart.
            lines[#lines + 1] = ' '
        else
            local filled = math.floor(r.pct / 10 + 0.5)
            lines[#lines + 1] = sp_cs(lab)
                .. string.format('%-16s ', r.name:sub(1, 16))
                .. sp_cs(r.pct >= 80 and C_GREEN
                         or r.pct >= 50 and C_AMBER or C_RED)
                .. string.rep('#', filled)
                .. sp_cs(C_DIM) .. string.rep('-', 10 - filled)
                .. sp_cs(val) .. string.format(' %3.0f%%', r.pct)
        end
    end
    lines[#lines + 1] = sp_cs(hdr) .. '-- Weaponskills --'
    local wrows = {}
    for _, w in pairs(SP_SIDE.ws) do wrows[#wrows + 1] = w end
    table.sort(wrows, function(a, b) return a.n > b.n end)
    if #wrows == 0 then
        lines[#lines + 1] = sp_cs(lab) .. 'ws: (none yet)'
    end
    for i = 1, math.min(#wrows, 10) do
        local w = wrows[i]
        lines[#lines + 1] = sp_cs(lab)
            .. string.format('%-16s ', w.name:sub(1, 16))
            .. sp_cs(val)
            .. string.format('n=%-3d land %3.0f%% crit %3.0f%% avg %d',
                w.n,
                w.n > 0 and w.landed * 100 / w.n or 0,
                w.landed > 0 and w.crits * 100 / w.landed or 0,
                w.landed > 0 and math.floor(w.dmg / w.landed) or 0)
    end
    lines[#lines + 1] = sp_cs(hdr) .. '-- DPS --'
    local actual, proj, proj_note = sp_side_dps()
    if actual and proj then
        lines[#lines + 1] = sp_cs(lab) .. 'actual   '
            .. sp_cs(val) .. string.format('%d', math.floor(actual + 0.5))
            .. sp_cs(lab) .. '  proj~ '
            .. sp_cs(val) .. string.format('%d', math.floor(proj + 0.5))
            .. sp_cs(proj > 0 and actual >= proj * 0.9 and C_GREEN
                     or C_AMBER)
            .. string.format('  %d%% of proj',
                proj > 0 and math.floor(actual * 100 / proj + 0.5) or 0)
    elseif actual then
        lines[#lines + 1] = sp_cs(lab) .. 'actual   '
            .. sp_cs(val) .. string.format('%d', math.floor(actual + 0.5))
            .. sp_cs(C_DIM) .. '  proj~ (need 10+ melee hits)'
    elseif proj then
        lines[#lines + 1] = sp_cs(lab) .. 'actual   '
            .. sp_cs(C_DIM) .. '(collecting)  '
            .. sp_cs(lab) .. 'proj~ '
            .. sp_cs(val) .. string.format('%d', math.floor(proj + 0.5))
    else
        lines[#lines + 1] = sp_cs(lab)
            .. 'actual/proj~: (fight something first)'
    end
    if proj_note then
        lines[#lines + 1] = sp_cs(C_DIM) .. 'proj~ = estimate, '
            .. proj_note
    elseif proj then
        lines[#lines + 1] = sp_cs(C_DIM)
            .. 'proj~ = estimate, assumes full uptime'
    end
    lines[#lines + 1] = sp_cs(C_DIM)
        .. string.format('session %dm  //stats panel reset',
            math.floor(SP_SIDE.elapsed / 60))
    return table.concat(lines, '\n')
end

-- (Re)build bg/border/icon/bar prims when the skin signature or the
-- displayed buff set changes. Creation order = draw order among
-- images: bg first, then border, bars, icons on top; all images
-- render below the text, and the texts bg goes transparent so it
-- cannot cover them.
local function sp_side_rebuild(rows)
    local v = SP_SIDE.visuals
    for _, img in pairs(v) do
        if type(img) == 'table' then
            for _, e in pairs(img) do pcall(images.destroy, e) end
        else
            pcall(images.destroy, img)
        end
    end
    SP_SIDE.visuals = {}
    v = SP_SIDE.visuals
    for _, rt in pairs(SP_SIDE.row_texts) do
        pcall(function() rt.name:destroy() end)
        pcall(function() rt.pct:destroy() end)
    end
    SP_SIDE.row_texts = {}
    local white = sp_side_white_tex()
    if not white then return false end
    -- Background: skin picture if it exists, else tinted white.
    local bg_path, bg_color, bg_alpha = white,
        { SP_BG_R, SP_BG_G, SP_BG_B }, SP_BG_ALPHA
    if SP_BG_IMAGE then
        local abs = windower.addon_path .. SP_BG_IMAGE
        if sp_file_exists(abs) then
            bg_path, bg_color = abs, { 255, 255, 255 }
            bg_alpha = SP_IMAGE_ALPHA or SP_BG_ALPHA
        end
    end
    v.bg = sp_side_make_image(bg_path, bg_color, bg_alpha)
    if not v.bg then return false end
    if SP_BORDER_SIZE and SP_BORDER_SIZE > 0 and SP_BORDER_COLOR then
        v.border = {}
        for _, side in ipairs({ 'top', 'bottom', 'left', 'right' }) do
            v.border[side] = sp_side_make_image(white, SP_BORDER_COLOR, 255)
        end
    end
    v.icons, v.tracks, v.fills = {}, {}, {}
    for i, r in ipairs(rows) do
        local icon = sp_side_icon_path(r.bid)
        if icon then
            v.icons[i] = sp_side_make_image(icon, { 255, 255, 255 }, 255)
        end
        v.tracks[i] = sp_side_make_image(white, C_DIM, 90)
        local fill_color = r.pct >= 80 and C_GREEN
            or r.pct >= 50 and C_AMBER or C_RED
        v.fills[i] = sp_side_make_image(white, fill_color, 255)
    end
    -- Name and % as their own text objects, positioned in pixels
    -- by sp_side_sync tight against the bar column.
    local lab = SP_LABEL_COLOR or C_WHITE
    local val = SP_VALUE_COLOR or C_WHITE
    local function row_text(str, color)
        local ok, t = pcall(texts.new, str, {
            pos = { x = 0, y = 0 },
            text = { font = SP_FONT, size = SP_VAL_SIZE, alpha = 255,
                     red = color[1], green = color[2], blue = color[3] },
            bg = { alpha = 0, red = 0, green = 0, blue = 0,
                   visible = false },
            flags = { draggable = false, bold = false },
            padding = 0,
        })
        if not ok or not t then return nil end
        pcall(function() t:visible(false) end)
        return t
    end
    for i, r in ipairs(rows) do
        local name_t = row_text(r.name:sub(1, 16), lab)
        local pct_t = row_text(string.format('%3.0f%%', r.pct), val)
        if not name_t or not pct_t then return false end
        SP_SIDE.row_texts[i] = { name = name_t, pct = pct_t }
    end
    return true
end

-- Position bg/border/icons/bars under the text box. Called every
-- prerender (cheap pos check) so visuals follow drags, and from
-- sp_side_render after the text/size updates.
sp_side_sync = function()
    if not SP_SIDE.box or not sp_settings.side_panel then return end
    local ok, bx, by = pcall(function() return SP_SIDE.box:pos() end)
    if not ok or not bx or not by then return end
    if bx == SP_SIDE.last_x and by == SP_SIDE.last_y
       and not SP_SIDE.dirty_visuals then return end
    SP_SIDE.last_x, SP_SIDE.last_y = bx, by
    SP_SIDE.dirty_visuals = false
    local v = SP_SIDE.visuals
    local w, h = SP_SIDE.w_px or 0, SP_SIDE.h_px or 0
    if v.bg then
        pcall(function() v.bg:pos(bx, by) end)
        pcall(function() v.bg:size(w, h) end)
        pcall(function() v.bg:visible(true) end)
    end
    if v.border then
        local bs = SP_BORDER_SIZE or 0
        local e = v.border
        local function edge(img, x, y, ew, eh)
            if not img then return end
            pcall(function() img:pos(x, y) end)
            pcall(function() img:size(ew, eh) end)
            pcall(function() img:visible(true) end)
        end
        edge(e.top, bx - bs, by - bs, w + 2 * bs, bs)
        edge(e.bottom, bx - bs, by + h, w + 2 * bs, bs)
        edge(e.left, bx - bs, by, bs, h)
        edge(e.right, bx + w, by, bs, h)
    end
    local line_h = sp_h_val
    if not line_h or line_h <= 0 then line_h = (SP_VAL_SIZE or 9) + 4 end
    local icon_x = bx + SP_PAD
    local name_x = icon_x + SP_SIDE_ICON + 4
    local bar_x = name_x + SP_SIDE.name_w + SP_SIDE_GAP
    local pct_x = bar_x + SP_SIDE_BAR_W + SP_SIDE_GAP
    for i, r in ipairs(SP_SIDE.rows) do
        -- Row 1 is the header; buff rows start at line 2.
        local row_y = by + SP_PAD + i * line_h
        local icon = v.icons and v.icons[i]
        if icon then
            pcall(function() icon:pos(icon_x, row_y) end)
            pcall(function() icon:size(SP_SIDE_ICON, SP_SIDE_ICON) end)
            pcall(function() icon:visible(true) end)
        end
        local bar_y = row_y + math.max(0, (line_h - SP_SIDE_BAR_H) / 2)
        local track = v.tracks and v.tracks[i]
        if track then
            pcall(function() track:pos(bar_x, bar_y) end)
            pcall(function() track:size(SP_SIDE_BAR_W, SP_SIDE_BAR_H) end)
            pcall(function() track:visible(true) end)
        end
        local rt = SP_SIDE.row_texts[i]
        if rt then
            pcall(function() rt.name:pos(name_x, row_y) end)
            pcall(function() rt.name:visible(true) end)
            pcall(function() rt.pct:pos(pct_x, row_y) end)
            pcall(function() rt.pct:visible(true) end)
        end
        local fill = v.fills and v.fills[i]
        if fill then
            local fw = math.max(0, math.min(SP_SIDE_BAR_W,
                SP_SIDE_BAR_W * r.pct / 100))
            pcall(function() fill:pos(bar_x, bar_y) end)
            pcall(function() fill:size(fw, SP_SIDE_BAR_H) end)
            pcall(function() fill:visible(fw > 0) end)
        end
    end
end

sp_side_render = function()
    if not sp_settings.side_panel then
        if SP_SIDE.box then SP_SIDE.box:visible(false) end
        for _, rt in pairs(SP_SIDE.row_texts) do
            pcall(function() rt.name:visible(false) end)
            pcall(function() rt.pct:visible(false) end)
        end
        for _, img in pairs(SP_SIDE.visuals) do
            if type(img) == 'table' then
                for _, e in pairs(img) do
                    pcall(function() e:visible(false) end)
                end
            else
                pcall(function() img:visible(false) end)
            end
        end
        SP_SIDE.last_x, SP_SIDE.last_y = nil, nil
        return
    end
    if not SP_SIDE.box then
        SP_SIDE.box = texts.new('', {
            pos = sp_settings.side_pos,
            text = { font = SP_FONT, size = SP_VAL_SIZE, alpha = 255,
                     red = 255, green = 255, blue = 255 },
            bg = { alpha = SP_BG_ALPHA, red = SP_BG_R,
                   green = SP_BG_G, blue = SP_BG_B, visible = true },
            flags = { draggable = true, bold = false },
            padding = SP_PAD,
        })
    end
    local rows = sp_side_buff_rows()
    SP_SIDE.rows = rows
    -- Name column width is computed below, after the row text
    -- prims exist, from their own extents (v1.6.4).
    -- Skin signature + displayed buff ids decide a visual rebuild.
    local ids = {}
    for _, r in ipairs(rows) do ids[#ids + 1] = r.bid .. ':' ..
        (r.pct >= 80 and 2 or r.pct >= 50 and 1 or 0) end
    local key = table.concat({ SP_FONT, SP_VAL_SIZE, SP_PAD,
        SP_BG_R, SP_BG_G, SP_BG_B, SP_BG_ALPHA,
        tostring(SP_BG_IMAGE), tostring(SP_BORDER_SIZE),
        table.concat(ids, ',') }, '|')
    local drawn = images ~= nil
    if drawn and key ~= SP_SIDE.skin_key then
        SP_SIDE.skin_key = key
        drawn = sp_side_rebuild(rows)
        if not drawn then SP_SIDE.skin_key = nil end
    elseif drawn and not SP_SIDE.visuals.bg then
        drawn = false
    end
    SP_SIDE.drawn = drawn
    -- Follow the active skin on the text box itself.
    pcall(function() SP_SIDE.box:font(SP_FONT) end)
    pcall(function() SP_SIDE.box:size(SP_VAL_SIZE) end)
    pcall(function() SP_SIDE.box:padding(SP_PAD) end)
    pcall(function() SP_SIDE.box:bg_color(SP_BG_R, SP_BG_G, SP_BG_B) end)
    -- Drawn mode: the bg prim IS the background; a solid texts bg
    -- would cover icons/bars (images render below text).
    pcall(function()
        SP_SIDE.box:bg_alpha(drawn and 0 or SP_BG_ALPHA)
    end)
    SP_SIDE.box:text(sp_side_lines(rows, drawn))
    SP_SIDE.box:visible(true)
    if drawn then
        for i, r in ipairs(rows) do
            local rt = SP_SIDE.row_texts[i]
            if rt then
                pcall(function()
                    rt.pct:text(string.format('%3.0f%%', r.pct))
                end)
            end
        end
        -- Name column = widest displayed name, measured on the
        -- actual row text prims (their extents are the rendered
        -- widths by construction), with an analytic floor so a
        -- stale first-frame extents read can never put the bar
        -- on top of a long name (v1.6.3: a throwaway measurement
        -- prim under-read ~30% and the 110px cap clipped the
        -- rest). Recomputed every render, so it converges as
        -- soon as the prims' metrics settle; cap raised past
        -- the widest 16-char name at the largest skin size.
        local name_w = 48
        for i, r in ipairs(rows) do
            local disp = r.name:sub(1, 16)
            local w = sp_side_name_floor(disp)
            local rt = SP_SIDE.row_texts[i]
            if rt then
                pcall(function()
                    local ew = rt.name:extents()
                    if ew and ew > 0 then
                        w = math.max(w, ew + 2)
                    end
                end)
            end
            name_w = math.max(name_w, w)
        end
        SP_SIDE.name_w = math.min(math.ceil(name_w), 150)
    end
    -- Panel pixel size for the bg/border prims.
    local w, h = 0, 0
    pcall(function()
        local ew, eh = SP_SIDE.box:extents()
        if ew and ew > 0 then w = ew end
        if eh and eh > 0 then h = eh end
    end)
    if drawn and #rows > 0 then
        -- Fit the panel to the drawn columns: pad + icon + name +
        -- gap + bar + gap + % + pad. Wider text lines (WS rows)
        -- still win via the extents width above.
        local buff_w = SP_PAD * 2 + SP_SIDE_ICON + 4
            + SP_SIDE.name_w + SP_SIDE_GAP + SP_SIDE_BAR_W
            + SP_SIDE_GAP + sp_side_text_w('100%')
        if buff_w > w then w = buff_w end
    end
    if w <= 0 then
        w = SP_PAD * 2 + SP_SIDE_ICON + 4 + SP_SIDE.name_w
            + SP_SIDE_BAR_W + 50
    end
    if h <= 0 then
        local line_h = sp_h_val
        if not line_h or line_h <= 0 then
            line_h = (SP_VAL_SIZE or 9) + 4
        end
        h = SP_PAD * 2 + line_h * (#rows + 13)
    end
    SP_SIDE.w_px, SP_SIDE.h_px = w, h
    SP_SIDE.dirty_visuals = true
    sp_side_sync()
end
windower.register_event('action', function(act)
    if not act or not act.targets then return end
    if act.category ~= 1 and act.category ~= 3 then return end
    local me = windower.ffxi.get_player()
    if not me or act.actor_id ~= me.id then return end
    if act.category == 1 then
        -- Own melee swings: each action entry is one attempt
        -- (multi-attack/kick included); param > 0 = landed hit.
        for _, t in ipairs(act.targets) do
            for _, a in ipairs(t.actions or {}) do
                SP_SIDE.dmg.swings = SP_SIDE.dmg.swings + 1
                if (a.param or 0) > 0 then
                    SP_SIDE.dmg.hits = SP_SIDE.dmg.hits + 1
                    SP_SIDE.dmg.melee = SP_SIDE.dmg.melee + a.param
                    SP_SIDE.dmg.last_dmg = os.time()
                end
            end
        end
        return
    end
    local ws = res and res.weapon_skills and res.weapon_skills[act.param]
    local name = (ws and ws.en) or ('WS ' .. tostring(act.param))
    local w = SP_SIDE.ws[name]
    if not w then
        w = { name = name, n = 0, landed = 0, crits = 0, dmg = 0 }
        SP_SIDE.ws[name] = w
    end
    for _, t in ipairs(act.targets) do
        for _, a in ipairs(t.actions or {}) do
            w.n = w.n + 1
            local miss = a.message == 188 or a.message == 324
                         or a.message == 659
            if not miss and (a.param or 0) > 0 then
                w.landed = w.landed + 1
                w.dmg = w.dmg + a.param
                SP_SIDE.dmg.ws = SP_SIDE.dmg.ws + a.param
                SP_SIDE.dmg.last_dmg = os.time()
                if a.effect == 2 then w.crits = w.crits + 1 end
            end
        end
    end
end)

-- ═══════════════════════════════════════════════════════════════════════════
-- Slash commands
-- ═══════════════════════════════════════════════════════════════════════════
local function sp_help()
    sp_chat('Commands: //stats (toggle panel) //stats show (panel)'
        .. ' //stats hide <section> //stats show <section>'
        .. ' //stats show all //stats hidden //stats refresh'
        .. ' //stats rank <1-11> //stats skin <name> //stats skins'
        .. ' //stats panel on|off|reset //stats debug //stats reparse //stats update'
        .. ' //stats update auto on|off //stats help  (//sp also works)')
end

windower.register_event('addon command', function(...)
    local args = {...}
    local cmd = args[1] and tostring(args[1]):lower() or ''
    if cmd == '' or cmd == 'toggle' then
        sp_settings.visible = not sp_settings.visible
        if sp_settings.visible then
            sp_show_panel(true)
            sp_refresh_if_needed(true)
        else
            sp_show_panel(false)
        end
        sp_chat(sp_settings.visible and 'panel shown' or 'panel hidden')
    elseif cmd == 'show' then
        local target = args[2]
        if not target or target == '' then
            -- Show the panel (unchanged).
            sp_settings.visible = true
            sp_show_panel(true)
            sp_refresh_if_needed(true)
        elseif tostring(target):lower() == 'all' and args[3] == nil then
            sp_show_all_sections()
        else
            sp_show_section(table.concat(args, ' ', 2))
        end
    elseif cmd == 'hide' then
        local target = args[2]
        if not target or target == '' then
            -- NOTE (v1.5.2): //stats hide with no argument now lists the
            -- hidden sections instead of hiding the panel — the panel
            -- is hidden with //stats (toggle).
            sp_print_hidden()
            sp_chat('usage: //stats hide <section>  (hide the panel: //stats)')
        else
            sp_hide_section(table.concat(args, ' ', 2))
        end
    elseif cmd == 'hidden' then
        sp_print_hidden()
    elseif cmd == 'refresh' then
        sp_last_sig = nil
        sp_refresh_if_needed(true)
        sp_chat('refreshed')
    elseif cmd == 'reparse' then
        -- Force a full re-parse of every bag (slow, seconds). Only needed
        -- if the item cache goes stale, e.g. after re-augmenting a piece.
        if _gi and _gi.reparse then
            sp_chat('re-parsing inventory (this takes a few seconds)…')
            pcall(_gi.reparse)
            sp_last_sig = nil
            sp_refresh_if_needed(true)
            sp_chat('item cache rebuilt')
        end
    elseif cmd == 'rank' then
        local r = tonumber(args[2])
        if r and r >= 1 and r <= 11 and gi_settings and gi_settings.player then
            gi_settings.player.rank = math.floor(r)
            sp_last_sig = nil
            sp_refresh_if_needed(true)
            sp_chat('Unity rank set to ' .. tostring(math.floor(r))
                .. ' (1 = max; Unity gear re-scaled)')
        else
            sp_chat('usage: //stats rank <1-11>  (1 = max Unity rank)')
        end
    elseif cmd == 'skin' then
        local name = args[2]
        if not name or name == '' then
            sp_chat('current skin: ' .. (sp_skin.name or 'default')
                .. ' — available: ' .. table.concat(sp_skin_names, ', '))
        else
            -- Hot reload: re-read the file from disk so an edit takes
            -- effect immediately, without //lua r stats.
            local key = tostring(name):lower()
            local ok, err = sp_reload_skin_file(name)
            if ok then
                sp_apply_skin(name, false)
            elseif sp_skins[key] then
                sp_chat('skin file "' .. key .. '" failed to load ('
                    .. tostring(err)
                    .. ') — keeping the previous version')
                sp_apply_skin(name, false)
            else
                sp_chat('unknown skin "' .. tostring(name)
                    .. '" — available: '
                    .. table.concat(sp_skin_names, ', '))
            end
        end
    elseif cmd == 'skins' then
        -- Re-scan the folder so a brand-new skin file shows up
        -- without a reload.
        sp_load_skins()
        sp_chat('skins: ' .. table.concat(sp_skin_names, ', ')
            .. '  (current: ' .. (sp_skin.name or 'default')
            .. ') — switch with //stats skin <name>')
    elseif cmd == 'panel' then
        local sub = args[2] and tostring(args[2]):lower() or 'toggle'
        if sub == 'reset' then
            sp_side_reset()
            sp_side_render()
            sp_chat('side panel data reset')
        elseif sub == 'on' or sub == 'off' or sub == 'toggle' then
            if sub == 'toggle' then
                sp_settings.side_panel = not sp_settings.side_panel
            else
                sp_settings.side_panel = (sub == 'on')
            end
            pcall(config.save, sp_settings)
            sp_side_render()
            sp_chat('side panel ' .. (sp_settings.side_panel and 'on' or 'off'))
        else
            sp_chat('usage: //stats panel on|off|toggle|reset')
        end
    elseif cmd == 'reset' then
        sp_side_reset()
        sp_side_render()
        sp_chat('side panel data reset')
    elseif cmd == 'debug' then
        if not S then
            sp_chat('no snapshot yet (not logged in or engine not ready)')
            return
        end
        sp_chat(string.format(
            'DA=%s TA=%s QA=%s Crit=%s STP=%s FC=%s | haste %.1f/%.1f/%.1f total %.1f | TP/hit %s',
            tostring(S['double attack']), tostring(S['triple attack']),
            tostring(S['quadruple attack']), tostring(S['critical hit rate']),
            tostring(S['store tp']), tostring(S['fast cast']),
            S['gear haste'], S['magic haste'], S['ja haste'],
            S['total haste'], tostring(S['tp per hit'])))
    elseif cmd == 'update' then
        updater.command({args[2], args[3]})
    elseif cmd == 'help' then
        sp_help()
    else
        sp_chat('unknown command: ' .. cmd)
        sp_help()
    end
end)

-- ── Init ───────────────────────────────────────────────────────────────────
sp_load_skins()
sp_apply_skin(sp_settings.skin or 'default', true)
-- (sp_apply_skin already drew the loading line; no second apply here.)
sp_show_panel(sp_settings.visible)
sp_chat('loaded. ' .. (_gi and 'Engine ready.' or 'ENGINE FAILED TO LOAD — see above.')
    .. ' Skin: ' .. (sp_skin.name or 'default')
    .. '. //stats help for commands. Unload GearInfo while using this'
    .. ' (//lua unload GearInfo).')
updater.init{repo = 'stats', version = _addon.version, reload_name = 'stats', prefix = 'Stats'}
