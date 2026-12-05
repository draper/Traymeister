# Traymeister 0.1.1

Traymeister gathers addon minimap buttons into one compact tray for WoW Forever (Interface 16001).
A small button on the minimap edge opens and closes the tray. Escape closes it too.
Left-drag the button, or right-click it and click again, to move it around the ring.

Collects: LibDBIcon10_* buttons, plus other named Button frames on Minimap or MinimapBackdrop
that have a click handler and a normal size. Never collects Blizzard minimap frames, map pins
(Questie, HereBeDragons, GatherMate), Questmeister nav dots, or unnamed frames.
The exclusion list lives in TraymeisterDB.exclude.

Passes run 3, 9 and 20 seconds after entering the world, plus when LibDBIcon announces a new icon.
C_Timer only, no OnUpdate. Writes only to chat.

`/buttontray` still works as a quiet alias. On first load, settings from the earlier ButtonTray name are copied into TraymeisterDB when they are present.

Commands: /traymeister on | off | list | skip <name> | keep <name> | take <name> | cols <2-10> | rescan | reset
- off puts every button back on its original parent and points.
- skip and keep leave a button on the ring; take puts it back in the tray.
