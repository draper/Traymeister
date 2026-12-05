# Traymeister 0.1.5

Traymeister gathers addon minimap buttons into one compact tray for WoW Forever (Interface 16001).
A small button on the minimap edge opens and closes the tray. Escape closes it too.
Left-drag the button, or right-click it and click again, to move it around the ring.

Collects: LibDBIcon10_* buttons, plus other named Button frames on Minimap or MinimapBackdrop
that have a click handler and a normal size. Never collects Blizzard minimap frames, map pins
(Questie, HereBeDragons, GatherMate), Questmeister nav dots, or unnamed frames.
The exclusion list lives in TraymeisterDB.exclude.

Passes run 3, 9 and 20 seconds after entering the world, plus when LibDBIcon announces a new icon.
C_Timer only, no OnUpdate. Writes only to chat.

While in the tray a button stays opaque, shown and above the tray panel; LibDBIcon mouse-over fade is stopped,
and a button that its own addon setting hides (LibDBIcon hide = true) stays hidden. Collected buttons keep the
tray's strata and a level above the tray. Fixed strata and level flags are cleared, the layer is applied, then the flags are locked so a library cannot move them. The tray only lays out
buttons that are shown, so there are no gaps. `/traymeister debug` lists every candidate with parent, shown,
alpha, size and the reason it was or was not collected.

A silent debug snapshot is written to TraymeisterDB.debugLog about 25 s after login and again after the 30 s collection pass. Each run replaces the table (it never appends) and keeps at most 200 lines. Collected buttons are listed first. Map pins and nav dots are left out, with only a count line for them. `/traymeister debug` still prints to chat as well.

`/buttontray` still works as a quiet alias. On first load, settings from the earlier ButtonTray name are copied into TraymeisterDB when they are present.

Commands: /traymeister on | off | list | skip <name> | keep <name> | take <name> | cols <2-10> | rescan | debug | reset
- off puts every button back on its original parent and points.
- skip and keep leave a button on the ring; take puts it back in the tray.
