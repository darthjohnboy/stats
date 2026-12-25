# Changelog

## 1.7.1
- Auto-updater fix: daily-check throttle timestamp never loaded (parser missed the underscore in `last_check`), so every load did a blocking update check. Failed checks no longer claim the day, unknown `//stats update` options error instead of updating, failed installs roll back.

## 1.7.0
- Side panel DPS row: actual melee + weaponskill DPS over combat time vs a projected estimate from TP/swing, weapon delay, haste/Dual Wield, multi-attack, hit rate, and observed average melee hit / WS damage. Projection labeled as an estimate (assumes full uptime, WS at 1000 TP); melee-only until first WS lands. Reset clears DPS with the rest of the session.
- README trimmed to user-facing info.

## 1.6.4
- Side panel buff-name column no longer overlaps long names (Counterstance, Perfect Counter, Corsair's Roll, Emporox's Gift): the column is now measured from the actual row text prims' extents every render, with a font-aware analytic floor, and the width cap is raised from 110px to 150px. The old throwaway measurement prim under-read rendered widths by ~30% (font/size not yet applied when read) and cached the bad value.

## 1.6.3
- Side panel columns realigned: buff name and % are pixel-positioned text prims, name column sized to the widest displayed buff, bar tight after the names and % immediately after the bar, panel width fitted to the columns. Fixes the bar/% columns drifting far right in proportional skin fonts (space-padding estimate).

## 1.6.2
- Side panel follows the active skin (font, size, padding, background/border, palette) and buff rows draw status icons plus a real uptime bar (track/fill prims) instead of the '#' text bar. Icons: `icons/status/<id>.png|.bmp`, XivParty buffIcons, OmniWatch status cache, or DAT extraction via optional icon_extractor; missing icon/images library falls back to the text '#' bar.

## 1.6.1
- Fix side panel `sp_side_sample` nil spam: forward-declare side-panel locals before the prerender/unload handlers that call them.

## 1.6.0
- Side panel: buff uptime + weaponskill landed/crit/avg breakdown, `//stats panel on|off|reset`, persisted toggle/position.
