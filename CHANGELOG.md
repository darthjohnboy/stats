# Changelog

## 1.6.2
- Side panel follows the active skin (font, size, padding, background/border, palette) and buff rows draw status icons plus a real uptime bar (track/fill prims) instead of the '#' text bar. Icons: `icons/status/<id>.png|.bmp`, XivParty buffIcons, OmniWatch status cache, or DAT extraction via optional icon_extractor; missing icon/images library falls back to the text '#' bar.

## 1.6.1
- Fix side panel `sp_side_sample` nil spam: forward-declare side-panel locals before the prerender/unload handlers that call them.

## 1.6.0
- Side panel: buff uptime + weaponskill landed/crit/avg breakdown, `//stats panel on|off|reset`, persisted toggle/position.
