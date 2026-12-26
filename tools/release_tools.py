#!/usr/bin/env python3
"""Release helpers used by .github/workflows/release.yml (they also run locally).

  release_tools.py version <event> <tag-input>   toc version, tag name, whether the tag exists, whether to release
  release_tools.py changelog <version> <out>     write the changelog section for a version
  release_tools.py zip <version>                 build and validate Traymeister-<version>.zip
  release_tools.py cf-project                    fail unless CURSEFORGE_PROJECT holds the numeric project id
  release_tools.py cf-game-version               look up the WoW Forever game version ids named by the toc (needs CURSEFORGE_TOKEN)
  release_tools.py cf-metadata <version> <game-version-ids> <changelog-file> <release-type> <out>
  release_tools.py cf-check <response-file>      fail unless the upload response holds a file id
"""
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import urllib.error
import urllib.request
import zipfile

TOC = pathlib.Path("Traymeister/Traymeister.toc")
CURSEFORGE_PROJECT = "1890922"
FOREVER_TYPE_ID = 88568
RETAIL_TYPE_ID = 517
# Interface number -> (CurseForge game version name, expected Forever game version id).
FOREVER_GAME_VERSIONS = {
    16001: ("1.60.1", 17053),
    16002: ("1.60.2", 17629),
}
# Kept so older notes that mention the 1.60.1 constants still match this file.
EXPECTED_VERSION_ID = 17053
GAME_VERSION_NAME = "1.60.1"
API = "https://wow.curseforge.com/api"


def die(message):
    print("ERROR: " + message)
    sys.exit(1)


def toc_text():
    return TOC.read_text(encoding="utf-8")


def toc_version():
    match = re.search(r"^## Version:[ \t]*(\S+)", toc_text(), re.M)
    if not match:
        die("Traymeister/Traymeister.toc has no ## Version line.")
    version = match.group(1)
    if not re.fullmatch(r"\d+(?:\.\d+)+", version):
        die("## Version %r is not a dotted number." % version)
    return version


def toc_interfaces(text=None):
    """Return the Interface numbers from a toc, in the order they are listed."""
    source = toc_text() if text is None else text
    match = re.search(r"^## Interface:[ \t]*(.+)$", source, re.M)
    if not match:
        die("The toc has no ## Interface line.")
    raw = match.group(1).strip()
    parts = [part.strip() for part in raw.split(",")]
    if not parts or any(part == "" for part in parts):
        die("The toc ## Interface line is empty or has an empty entry.")
    interfaces = []
    for part in parts:
        if not re.fullmatch(r"\d+", part):
            die("Interface value %r is not a number." % part)
        interfaces.append(int(part))
    if len(interfaces) != len(set(interfaces)):
        die("The toc ## Interface line lists the same number twice.")
    return interfaces


