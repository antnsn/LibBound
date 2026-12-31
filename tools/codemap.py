#!/usr/bin/env python3
"""Writes docs/CODEMAP.md: what is in an addon and where, so an agent can find code without reading it.

One copy, in LibBound; run it for any Bound addon (or LibBound itself):
  python3 ../LibBound/tools/codemap.py            (from the addon's folder: writes docs/CODEMAP.md)
  python3 ../LibBound/tools/codemap.py --check    (exit 1 when the map is out of date)
  python3 tools/codemap.py ../Dreambound          (another folder)

The map lists, per file in load order: its first comment line, the functions other files can call
(on ns, LibBound, a table taken from them, or global) with their line, the events it registers and
its options pages; then the slash commands, the SavedVariables keys and the parts of LibBound the
addon uses. It is read from the source text (a small Lua tokenizer, no Lua needed), so names built
at run time are missing: those places are pointed at. Same source, same output: nothing about the
date, the machine or git goes in.
"""
import argparse
import re
import sys
from pathlib import Path

LIB = Path(__file__).resolve().parent.parent
TOKEN = re.compile(
    r"--\[(?P<lc>=*)\[.*?\](?P=lc)\]|--[^\n]*"
    r"|\[(?P<ls>=*)\[(?P<long>.*?)\](?P=ls)\]"
    r"|(?P<str>\"(?:\\.|[^\"\\])*\"|'(?:\\.|[^'\\])*')"
    r"|(?P<name>[A-Za-z_]\w*)|(?P<num>0[xX][0-9a-fA-F]+|\d+\.?\d*(?:[eE][+-]?\d+)?)"
    r"|(?P<op>\.\.\.|\.\.|==|~=|<=|>=|[^\s\w])", re.S)
EVENT = re.compile(r"^[A-Z][A-Z0-9]*(_[A-Z0-9]+)+$")


def tokens(src):
    """[(kind, text, line)]; comments left out, strings without their quotes."""
    out, line, pos = [], 1, 0
    for m in TOKEN.finditer(src):
        line += src.count("\n", pos, m.start())
        pos = m.start()
        if m["long"] is not None:
            out.append(("str", m["long"], line))
        elif m["str"]:
            out.append(("str", m["str"][1:-1], line))
        elif m["name"]:
            out.append(("name", m["name"], line))
        elif m["num"]:
            out.append(("num", m["num"], line))
        elif m["op"]:
            out.append(("op", m["op"], line))
    return out


def summary(src):
    """The first comment block's first sentence, without the file's or addon's name before it."""
    words = []
    for line in src.splitlines():
        if not line.startswith("--"):
            break
        words.append(line.lstrip("-").strip())
    text = " ".join(words).strip()
    m = re.match(r"(.+?[.:])(\s+[A-Z(]|\s*$)", text)
    text = (m[1] if m else text).rstrip(".:")
    return text if len(text) <= 150 else text[:147].rsplit(" ", 1)[0] + "..."


