#!/usr/bin/env python3
"""Repository precheck for Traymeister releases.

Run from the repository root:  python3 tools/precheck.py
Checks the toc, the files that ship, the player readme and the changelog.
Exit code 1 when any check fails.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ADDON = os.path.join(ROOT, "Traymeister")
TOC = os.path.join(ADDON, "Traymeister.toc")

problems = []
passed = 0


def check(cond, message):
    global passed
    if cond:
        passed += 1
    else:
        problems.append(message)
        print("FAIL " + message)


def read(path):
    with open(path, encoding="utf-8", errors="replace") as handle:
        return handle.read()


def toc_fields(text):
    fields = {}
    for line in text.splitlines():
        match = re.match(r"^##\s*([\w-]+):\s*(.*?)\s*$", line)
        if match:
            fields[match.group(1)] = match.group(2)
    return fields


def toc_files(text):
    out = []
    for line in text.splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            out.append(line.replace("\\", "/"))
    return out


# Names that must never ship. Written in pieces so this file does not trip its own scan.
THIRD_PARTY = [
    "quest" + "ie", "rested" + "xp", "joa" + "na", "shortest ?path ?forever", "open" + "map",
    "wow" + "head", "zy" + "gor", "tom" + "tom",
]
INTERNAL = [
    "grok" + "bot", "companion " + "addon", "debug" + "meister", "layout" + "meister",
    "addon" + "inspector", "addon " + "inspector", "dex" + "ter", "mall" + "ory", "mol" + "ly", "rob" + "in",
    "cla" + "ude", "anthro" + "pic", "open" + "ai", "chat" + "gpt", "cop" + "ilot", "cur" + "sor" + r"\.(com|sh)",
]
AI_WORDS = [r"\bAI\b", r"artificial intelligence", r"\bassistants?\b", r"\bchatbots?\b", r"\bLLM\b", r"\bbots?\b"]
# Ed's copy rule: this three-letter sequence never appears in shipped text (the key-assignment xml is the only exception).
FORBIDDEN_SEQ = "i" + "nd"

# --- toc ---------------------------------------------------------------------------------
toc_text = read(TOC)
fields = toc_fields(toc_text)
check(fields.get("Interface") == "16001, 16002", "toc Interface is 16001, 16002")
check(fields.get("Title") == "Traymeister", "toc Title is Traymeister")
check(fields.get("Author") == "Ed Draper", "toc Author is Ed Draper")
check(re.fullmatch(r"\d+(?:\.\d+)+", fields.get("Version", "")) is not None, "toc Version is a dotted number")
lua_main = read(os.path.join(ADDON, "Traymeister.lua"))
lua_ver = re.search(r'^local VERSION = "([^"]+)"', lua_main, re.M)
check(lua_ver is not None and lua_ver.group(1) == fields.get("Version"), "VERSION in Traymeister.lua matches the toc Version")
check(fields.get("SavedVariables") == "TraymeisterDB", "toc SavedVariables is TraymeisterDB")
for banned in ("OptionalDeps", "Dependencies", "RequiredDeps", "LoadOnDemand"):
    check(banned not in fields, "toc has no " + banned + " line")
check(len(fields.get("Notes", "")) > 20, "toc has a Notes line")

listed = toc_files(toc_text)
missing = [name for name in listed if not os.path.isfile(os.path.join(ADDON, name))]
check(not missing, "every file in the toc exists" + (": " + ", ".join(missing[:5]) if missing else ""))
check(len(listed) == len(set(listed)), "no file is listed twice in the toc")

shipped = []
for folder, _dirs, names in os.walk(ADDON):
    for name in names:
        rel = os.path.relpath(os.path.join(folder, name), ADDON).replace(os.sep, "/")
        shipped.append(rel)
shipped.sort()
lua_unlisted = [rel for rel in shipped if rel.endswith(".lua") and rel not in listed]
check(not lua_unlisted, "every Lua file under Traymeister/ is loaded by the toc" + (": " + ", ".join(lua_unlisted[:5]) if lua_unlisted else ""))
check("README-public.md" in shipped, "README-public.md is present")
media = [rel for rel in shipped if rel.startswith("media/") and rel.endswith(".tga")]
check(len(media) >= 10, "the media textures are present")

# --- shipped file hygiene ----------------------------------------------------------------
dev_files = [rel for rel in shipped if ".bak" in rel.lower() or rel.lower().endswith(".zip")
             or "__pycache__" in rel or rel.startswith(".")]
check(not dev_files, "no backups, archives or cache files under Traymeister/")

text_ext = (".lua", ".toc", ".xml", ".md", ".txt")
third = re.compile("|".join(THIRD_PARTY), re.I)
internal = re.compile("|".join(INTERNAL), re.I)
ai_words = re.compile("|".join(AI_WORDS), 0)
hits = []
seq_hits = []
for rel in shipped:
    if not rel.endswith(text_ext) or rel == "README.md":
        continue
    for number, line in enumerate(read(os.path.join(ADDON, rel)).splitlines(), 1):
        if third.search(line) or internal.search(line) or ai_words.search(line):
            hits.append("%s:%d" % (rel, number))
        if not rel.endswith(".xml") and FORBIDDEN_SEQ in line.lower():
            seq_hits.append("%s:%d" % (rel, number))
check(not hits, "no third-party, internal or AI wording in shipped files" + (": " + ", ".join(hits[:8]) if hits else ""))
check(not seq_hits, "no forbidden letter sequence in shipped text" + (": " + ", ".join(seq_hits[:8]) if seq_hits else ""))

# The repository docs and tools are public too: no internal names there either.
public_hits = []
for rel in ["README.md", "CHANGELOG.md", "RELEASE.md"] + sorted(
        os.path.join("tools", n) for n in os.listdir(os.path.join(ROOT, "tools"))
        if n.endswith((".lua", ".py")) and n != "precheck.py"):
    path = os.path.join(ROOT, rel) if not rel.startswith("README.md") else os.path.join(ADDON, "README.md")
    if not os.path.isfile(path):
        continue
    for number, line in enumerate(read(path).splitlines(), 1):
        if third.search(line) or internal.search(line):
            public_hits.append("%s:%d" % (rel, number))
check(not public_hits, "no third-party or internal names in repository docs and tools" + (": " + ", ".join(public_hits[:8]) if public_hits else ""))

# --- player readme -----------------------------------------------------------------------
readme = read(os.path.join(ADDON, "README-public.md"))
check("<" not in readme and ">" not in readme, "README-public.md has no angle brackets (the CurseForge page shows them as text)")
check("Ed Draper" in readme, "README-public.md credits Ed Draper")

# --- changelog ---------------------------------------------------------------------------
version = fields.get("Version", "")
changelog = read(os.path.join(ROOT, "CHANGELOG.md"))
section = re.search(r"^## Traymeister " + re.escape(version) + r"\s*$(.*?)(?=^## Traymeister |\Z)", changelog, re.M | re.S)
check(section is not None, "CHANGELOG.md has a section for version " + version)
check(section is not None and len(section.group(1).strip()) > 50, "the changelog section for " + version + " is not empty")
check("<" not in changelog and ">" not in changelog, "CHANGELOG.md has no angle brackets or raw html")
lines = changelog.splitlines()
divider_ok = all(i == 0 or lines[i - 1].strip() == "" for i, l in enumerate(lines) if re.fullmatch(r"-{3,}|={3,}", l.strip()))
check(divider_ok, "CHANGELOG.md has no divider line directly under text")
check(not (third.search(changelog) or internal.search(changelog) or ai_words.search(changelog)), "CHANGELOG.md has no third-party, internal or AI wording")
check(FORBIDDEN_SEQ not in changelog.lower(), "CHANGELOG.md has no forbidden letter sequence")

print("precheck: %d passed, %d failed" % (passed, len(problems)))
sys.exit(1 if problems else 0)
