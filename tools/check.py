#!/usr/bin/env python3
"""Mechanical repository checks. Stdlib only. Run from anywhere:

    python3 tools/check.py                 all checks
    python3 tools/check.py --only taint    one check: agents | toc | layers | size | tests | decisions | taint | skills

Exits non-zero if any ERROR is found. WARNINGs are printed but don't fail.

agents  Agent files are written once, for every coding agent, and Claude Code reaches them through
        symlinks: CLAUDE.md to AGENTS.md, and .claude/skills/<name> to .agents/skills/<name> for every
        skill, with nothing else in .claude/skills.

toc     The TOC is the addon's manifest: every listed file exists, every *.lua under src/ is
        listed (a file missing from the TOC silently never loads), and the
        Interface and Version fields are present. Addon code lives in src/, none of it at the root.

layers  Files share code through the namespace, ns. What a folder of src/ adds to it may be used by the
        folder itself and by the layers above: core, ui, settings, features. What a feature adds is its own.

size    A warning for a file of src/ with more than 500 lines of code, comments and blank lines left out.

tests   Each feature in src/features/ has a spec in tests/features/<Name>/, no folder there is left
        without its feature, and a feature's tests use no other feature's helpers.

decisions  Each decision D<n> is recorded once, in docs/ARCHITECTURE.md or a DESIGN.md in src/, and every D<n>
        mentioned in the docs, the code or the agent files is one of them.

taint   The taint contract, as far as text can check it (the simulated client in tests/ enforces
        it at runtime). Over the addon's sources, outside comments:
          - SetScript on a Blizzard global, or on a local alias of one (use HookScript)
          - assigning a field on a Blizzard global or an alias, or inserting into one (never write
            Blizzard tables)
          - calling a Blizzard registry that stores into Blizzard's own tables
            (RegisterGameMenuEscHandler)
          - calling a Blizzard method that changes Edit Mode / raid layout state (hook it with
            hooksecurefunc instead of calling it)
          - CreateFrame parented to EditModeSystemSettingsDialog or MinimapCluster (they iterate
            their children)
          - SettingsPanel:Open / :OpenToCategory (use Settings.OpenToCategory, which opens it securely)
          - a global function or global assignment at file scope (everything is local or on ns)
        The dev recorder addon (dev/!TinyTweaksDev) is checked under the same rules.
        A line can opt out with a trailing comment:  -- taint-ok: <reason>

skills  Every .agents/skills/<name>/SKILL.md has frontmatter with name == directory name
        (^[a-z0-9-]+$, <= 64 chars), a non-empty description (+ when_to_use) <= 1536 chars,
        context == fork when present; unknown frontmatter keys warn. Every skill is named in
        AGENTS.md, so the index agents read can't drift from the skills that exist.
"""

import argparse
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOC = os.path.join(ROOT, "TinyTweaks.toc")
SKILLS_DIR = os.path.join(ROOT, ".agents", "skills")
CLAUDE_SKILLS_DIR = os.path.join(ROOT, ".claude", "skills")
DEV_TOC = os.path.join(ROOT, "dev", "!TinyTweaksDev", "!TinyTweaksDev.toc")

errors = []
warnings = []

def error(where, message):
    errors.append(f"ERROR {where}: {message}")

def warn(where, message):
    warnings.append(f"WARNING {where}: {message}")

def rel(path):
    return os.path.relpath(path, ROOT)

# Agent instructions ----------------------------------------------------------------------------

def read_instructions():
    path = os.path.join(ROOT, "AGENTS.md")
    if not os.path.isfile(path):
        return ""
    with open(path, encoding="utf-8") as f:
        return f.read()

def visible(directory):
    """The entries of a directory that aren't hidden; none when it doesn't exist."""
    if not os.path.isdir(directory):
        return []
    return [name for name in os.listdir(directory) if not name.startswith(".")]

def check_link(path, target):
    """path is a symlink with exactly this (relative) target, and the target exists."""
    if not os.path.islink(path) or os.readlink(path) != target:
        error(rel(path), f"must be a symlink to {target}")
    elif not os.path.exists(path):
        error(rel(path), f"links to {target}, which doesn't exist")

def check_agents():
    if not read_instructions():
        error("AGENTS.md", "missing or empty")
    check_link(os.path.join(ROOT, "CLAUDE.md"), "AGENTS.md")
    skills, links = set(visible(SKILLS_DIR)), set(visible(CLAUDE_SKILLS_DIR))
    for name in sorted(skills):
        check_link(os.path.join(CLAUDE_SKILLS_DIR, name), f"../../.agents/skills/{name}")
    for name in sorted(links - skills):
        error(f".claude/skills/{name}", "has no skill in .agents/skills; skills live there")