class Lua:
    def __init__(self, path, rel):
        self.rel = rel
        src = path.read_text(encoding="utf-8", errors="replace").replace("\r\n", "\n")
        self.lines = src.count("\n") + (not src.endswith("\n"))
        self.about = summary(src)
        self.t = tokens(src)
        self.roots()
        self.functions()
        self.events = self.find_events()

    def is_(self, i, *texts):
        """Do the tokens from i on read like texts?"""
        return all(i + k < len(self.t) and self.t[i + k][1] == x and self.t[i + k][0] != "str"
                   for k, x in enumerate(texts))

    def kind(self, i):
        return self.t[i][0] if 0 <= i < len(self.t) else None

    def path(self, i):
        """The dotted name starting at i: (["ns", "db", "x"], index after it, last separator)."""
        parts, sep = [self.t[i][1]], ""
        i += 1
        while i + 1 < len(self.t) and self.t[i][0] == "op" and self.t[i][1] in ".:" and self.kind(i + 1) == "name":
            sep = self.t[i][1]
            parts.append(self.t[i + 1][1])
            i += 2
        return parts, i, sep

    def close(self, i):
        """The index of the bracket that closes the one at i."""
        depth = 0
        for k in range(i, len(self.t)):
            if self.t[k][0] == "op":
                depth += self.t[k][1] in "({["
                depth -= self.t[k][1] in ")}]"
                if depth == 0:
                    return k
        return len(self.t) - 1

    def roots(self):
        """Names that lead to something shared: {"UI": "ns.UI", "Bound": "LibBound", ...}."""
        self.root = {"ns": "ns"}
        self.local = set()
        for i, (k, x, _) in enumerate(self.t):
            if k != "name" or x != "local":
                continue
            if self.is_(i + 1, "function"):
                self.local.add(self.t[i + 2][1])
                continue
            names, j = [], i + 1
            while self.kind(j) == "name":
                names.append(self.t[j][1])
                if not self.is_(j + 1, ","):
                    j += 1
                    break
                j += 2
            self.local.update(names)
            if not self.is_(j, "="):
                continue
            j += 1
            for n in names:  # local UI, C = ns.UI, ...
                if self.kind(j) != "name":
                    break
                if (self.is_(j, "LibStub", "(") and self.t[j + 2][1] == "LibBound-1.0"
                        or self.is_(j, "LibStub", ":", "NewLibrary")):
                    self.root[n] = "LibBound"
                    break
                p, after, sep = self.path(j)
                if p[0] in self.root and sep != ":" and not self.is_(after, "(") and not self.is_(after, "[") and len(p) > 1:
                    if n not in self.root:
                        self.root[n] = ".".join([self.root[p[0]]] + p[1:])
                if not self.is_(after, ","):
                    break
                j = after + 1

    def full(self, parts, sep="."):
        head = self.root.get(parts[0])
        if not head:
            return None
        rest = parts[1:]
        if not rest:
            return head
        return ".".join([head] + rest[:-1]) + (sep or ".") + rest[-1]

    def args(self, i):
        end = self.close(i)
        return "(" + ", ".join(t[1] for t in self.t[i + 1:end] if t[1] != ",") + ")"

    def functions(self):
        self.funcs, self.sets, self.uses = [], {}, set()
        i, n = 0, len(self.t)
        local_fn = {}  # local function X(args): for `ns.X = X`
        for k in range(n - 2):
            if self.is_(k, "local", "function"):
                local_fn[self.t[k + 2][1]] = (self.args(k + 3), self.t[k + 2][2])
        while i < n:
            kind, x, line = self.t[i]
            if kind != "name":
                i += 1
                continue
            if x == "function" and self.kind(i + 1) == "name" and not self.is_(i - 1, "local"):
                p, after, sep = self.path(i + 1)
                name = self.full(p, sep) if len(p) > 1 else (None if p[0] in self.local else p[0])
                if name:
                    self.funcs.append((line, name, self.args(after)))
                i = after
                continue
            if i and self.t[i - 1][0] == "op" and self.t[i - 1][1] in ".:":
                i += 1
                continue
            p, after, sep = self.path(i)
            name = self.full(p, sep) if len(p) > 1 else None
            if name and self.is_(after, ","):  # UI.Toggle, UI.Slider = Toggle, Slider
                names, j = [name], after
                while self.is_(j, ",") and self.kind(j + 1) == "name":
                    q, j, _ = self.path(j + 1)
                    names.append(self.full(q))
                if self.is_(j, "="):
                    for each in names:
                        j += 1
                        if self.kind(j) != "name" or not (self.is_(j + 1, ",") or each == names[-1]):
                            break
                        if each:
                            self.sets.setdefault(each, line)
                            if self.t[j][1] in local_fn:
                                a, at = local_fn[self.t[j][1]]
                                self.funcs.append((at, each, a))
                        j += 1
                    self.uses.update(each for each in names if each)
                    i = max(j, i + 1)
                    continue
            if name and sep != ":" and self.is_(after, "=") and not self.is_(after, "=="):
                self.sets.setdefault(name, line)
                if self.is_(after + 1, "function"):
                    self.funcs.append((line, name, self.args(after + 2)))
                elif self.kind(after + 1) == "name" and self.t[after + 1][1] in local_fn and not self.is_(after + 2, "("):
                    a, at = local_fn[self.t[after + 1][1]]
                    self.funcs.append((at, name, a))
            if name:
                self.uses.add(name.replace(":", "."))
            i = max(after, i + 1)
        self.funcs = sorted(set(self.funcs))

    def strings(self, i):
        """The strings directly in the table that opens at i."""
        return [t[1] for t in self.t[i + 1:self.close(i)] if t[0] == "str"]

    def find_events(self):
        out, dynamic = set(), []
        tables = {}
        for i in range(len(self.t) - 3):
            if self.kind(i) == "name" and self.is_(i + 1, "=", "{"):
                tables[self.t[i][1]] = [s for s in self.strings(i + 2) if EVENT.match(s)]
        for i, (k, x, line) in enumerate(self.t):
            if k != "name" or x not in ("RegisterEvent", "RegisterUnitEvent"):
                continue
            j = i + 1
            if self.is_(j, ","):  # pcall(f.RegisterEvent, f, "EVENT")
                j += 2
            if not (self.is_(j, "(") or self.is_(j, ",")):
                continue
            if self.kind(j + 1) == "str":
                out.add(self.t[j + 1][1])
                continue
            var, found = self.t[j + 1][1], []
            for b in range(i, max(0, i - 400), -1):  # the loop this variable comes from
                if self.is_(b, "for") and var in [t[1] for t in self.t[b + 1:b + 5]]:
                    for q in range(b, b + 8):
                        if self.is_(q, "ipairs", "(", "{") or self.is_(q, "pairs", "(", "{"):
                            found = [s for s in self.strings(q + 2) if EVENT.match(s)]
                        elif self.is_(q, "ipairs", "(") or self.is_(q, "pairs", "("):
                            found = tables.get(self.t[q + 2][1], [])
                    break
            if found:
                out.update(found)
            else:
                dynamic.append(line)
        return sorted(out) + [f"(built in code, line {n})" for n in dynamic]

    def keys(self, name):
        """Keys given to a table called `name`: in its constructor, and by name.key = value."""
        out, dynamic = {}, []
        for i, (k, x, line) in enumerate(self.t):
            if k != "name" or x != name:
                continue
            if self.is_(i + 1, "=", "{"):
                j, end = i + 3, self.close(i + 2)
                while j < end:
                    if self.kind(j) == "name" and self.is_(j + 1, "=") and self.t[j - 1][1] in "{,;":
                        out.setdefault(self.t[j][1], self.t[j][2])
                    elif self.is_(j, "[") and self.kind(j + 1) == "str" and self.is_(j + 2, "]"):
                        out.setdefault(self.t[j + 1][1], self.t[j][2])
                    if self.t[j][0] == "op" and self.t[j][1] in "({[":
                        j = self.close(j)
                    elif self.is_(j, "function"):  # a function's own fields and tables are not keys
                        depth = 1
                        while depth and j < end:
                            j += 1
                            if self.kind(j) == "name":
                                depth += self.t[j][1] in ("function", "if", "do", "repeat")
                                depth -= self.t[j][1] in ("end", "until")
                    j += 1
            elif self.is_(i + 1, ".") and self.kind(i + 2) == "name" and self.is_(i + 3, "="):
                out.setdefault(self.t[i + 2][1], line)
            elif self.is_(i + 1, "["):
                end = self.close(i + 1)
                if self.is_(end + 1, "=") and not (end == i + 3 and self.kind(i + 2) == "str"):
                    dynamic.append(line)
        return out, dynamic

    def field(self, name):
        """The string, or strings, given to `name =` first: slash = { "/cb" }, db = "ChronoboundDB"."""
        for i in range(len(self.t) - 2):
            if self.kind(i) == "name" and self.is_(i, name, "="):
                if self.kind(i + 2) == "str":
                    return [self.t[i + 2][1]]
                if self.is_(i + 2, "{"):
                    return self.strings(i + 2)
        return []

    def pages(self):
        out = []
        for i, (k, x, line) in enumerate(self.t):
            if k == "name" and x == "NewPage" and self.is_(i + 1, "(") and not self.is_(i - 1, "function"):
                if self.kind(i + 2) == "str":
                    out.append((self.t[i + 2][1], line))
                elif self.t[i - 1][1] in ".:":
                    out.append(("(title built in code)", line))
        return out

    def db_keys(self):
        out = set()
        for u in self.uses:
            m = re.match(r"ns\.db\.(\w+)", u)
            if m:
                out.add(m[1])
        return out