def interface_game_name(iface):
    return "%d.%d.%d" % (iface // 10000, (iface // 100) % 100, iface % 100)


def parse_game_version_ids(raw):
    """Accept one id or a comma-separated list. Empty pieces are refused."""
    text = "" if raw is None else str(raw).strip()
    if not text:
        die("No CurseForge game version id was given.")
    parts = [part.strip() for part in text.split(",")]
    if any(part == "" for part in parts):
        die("Game version id list %r has an empty entry." % raw)
    ids = []
    for part in parts:
        if not re.fullmatch(r"\d+", part):
            die("Game version id %r is not a number." % part)
        value = int(part)
        if value <= 0:
            die("Game version id %r is not a positive number." % part)
        ids.append(value)
    if len(ids) != len(set(ids)):
        die("Game version id list %r repeats an id." % raw)
    return ids


def game_version_rows(data):
    rows = data if isinstance(data, list) else next((data[k] for k in ("data", "gameVersions", "versions") if isinstance(data.get(k), list)), None)
    if rows is None:
        die("The game version list was not a list.")
    return rows


def forever_id_for_name(rows, name):
    matches = []
    for row in rows:
        if str(row.get("name") or "") == name:
            matches.append((as_int(row.get("id")), as_int(row.get("gameVersionTypeID", row.get("gameVersionTypeId")))))
    print("Rows named %s: %s" % (name, matches))
    forever = [vid for vid, type_id in matches if type_id == FOREVER_TYPE_ID and vid]
    if not forever and any(type_id == RETAIL_TYPE_ID for _vid, type_id in matches):
        die("Only Retail rows matched %s. Refusing to upload." % name)
    if len(forever) != 1:
        die("Need exactly one Forever row (type %d) named %s, saw %d." % (FOREVER_TYPE_ID, name, len(forever)))
    return forever[0]


def resolve_forever_game_versions(interfaces, rows):
    """Map toc Interface numbers to Forever CurseForge ids, checking the known ids."""
    resolved = []
    for iface in interfaces:
        name = interface_game_name(iface)
        if name == "12.2.0":
            die("Refusing Retail game version 12.2.0. Nothing was sent.")
        expected = FOREVER_GAME_VERSIONS.get(iface)
        if expected is None:
            die("Interface %s maps to game version %s, which this workflow does not upload." % (iface, name))
        expected_name, expected_id = expected
        if name != expected_name:
            die("Interface %s maps to game version %s, but the known Forever name is %s." % (iface, name, expected_name))
        found_id = forever_id_for_name(rows, name)
        if found_id != expected_id:
            die("Game version %s now has id %s, not the expected %d. Check the id before uploading." % (name, found_id, expected_id))
        resolved.append(found_id)
    if not resolved:
        die("The toc named no Forever game versions.")
    return resolved


def tag_exists(tag):
    result = subprocess.run(["git", "rev-parse", "-q", "--verify", "refs/tags/%s^{}" % tag],
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return result.returncode == 0


def emit(pairs):
    path = os.environ.get("GITHUB_OUTPUT")
    for key, value in pairs:
        line = "%s=%s" % (key, value)
        print(line)
        if path:
            with open(path, "a", encoding="utf-8") as handle:
                handle.write(line + "\n")


def cmd_version(event, tag_input):
    version = toc_version()
    tag = "v" + version
    tag_input = (tag_input or "").strip()
    if tag_input and tag_input != tag:
        die("Version mismatch. Tag %s means version %s, but the toc says %s." % (tag_input, tag_input.lstrip("v"), version))
    exists = tag_exists(tag)
    if event == "push":
        release = "false" if exists else "true"
        print("Tag %s %s." % (tag, "already exists, nothing to release" if exists else "is new, releasing"))
    else:
        release = "true"
    emit([("version", version), ("tag", tag), ("tag_exists", "true" if exists else "false"), ("release", release)])


def cmd_changelog(version, out):
    text = pathlib.Path("CHANGELOG.md").read_text(encoding="utf-8")
    match = re.search(r"^## Traymeister " + re.escape(version) + r"\s*$(.*?)(?=^## Traymeister |\Z)", text, re.M | re.S)
    if not match or not match.group(1).strip():
        die("CHANGELOG.md has no section titled '## Traymeister %s'." % version)
    body = "## Traymeister %s\n%s\n" % (version, match.group(1).rstrip())
    if "<" in body or ">" in body:
        die("The changelog section holds angle brackets. CurseForge shows them as text. Use square brackets.")
    pathlib.Path(out).write_text(body, encoding="utf-8")
    print("Changelog section for %s written to %s (%d characters)." % (version, out, len(body)))


def cmd_zip(version):
    root = pathlib.Path("Traymeister")
    stage = pathlib.Path(os.environ.get("RUNNER_TEMP", "/tmp")) / ("traymeister-stage-" + version)
    if stage.exists():
        shutil.rmtree(stage)
    packed = []
    for src in sorted(root.rglob("*")):
        if not src.is_file():
            continue
        rel = src.relative_to(root)
        rel_s = rel.as_posix()
        parts = [part.lower() for part in rel.parts]
        if ".bak" in rel_s.lower() or rel_s.lower().endswith(".zip"):
            continue
        if "cache" in parts or ".cache" in parts or "__pycache__" in parts or "tools" in parts:
            continue
        if rel.name == "README.md" or rel.name.startswith("."):
            continue
        target = stage / "Traymeister" / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, target)
        packed.append(rel_s)
    if not packed:
        die("No addon files were packed.")
    zip_path = pathlib.Path("Traymeister-%s.zip" % version)
    if zip_path.exists():
        zip_path.unlink()
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for path in sorted((stage / "Traymeister").rglob("*")):
            if path.is_file():
                archive.write(path, path.relative_to(stage).as_posix())
    with zipfile.ZipFile(zip_path) as archive:
        names = [info.filename for info in archive.infolist() if not info.is_dir()]
    problems = []
    xml_names = []
    for name in names:
        low = name.lower()
        if "\\" in name or name.startswith("/") or ".." in name.split("/"):
            problems.append("bad path " + name)
        if not name.startswith("Traymeister/"):
            problems.append("outside top folder " + name)
        if ".bak" in low or low.endswith(".zip"):
            problems.append("backup or nested zip " + name)
        parts = low.split("/")
        if "tools" in parts or "cache" in parts or ".cache" in parts:
            problems.append("dev path " + name)
        if name == "Traymeister/README.md":
            problems.append("developer readme was packed")
        if name.endswith(".xml"):
            xml_names.append(name)
    if "Traymeister/Traymeister.toc" not in names:
        problems.append("toc missing")
    if "Traymeister/README-public.md" not in names:
        problems.append("player readme missing")
    if "Traymeister/Traymeister.lua" not in names:
        problems.append("main Lua file missing")
    if not any(n.startswith("Traymeister/media/") and n.endswith(".tga") for n in names):
        problems.append("media textures missing")
    if xml_names:
        problems.append("unexpected xml " + ", ".join(xml_names))
    if problems:
        print("Zip check failed:")
        for item in problems:
            print("  " + item)
        sys.exit(1)
    print("Zip %s: %d files, %d bytes" % (zip_path, len(names), zip_path.stat().st_size))
    for name in sorted(names):
        print("  " + name)
    emit([("path", str(zip_path))])


def cf_request(path):
    token = os.environ.get("CURSEFORGE_TOKEN", "")
    if not token:
        die("Repository secret CURSEFORGE_TOKEN is empty. Add the author upload token (sent as X-Api-Token). Nothing was sent.")
    req = urllib.request.Request(API + path, headers={"X-Api-Token": token, "Accept": "application/json",
                                                      "User-Agent": "Traymeister-release"})
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        die("CurseForge %s answered HTTP %s. %s" % (path, exc.code, exc.read().decode("utf-8", "replace")[:300]))
    except urllib.error.URLError as exc:
        die("CurseForge %s failed: %s" % (path, exc))


def as_int(value):
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def cmd_cf_game_version():
    interfaces = toc_interfaces()
    data = cf_request("/game/versions")
    ids = resolve_forever_game_versions(interfaces, game_version_rows(data))
    joined = ",".join(str(vid) for vid in ids)
    emit([("game_version_id", joined), ("game_version_ids", joined)])


def cmd_cf_project():
    if not re.fullmatch(r"\d+", CURSEFORGE_PROJECT):
        die("CURSEFORGE_PROJECT in tools/release_tools.py is empty. Create the Traymeister project on CurseForge and put its numeric Project ID there. Nothing was sent.")
    emit([("project_id", CURSEFORGE_PROJECT)])


def cmd_cf_metadata(version, game_version_id, changelog_file, release_type, out):
    if release_type not in ("release", "beta", "alpha"):
        die("releaseType must be release, beta or alpha, not %r." % release_type)
    ids = parse_game_version_ids(game_version_id)
    meta = {
        "changelog": pathlib.Path(changelog_file).read_text(encoding="utf-8"),
        "changelogType": "markdown",
        "displayName": "Traymeister %s" % version,
        "releaseType": release_type,
        "gameVersions": ids,
    }
    pathlib.Path(out).write_text(json.dumps(meta), encoding="utf-8")
    print("CurseForge metadata: displayName=%s releaseType=%s gameVersions=%s changelogType=markdown (%d changelog characters)"
          % (meta["displayName"], release_type, meta["gameVersions"], len(meta["changelog"])))


def cmd_cf_check(response_file):
    raw = pathlib.Path(response_file).read_text(encoding="utf-8", errors="replace")
    try:
        data = json.loads(raw)
    except ValueError:
        die("The CurseForge response was not JSON: " + raw[:300])
    file_id = data.get("id") if isinstance(data, dict) else None
    if not file_id:
        die("The CurseForge response has no file id: " + raw[:300])
    print("CurseForge accepted the upload. File id %s." % file_id)
    emit([("curseforge_file_id", str(file_id))])


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        sys.exit(2)
    name, args = argv[1], argv[2:]
    table = {"version": cmd_version, "changelog": cmd_changelog, "zip": cmd_zip, "cf-game-version": cmd_cf_game_version, "cf-project": cmd_cf_project,
             "cf-metadata": cmd_cf_metadata, "cf-check": cmd_cf_check}
    if name not in table:
        print(__doc__)
        sys.exit(2)
    table[name](*args)


if __name__ == "__main__":
    main(sys.argv)
