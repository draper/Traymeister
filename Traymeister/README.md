# Traymeister 0.2.5

Traymeister gathers addon minimap buttons into one compact tray for WoW Forever (Interface 16001 and 16002).
A small button on the minimap edge opens and closes the tray. Escape closes it too.
Left-drag the button, or right-click it and click again, to move it around the ring.

Collects: LibDBIcon10_* buttons, plus other named Button frames on Minimap or MinimapBackdrop
that have a click handler and a normal size. Never collects Blizzard minimap frames, map pins
from other addons, Questmeister nav dots, or unnamed frames.
The exclusion list lives in TraymeisterDB.exclude.

Passes run 3, 9 and 20 seconds after entering the world, plus when LibDBIcon announces a new icon.
C_Timer only, no OnUpdate. Writes only to chat.

While in the tray a button stays opaque, shown and above the tray panel; LibDBIcon mouse-over fade is stopped,
and a button that its own addon setting hides (LibDBIcon hide = true) stays hidden. Collected buttons keep the
tray's strata and a level above the tray. Fixed strata and level flags are cleared, the layer is applied, then the flags are locked so a library cannot move them. The tray only lays out
buttons that are shown, so there are no gaps. `/traymeister debug` lists every candidate with parent, shown,
alpha, size and the reason it was or was not collected.

A silent debug snapshot is written to TraymeisterDB.debugLog about 25 s after login and again after the 30 s collection pass. Each run replaces the table (it never appends) and keeps at most 200 lines. Collected buttons are listed first. Map pins and nav dots are left out, with only a count line for them. `/traymeister debug` still prints to chat as well.

## 0.2.5 (Dec 2026): WoW Forever 1.60.2

The toc lists Interface 16001 and 16002, so the addon stays current on WoW Forever 1.60.1 and 1.60.2. CurseForge uploads are tagged for both game versions.

## 0.2.4 (Dec 2026): tray order by shown name

Slots are ordered A-Z by the shown name (the frame name without the LibDBIcon10_ prefix and the MinimapButton suffix, colour codes removed), ignoring case. Names that match are ordered by frame name, so the order is always the same. There is no manual order or pin: Alt-click hides a slot, and hidden slots follow the shown ones in the same A-Z order. `/traymeister list` and `/traymeister debug` use the same order, and the slot numbers in debug match the tray.

## 0.2.3 (Dec 2026): first public release

No behavior change for players. Map note buttons from other addons (a name ending in Frame and a number) are now recognised as pins by a general name rule instead of a per-addon name. Shipped files and the repository docs were cleaned up for the public release.

## 0.2.2 (Dec 10 2026): placement hooks for layout addons

`TraymeisterAddon.SetPlacement(spec)` places the tray from a layout addon (point, relKey, relPoint,
x, y, scale, strata); while a spec is set, opening the tray keeps that spot instead of moving it
beside the minimap. `SetPlacement(nil)` goes back to the default spot.
`TraymeisterAddon.SetToggleAngle(deg)` moves the minimap toggle for the session without changing
the saved angle. `TraymeisterAddon.GetFrame("tray" | "trayToggle")` returns the frames.
With no layout addon, the tray and toggle behave exactly as in 0.2.1.

## Fix in 0.2.1 (Dec 6 2026)

The anchored-button scan walked every child of UIParent and called `GetPoint` on it, including Blizzard's ping pin (`PingPin`), which is a restricted frame. Measuring one throws "Can't measure restricted regions", and the error reached the error handler. The scan now looks at the name and type first and measures only a named Button that is a LibDBIcon button or is named like a minimap button. It skips forbidden frames (`IsForbidden`) and names starting with `Ping` or `NamePlate`, wraps every measurement of a frame Traymeister did not create in `pcall`, and never asks a frame again after it refused once. Side effect: frames of UIParent that are not minimap-button candidates no longer show up in `/traymeister debug` with a reason. Test: `tools/test_traymeister_restricted.lua`.

## Tray UI (0.2.0)

The approved design: the Neon frame with a grid pane. One steel-ring edge button with the Peeking Rings glyph sits on the minimap ring (lower left by default, drag it around the ring). Hover shows a soft cyan glow; while the tray is open the glyph brightens and a faint cyan inner ring shows. Click toggles the tray.

- Slots are the addon buttons themselves at their native 31 px, never re-ringed or recoloured. 4 px gap, 8 px pad, 22 px footer, 5 columns by default (`/traymeister cols 2-10`). The tray opens 10 px from the minimap ring, top-aligned with it, on the side away from the screen edge, and grows downward.
- Frame: an additive 9-slice glow (`media/neon-glow.tga`), a pre-punched dark-glass fill with a see-through grid and a 16% scrim (`media/fill.tga`, 9-sliced so the hole follows the column and row count), and the rim (`media/neon-rim.tga`). Only texture alpha; nothing on the tray is SetAlpha'd.
- Footer: the count on the left (`13 · 2 hidden` when some are hidden), the eye on the right.
- Click a slot to use the addon. Alt-click hides it from the tray (saved in `TraymeisterDB.hidden`). Right-click opens a small menu: Hide from tray, Keep on minimap (the same as `/traymeister keep`).
- The eye turns on hide mode: hidden slots show at the end, dimmed to 42% with a dashed steel ring. Click one to restore it.
- Escape, or a click anywhere outside the tray, closes it (a full-screen mouse catcher, no OnUpdate).

Textures are generated by `tools/traymeister_media.py` (uncompressed 32-bit TGA, bottom-left origin, power-of-two sizes).

`/buttontray` still works as a quiet alias. On first load, settings from the earlier ButtonTray name are copied into TraymeisterDB when they are present.

Commands: /traymeister on | off | list | skip <name> | keep <name> | take <name> | cols <2-10> | rescan | debug | reset
- off puts every button back on its original parent and points.
- skip and keep leave a button on the ring; take puts it back in the tray.