def load_order(root):
    """The addon's own Lua files, as the .toc (and the XML files in it) loads them."""
    toc = root / f"{root.name}.toc"
    if not toc.exists():
        found = sorted(root.glob("*.toc"))
        if not found:
            sys.exit(f"{root}: no .toc here")
        toc = found[0]
    out, head = [], {}

    def add(rel):
        rel = rel.replace("\\", "/")
        if rel.startswith("Libs/"):
            return
        p = root / rel
        if not p.exists():
            print(f"{toc.name}: {rel} not found", file=sys.stderr)
        elif p.suffix.lower() == ".xml":
            text = re.sub(r"<!--.*?-->", "", p.read_text(encoding="utf-8"), flags=re.S)
            for f in re.findall(r'<(?:Script|Include)\s+file="([^"]+)"', text):
                add((Path(rel).parent / f.replace("\\", "/")).as_posix())
        elif rel not in out:
            out.append(rel)

    for line in toc.read_text(encoding="utf-8-sig").splitlines():
        line = line.strip()
        m = re.match(r"##\s*([^:]+):\s*(.*)", line)
        if m:
            head[m[1].strip()] = m[2].strip()
        elif line and not line.startswith("#"):
            add(line)
    return toc.stem, head, [Lua(root / f, f) for f in out]


