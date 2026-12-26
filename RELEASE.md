# Releasing Traymeister

A push to main reads "## Version" in Traymeister/Traymeister.toc. When tag v[version] does not exist yet, the Release workflow checks the repo, runs the Python and Lua tests, builds and validates the zip, creates the tag and the GitHub release, and uploads the zip to CurseForge (WoW Forever 1.60.1 and 1.60.2). When the tag already exists the run ends green and does nothing.

## One-time setup (needs the owner)

1. Create the Traymeister project on CurseForge (World of Warcraft, Addons, WoW Forever only) and copy its numeric Project ID.
2. Put that number in CURSEFORGE_PROJECT in tools/release_tools.py (it is empty on purpose, and the upload step refuses to run while it is empty).
3. Add the repository secret CURSEFORGE_TOKEN (the author upload token, sent as X-Api-Token) under Settings, Secrets and variables, Actions.
4. Optional: add a line "## X-Curse-Project-ID: [the number]" to Traymeister/Traymeister.toc.

## Each release

1. Bump "## Version" in the toc and VERSION at the top of Traymeister/Traymeister.lua (the precheck fails when they differ).
2. Add a "## Traymeister [version]" section to CHANGELOG.md. Use square brackets, never angle brackets.
3. Run python3 tools/precheck.py, python3 tools/test_release_tools.py, and each tools/test_*.lua with lua5.1 [repo path].
4. Merge to main. The workflow does the rest. To rebuild or re-upload by hand, use Actions, Release, Run workflow.

Local zip check: python3 tools/release_tools.py zip [version] builds Traymeister-[version].zip (only Traymeister/, no tools, no developer README).