# TOC -----------------------------------------------------------------------------------------

def toc_files(toc=TOC):
    files, fields = [], {}
    with open(toc, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            m = re.match(r"^##\s*([^:]+):\s*(.*)$", line)
            if m:
                fields[m.group(1).strip()] = m.group(2).strip()
            elif not line.startswith("#"):
                files.append(line.replace("\\", "/"))
    return files, fields

def check_toc():
    if not os.path.exists(TOC):
        error("TinyTweaks.toc", "missing")
        return
    files, fields = toc_files()
    for key in ("Interface", "Title", "Version"):
        if not fields.get(key):
            error("TinyTweaks.toc", f"missing ## {key}")
    if fields.get("Interface") and not re.fullmatch(r"\d+(\s*,\s*\d+)*", fields["Interface"]):
        error("TinyTweaks.toc", f"Interface is not a number list: {fields['Interface']}")
    for f in files:
        if not os.path.isfile(os.path.join(ROOT, f)):
            error("TinyTweaks.toc", f"lists {f}, which doesn't exist")
    listed = set(files)
    for name in files:
        if not name.startswith("src/"):
            error("TinyTweaks.toc", f"lists {name}: addon code lives in src/")
    for name in visible(ROOT):
        if name.endswith(".lua"):
            error(name, "addon code lives in src/, not at the root")
    for directory, _, names in os.walk(os.path.join(ROOT, "src")):
        for name in sorted(names):
            path = rel(os.path.join(directory, name)).replace(os.sep, "/")
            if name.endswith(".lua") and path not in listed:
                error(path, "addon file is not listed in TinyTweaks.toc (it would never load)")
    if len(listed) != len(files):
        error("TinyTweaks.toc", "lists a file twice")

# Layers ----------------------------------------------------------------------------------------

LAYERS = ["core", "ui", "settings", "features"]
NS_DEFINITION = re.compile(r"\bfunction\s+ns[.:](\w+)|(?<![\w.])ns\.(\w+)\s*=(?!=)")


def check_layers():
    sources, owners = [], {}  # owners: name -> the folder that adds it to ns
    for file in toc_files()[0]:
        parts = file.split("/")
        if len(parts) < 3 or parts[1] not in LAYERS or not os.path.isfile(os.path.join(ROOT, file)):
            error(file, f"isn't in a folder of src/ for its layer: {', '.join(LAYERS)}")
            continue
        folder = "/".join(parts[1:-1])
        with open(os.path.join(ROOT, file), encoding="utf-8") as f:
            code = strip_comments_and_strings(f.read())
        sources.append((file, folder, LAYERS.index(parts[1]), code))
        for m in NS_DEFINITION.finditer(code):
            name = m.group(1) or m.group(2)
            if owners.setdefault(name, folder) != folder:
                error(file, f"adds ns.{name}, which {owners[name]} adds too")
    for file, folder, layer, code in sources:
        for number, line in enumerate(code.split("\n"), 1):
            for name in re.findall(r"(?<![\w.])ns[.:](\w+)", line):
                owner = owners.get(name)
                if owner is None:
                    error(f"{file}:{number}", f"uses ns.{name}, which no file adds")
                elif owner != folder and (owner.startswith("features/") or LAYERS.index(owner) >= layer):
                    error(f"{file}:{number}", f"uses ns.{name} of {owner}, which {folder} can't depend on")


# Size ------------------------------------------------------------------------------------------

MAX_CODE_LINES = 500


def check_size():
    for file in toc_files()[0]:
        path = os.path.join(ROOT, file)
        if os.path.isfile(path):
            with open(path, encoding="utf-8") as f:
                lines = sum(1 for line in strip_comments_and_strings(f.read()).split("\n") if line.strip())
            if lines > MAX_CODE_LINES:
                warn(file, f"{lines} lines of code (over {MAX_CODE_LINES}): does it have a second job to split off?")


# Tests -----------------------------------------------------------------------------------------

def check_tests():
    sources = os.path.join(ROOT, "src", "features")
    tests = os.path.join(ROOT, "tests", "features")
    features = set(visible(sources))
    for name in sorted(features):
        if not os.path.isfile(os.path.join(tests, name, f"{name}_spec.lua")):
            error(f"tests/features/{name}/{name}_spec.lua", "missing: every feature has a spec")
    for name in sorted(set(visible(tests)) - features):
        error(f"tests/features/{name}", f"there is no src/features/{name}")
    for name in sorted(visible(tests)):
        for file in sorted(visible(os.path.join(tests, name))):
            with open(os.path.join(tests, name, file), encoding="utf-8") as f:
                for other in re.findall(r"""require\(["']features[./](\w+)""", f.read()):
                    if other != name:
                        error(f"tests/features/{name}/{file}", f"uses the test helpers of another feature, {other}")

# Decisions -------------------------------------------------------------------------------------

def text_files(*directories):
    """The repository's Markdown, Lua and Python files at the root and under these directories."""
    paths = [os.path.join(ROOT, name) for name in visible(ROOT)]
    for directory in directories:
        for base, _, names in os.walk(os.path.join(ROOT, directory)):
            paths += [os.path.join(base, name) for name in names]
    return sorted(p for p in paths if p.endswith((".md", ".lua", ".py")) and os.path.isfile(p) and not os.path.islink(p))

def check_decisions():
    recorded, mentions = {}, []
    for path in text_files("docs", "src", "tests", "tools", "dev", ".agents"):
        with open(path, encoding="utf-8") as f:
            for number, line in enumerate(f, 1):
                where = f"{rel(path)}:{number}"
                m = re.match(r"- \*\*(D\d+)\. ", line)
                if m and m.group(1) in recorded:
                    error(where, f"{m.group(1)} is already recorded at {recorded[m.group(1)]}")
                elif m:
                    recorded[m.group(1)] = where
                mentions += [(where, name) for name in re.findall(r"\bD\d+\b", line)]
    for where, name in mentions:
        if name not in recorded:
            error(where, f"{name} isn't a recorded decision")

# Taint contract ------------------------------------------------------------------------------

BLIZZARD_GLOBALS = {
    "EditModeManagerFrame", "EditModeSystemSettingsDialog", "CompactRaidFrameContainer", "UIParent",
    "GameTooltip", "UIErrorsFrame", "PlayerFrame", "TargetFrame", "FocusFrame", "PetFrame",
    "Minimap", "ObjectiveTrackerFrame", "ChatFrame1", "MainMenuBar", "BuffFrame", "DebuffFrame",
    "PlayerCastingBarFrame", "PartyFrame", "BossTargetFrameContainer", "MinimapCluster",
    "SettingsPanel", "Settings", "UISpecialFrames", "SuperTrackedFrame", "QuestObjectiveTracker",
    "LootFrameItemElementMixin", "InspectFrame", "TooltipDataProcessor", "NineSliceUtil",
    "MinimalSliderWithSteppersMixin", "EventRegistry", "Enum", "Constants", "RAID_CLASS_COLORS",
    "CLASS_ICON_TCOORDS", "ITEM_QUALITY_COLORS", "SlashCmdList", "WorldMapFrame",
}
# Blizzard functions that store what they're given in Blizzard's own tables, run as the caller.
BLIZZARD_REGISTRIES = {"RegisterGameMenuEscHandler"}
LAYOUT_PARENTS = {"EditModeSystemSettingsDialog", "MinimapCluster"}

# SettingsPanel methods that open it through ShowUIPanel. Called from addon code they run the whole
# panel path tainted; Settings.OpenToCategory opens it as secure code instead.
SETTINGS_PANEL_OPENERS = {"Open", "OpenToCategory"}

# Blizzard methods that change Edit Mode / raid layout state. Calling them from addon code runs
# Blizzard's code tainted; TinyTweaks post-hooks them instead.
STATE_CHANGING_METHODS = {
    "ApplySystemAnchor", "OnSystemPositionChange", "SnapToFrame", "OnSettingValueChanged",
    "UpdateSystems", "UpdateSystem", "UpdateRaidContainerFlow", "LayoutFrames",
    "AttachToSystemFrame", "UpdateSettings", "UpdateDialog", "RegisterSystemFrame",
    "SetSettingValue", "UpdateSystemSetting", "OnSystemSettingChange", "SaveLayouts",
    "SelectLayout", "SetActiveLayout", "RevertAllChanges", "ResetToDefaultPosition",
    "ClearFrameSnap", "SetSelected", "ClearHighlight", "UpdateLayoutInfo", "ClearSelectedSystem",
    "PrepareSystemsForSave", "RenameLayout", "DeleteLayout", "MakeNewLayout",
}
STATE_CHANGING_PATTERN = re.compile(
    r"[:.](" + "|".join(sorted(STATE_CHANGING_METHODS)) + r"|UpdateSystemSetting\w+)\s*\("
)
ESCAPE = re.compile(r"--\s*taint-ok:\s*\S")

def strip_comments_and_strings(source):
    """Blank out comments and string contents, keeping line structure and code columns."""
    out = []
    i, n = 0, len(source)
    while i < n:
        c = source[i]
        if source.startswith("--", i):
            m = re.match(r"--\[(=*)\[", source[i:])
            if m:
                end = source.find("]" + m.group(1) + "]", i)
                end = n if end < 0 else end + len(m.group(1)) + 2
            else:
                end = source.find("\n", i)
                end = n if end < 0 else end
            out.append(re.sub(r"[^\n]", " ", source[i:end]))
            i = end
        elif c in "\"'":
            j = i + 1
            while j < n and source[j] != c and source[j] != "\n":
                j += 2 if source[j] == "\\" else 1
            out.append(c + " " * (j - i - 1) + (c if j < n else ""))
            i = j + 1
        elif source.startswith("[[", i) or re.match(r"\[=+\[", source[i:]):
            m = re.match(r"\[(=*)\[", source[i:])
            end = source.find("]" + m.group(1) + "]", i)
            end = n if end < 0 else end + len(m.group(1)) + 2
            out.append(re.sub(r"[^\n]", " ", source[i:end]))
            i = end
        else:
            out.append(c)
            i += 1
    return "".join(out)

def addon_sources():
    """The addon's sources and the dev recorder's: both run in the client under the same contract."""
    sources = []
    for toc in (TOC, DEV_TOC):
        if not os.path.exists(toc):
            continue
        base = os.path.dirname(toc)
        files, _ = toc_files(toc)
        sources += [os.path.join(base, f) for f in files if f.endswith(".lua") and os.path.isfile(os.path.join(base, f))]
    return sources

def check_taint():
    for path in addon_sources():
        with open(path, encoding="utf-8") as f:
            raw = f.read()
        code = strip_comments_and_strings(raw)
        raw_lines = raw.split("\n")
        code_lines = code.split("\n")
        blizzard = set(BLIZZARD_GLOBALS)
        layout_parents = set(LAYOUT_PARENTS)
        settings_panels = {"SettingsPanel"}
        for line in code_lines:
            m = re.match(r"\s*(?:local\s+)?(\w+)\s*=\s*(\w+)\s*$", line)
            if m and m.group(2) in blizzard:
                blizzard.add(m.group(1))
                if m.group(2) in layout_parents:
                    layout_parents.add(m.group(1))
                if m.group(2) in settings_panels:
                    settings_panels.add(m.group(1))
        # File-scope locals, including forward declarations (`local Foo` assigned further down).
        file_locals = set()
        for line in code_lines:
            m = re.match(r"local\s+(?:function\s+)?([\w\s,]+?)\s*(?:=|\(|$)", line)
            if m:
                file_locals.update(name.strip() for name in m.group(1).split(","))
        names = "|".join(sorted(blizzard))
        set_script = re.compile(r"\b(" + names + r")\s*:\s*SetScript\s*\(")
        field_write = re.compile(r"\b(" + names + r")((?:\.\w+|\[[^\]]+\])+)\s*=(?!=)")
        parent_names = "|".join(sorted(layout_parents))
        create_parented = re.compile(r"\bCreateFrame\s*\([^,()]*,[^,()]*,\s*(" + parent_names + r")\b")
        list_insert = re.compile(r"\b(?:table\.insert|tinsert)\s*\(\s*(" + names + r")\b")
        registry_call = re.compile(r"\b(" + "|".join(sorted(BLIZZARD_REGISTRIES)) + r")\s*\(")
        panel_open = re.compile(
            r"\b(" + "|".join(sorted(settings_panels)) + r")\s*[:.]\s*(" + "|".join(sorted(SETTINGS_PANEL_OPENERS)) + r")\s*\("
        )

        for number, line in enumerate(code_lines, 1):
            if ESCAPE.search(raw_lines[number - 1]):
                continue
            where = f"{rel(path)}:{number}"
            m = set_script.search(line)
            if m:
                error(where, f"SetScript on Blizzard frame {m.group(1)} replaces Blizzard's handler; use HookScript")
            m = field_write.search(line)
            if m and not line.lstrip().startswith("local "):
                error(where, f"writes {m.group(1)}{m.group(2)}: never write fields on Blizzard frames or tables")
            m = list_insert.search(line)
            if m:
                error(where, f"inserts into Blizzard table {m.group(1)}: never write Blizzard tables")
            m = registry_call.search(line)
            if m:
                error(where, f"calls {m.group(1)}, which stores into Blizzard's tables as addon code")
            m = STATE_CHANGING_PATTERN.search(line)
            if m:
                error(where, f"calls Blizzard state-changing method {m.group(1)}: post-hook it with hooksecurefunc instead")
            m = create_parented.search(line)
            if m:
                error(where, f"CreateFrame parented to {m.group(1)}: parent to UIParent and anchor instead")
            m = panel_open.search(line)
            if m:
                error(where, f"calls {m.group(1)}:{m.group(2)}, which opens the panel tainted: use Settings.OpenToCategory(category:GetID())")
            m = re.match(r"function\s+([A-Za-z_]\w*)\s*\(", line)
            if m and m.group(1) not in file_locals:
                error(where, "global function at file scope: make it local or a field of ns/the module")
            m = re.match(r"([A-Za-z_]\w*)\s*=(?!=)", line)
            if m and m.group(1) != "TinyTweaksDB" and m.group(1) not in file_locals:
                error(where, f"global assignment to {m.group(1)} at file scope: make it local")

# Skills ----------------------------------------------------------------------------------------

KNOWN_KEYS = {
    "name", "description", "when_to_use", "argument-hint", "arguments", "disable-model-invocation",
    "user-invocable", "allowed-tools", "disallowed-tools", "model", "effort", "context", "agent",
    "background", "hooks", "paths", "shell", "metadata", "license", "compatibility",
}
NAME_RE = re.compile(r"^[a-z0-9-]+$")
DESC_MAX = 1536

def parse_frontmatter(text):
    """Top-level keys of a simple YAML frontmatter block; continuation lines join their key."""
    if not text.startswith("---"):
        return None
    end = text.find("\n---", 3)
    if end < 0:
        return None
    fields, key = {}, None
    for line in text[3:end].strip("\n").split("\n"):
        m = re.match(r"^([A-Za-z_][\w-]*)\s*:\s*(.*)$", line)
        if m and not line.startswith((" ", "\t")):
            key = m.group(1)
            fields[key] = m.group(2).strip()
        elif key is not None:
            fields[key] = (fields[key] + " " + line.strip()).strip()
    for k, v in fields.items():
        if len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'":
            fields[k] = v[1:-1]
        elif v in (">", "|", ">-", "|-"):
            fields[k] = ""
    return fields

def check_skills():
    index = read_instructions()
    for name in sorted(visible(SKILLS_DIR)):
        directory = os.path.join(SKILLS_DIR, name)
        if not os.path.isdir(directory):
            continue
        path = os.path.join(directory, "SKILL.md")
        where = rel(path)
        if not os.path.isfile(path):
            error(rel(directory), "skill directory without SKILL.md")
            continue
        with open(path, encoding="utf-8") as f:
            text = f.read()
        fields = parse_frontmatter(text)
        if fields is None:
            error(where, "missing frontmatter (--- ... ---)")
            continue
        for key in fields:
            if key not in KNOWN_KEYS:
                warn(where, f"unknown frontmatter key '{key}' (typo?)")
        skill_name = fields.get("name", "")
        if not skill_name:
            error(where, "missing name")
        elif skill_name != name:
            error(where, f"name '{skill_name}' doesn't match directory '{name}'")
        elif not NAME_RE.match(skill_name) or len(skill_name) > 64:
            error(where, f"name '{skill_name}' must match ^[a-z0-9-]+$ and be <= 64 chars")
        description = fields.get("description", "")
        if not description:
            error(where, "missing description")
        total = len(description) + len(fields.get("when_to_use", ""))
        if total > DESC_MAX:
            error(where, f"description + when_to_use is {total} chars (max {DESC_MAX})")
        if "context" in fields and fields["context"] != "fork":
            error(where, f"context must be 'fork', got '{fields['context']}'")
        if not re.search(r"(?<![\w-])" + re.escape(name) + r"(?![\w-])", index):
            error(where, f"skill '{name}' is not named in AGENTS.md")

# Main --------------------------------------------------------------------------------------------

CHECKS = {"agents": check_agents, "toc": check_toc, "layers": check_layers, "size": check_size, "tests": check_tests, "decisions": check_decisions, "taint": check_taint, "skills": check_skills}

def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--only", choices=sorted(CHECKS), action="append")
    args = parser.parse_args()
    for name in args.only or list(CHECKS):
        CHECKS[name]()
    for line in warnings + errors:
        print(line)
    if errors:
        print(f"{len(errors)} error(s)")
        return 1
    return 0

if __name__ == "__main__":
    sys.exit(main())