def wrap(items):
    return ", ".join(items)


def build(root):
    name, head, files = load_order(root)
    is_lib = name == "LibBound"
    lib = files if is_lib else load_order(LIB)[2]
    out = [f"# {name}: code map", "",
           "Made by LibBound's `tools/codemap.py`; don't edit. "
           f"Refresh: `python3 {'tools' if is_lib else '../LibBound/tools'}/codemap.py`. "
           "Functions other files can call, with their line; names built at run time are not in it.", "",
           "## Files (load order)", ""]
    for f in files:
        out.append(f"### {f.rel} ({f.lines} lines)")
        out.append("")
        if f.about:
            out += [f.about, ""]
        rows = []
        for line, fn, args in f.funcs:
            rows.append(f"- {f.rel}:{line} `{fn}{args}`")
        if f.events:
            rows.append("- Events: " + wrap(f.events))
        pages = f.pages()
        if pages:
            rows.append("- Options pages: " + wrap(f"{t} (:{n})" for t, n in pages))
        if rows:
            out += rows + [""]

    # slash commands
    slash, subs = [], {}
    for f in files:
        slash += [s for s in f.field("slash") if s.startswith("/") and s not in slash] if not is_lib else []
        for k, n in f.keys("commands")[0].items():
            subs.setdefault(k, f"{f.rel}:{n}")
    out += ["## Slash commands", ""]
    if slash:
        out.append(f"- {wrap(f'`{s}`' for s in slash)}, with LibBound's sub-commands (its own code map)"
                   + (" and these:" if subs else "."))
    for k in sorted(subs):
        out.append(f"- `{k}`: {subs[k]}")
    if not slash and not subs:
        out.append("None.")
    out.append("")

    # SavedVariables
    shared = {}
    for f in lib:
        for k in f.keys("SHARED_DEFAULTS")[0]:
            shared.setdefault(k, f.rel)
        for k in f.keys("defaults")[0]:
            shared.setdefault(k, f.rel)
    keys, dynamic, used = {}, [], set()
    for f in files:
        for table in ("SHARED_DEFAULTS", "defaults") if is_lib else ("defaults",):
            got, dyn = f.keys(table)
            for k, n in got.items():
                keys.setdefault(k, f"{f.rel}:{n}")
            dynamic += [f"{f.rel}:{n}" for n in dyn]
        used |= f.db_keys()
    out += [f"## Saved settings ({head.get('SavedVariables', 'in each addon' + chr(39) + 's own SavedVariables')})", ""]
    out.append("Defaults: " + (wrap(sorted(keys)) or "none") + ".")
    if dynamic:
        out += ["", "More are made in a loop: " + wrap(sorted(set(dynamic))) + "."]
    extra = sorted(k for k in used if k not in keys and k not in shared)
    if extra:
        out += ["", "Read or written without a default of its own: " + wrap(extra) + "."]
    if not is_lib:
        both = sorted(k for k in used if k in shared and k not in keys)
        if both:
            out += ["", "LibBound's, used here: " + wrap(both) + "."]
    out.append("")

    # LibBound's parts
    if not is_lib:
        own = {n.replace(":", ".") for f in files for _, n, _ in f.funcs}
        where = {}
        for f in lib:
            for _, n, _ in f.funcs:
                where.setdefault(n.replace(":", "."), f.rel)
        for f in lib:
            for n in f.sets:
                if n.count(".") == 1:
                    where.setdefault(n, f.rel)
        parts = {}
        for f in files:
            for u in f.uses:
                bits = u.split(".")
                for n in range(len(bits), 1, -1):
                    key = ".".join(bits[:n])
                    if key in where:
                        if key not in own:
                            parts.setdefault(where[key], {}).setdefault(key, set()).add(f.rel)
                        break
        out += ["## LibBound parts used", ""]
        for f in lib:
            if f.rel in parts:
                out.append(f"- {f.rel}: " + wrap(f"`{k}`" for k in sorted(parts[f.rel])))
        out.append("")
    return "\n".join(out).rstrip("\n") + "\n"


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("folder", nargs="?", default=".", help="the addon's folder (default: this one)")
    ap.add_argument("--check", action="store_true", help="write nothing; exit 1 when the map is out of date")
    a = ap.parse_args()
    root = Path(a.folder).resolve()
    text, path = build(root), root / "docs" / "CODEMAP.md"
    old = path.read_text(encoding="utf-8") if path.exists() else None
    if a.check:
        if old != text:
            sys.exit(f"{path}: out of date, run tools/codemap.py")
        print(f"{path}: up to date")
        return
    path.parent.mkdir(exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")
    print(f"{path}: {text.count(chr(10))} lines")


if __name__ == "__main__":
    main()
