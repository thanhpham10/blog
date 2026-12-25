#!/usr/bin/env bash
# Publish an existing Markdown file (including Obsidian notes) as a Chirpy blog post.
#
# Usage: tools/ok.sh <file.md> [categories] [tags]
# Ex:    tools/ok.sh "C:\Users\...\note.md" "pwn.college" "pwn,shellcode"
#
# What it does:
#   1. Converts Obsidian syntax (comments, callouts, collapsible callouts, code fences,
#      LaTeX math, highlights, wikilinks, embedded images) to Chirpy/Kramdown Markdown
#   2. Copies referenced local/Obsidian images into assets/img/posts/<slug>/
#   3. Writes/updates _posts/YYYY-MM-DD-slug.md (keeps original file untouched)
#   4. git add + commit + push (blog auto-deploys)
# Set NO_PUSH=1 to skip the push.
set -e
cd "$(dirname "$0")/.."

command -v python3 >/dev/null 2>&1 || {
  echo "Error: python3 is required. Install with: sudo apt install python3" >&2
  exit 1
}

src="${1:?Missing file. Usage: tools/ok.sh <file.md> [categories] [tags]}"
cats="${2-}"
tags="${3-}"

# Strip surrounding quotes if pasted via Windows "Copy as path"
src="${src#\"}"
src="${src%\"}"
# Auto-convert Windows path (e.g. C:\... or C:/...) to WSL path
if [[ "$src" =~ ^[A-Za-z]:[\\/] ]]; then
  if command -v wslpath >/dev/null 2>&1; then
    src="$(wslpath -u "$src")"
  else
    drive="$(printf '%s' "${src:0:1}" | tr '[:upper:]' '[:lower:]')"
    rest="${src:2}"
    src="/mnt/${drive}${rest//\\//}"
  fi
fi
[ -f "$src" ] || { echo "File not found: $src" >&2; exit 1; }
src=$(realpath "$src")

base=$(basename "$src" .md)
now_date=$(date '+%F')
now_full=$(date '+%F %T %z')

# --- convert Obsidian Markdown -> Chirpy/Kramdown and write post ---
meta_file=$(mktemp)
trap 'rm -f "$meta_file"' EXIT

python3 - "$src" "$base" "$now_full" "$now_date" "$cats" "$tags" "$meta_file" <<'PYEOF'
from __future__ import annotations

import filecmp
import os
import re
import shutil
import sys
import unicodedata
from urllib.parse import unquote

src_path, base, now_full, now_date, cats_arg, tags_arg, meta_path = sys.argv[1:8]
repo_root = os.getcwd()
src_dir = os.path.dirname(src_path)

with open(src_path, "r", encoding="utf-8", errors="replace") as f:
    raw = f.read()

# Normalize Windows line endings and non-breaking spaces
raw = raw.replace("\r\n", "\n").replace("\r", "\n").replace("\u00a0", " ")
lines = raw.split("\n")

def slugify(text: str) -> str:
    text = text.replace("đ", "d").replace("Đ", "D")
    text = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode("ascii")
    text = text.lower()
    text = re.sub(r"[^a-z0-9]+", "-", text).strip("-")
    return text

def parse_yaml_list_value(val: str) -> list[str]:
    val = val.strip()
    if not val:
        return []
    if val.startswith("[") and val.endswith("]"):
        inner = val[1:-1]
        return [x.strip().strip('"').strip("'") for x in inner.split(",") if x.strip()]
    return [x.strip().strip('"').strip("'") for x in val.split(",") if x.strip()]

# --- 1. Split & parse front matter / body ---
fm_lines = []
body_lines = lines
if lines and lines[0].strip() == "---":
    end_idx = None
    for i in range(1, len(lines)):
        if re.match(r"^---[ \t]*$", lines[i]):
            end_idx = i
            break
    if end_idx is None:
        sys.stderr.write("Front matter is not closed with ---\n")
        sys.exit(1)
    fm_lines = lines[1:end_idx]
    body_lines = lines[end_idx + 1 :]

title = ""
date_val = ""
fm_cats: list[str] = []
fm_tags: list[str] = []
fm_category_single: list[str] = []
extra_lines: list[str] = []
has_math_key = False

skip_keys = {"title", "date", "categories", "category", "tags"}
current_key = None

for line in fm_lines:
    m = re.match(r"^([A-Za-z0-9_-]+):[ \t]*(.*)$", line)
    if m:
        key, val = m.group(1), m.group(2).strip()
        val_unquoted = re.sub(r'^"(.*)"$', r"\1", re.sub(r"^'(.*)'$", r"\1", val))
        current_key = key
        if key == "title" and not title:
            title = val_unquoted
        elif key == "date" and not date_val:
            date_val = val_unquoted
        elif key == "categories":
            fm_cats.extend(parse_yaml_list_value(val))
        elif key == "category":
            fm_category_single.extend(parse_yaml_list_value(val))
        elif key == "tags":
            fm_tags.extend(parse_yaml_list_value(val))
        else:
            if key == "math":
                has_math_key = True
            extra_lines.append(line)
    elif current_key in skip_keys and (re.match(r"^[ \t]+", line) or line.strip() == ""):
        item_m = re.match(r"^[ \t]+-[ \t]+(.+)$", line)
        if item_m:
            item = item_m.group(1).strip().strip('"').strip("'")
            if current_key in ("categories", "category"):
                fm_cats.append(item)
            elif current_key == "tags":
                fm_tags.append(item)
        continue
    else:
        current_key = None
        if line.strip():
            extra_lines.append(line)

# If no title in front matter -> use first "# Heading" outside code blocks, else file name
if not title:
    _in_f = False
    _fc = ""
    _fl = 0
    for idx, line in enumerate(body_lines):
        if _in_f:
            if re.match(rf"^[ \t]{{0,3}}{re.escape(_fc)}{{{_fl},}}[ \t]*$", line):
                _in_f = False
            continue
        _fm = re.match(r"^[ \t]{0,3}(`{3,}|~{3,})(.*)$", line)
        if _fm and (_fm.group(1) not in _fm.group(2)):
            _in_f = True
            _fc = _fm.group(1)[0]
            _fl = len(_fm.group(1))
            continue
        if line.startswith("# "):
            title = line[2:].strip()
            body_lines.pop(idx)
            break
    if not title:
        title = base

title_yaml = title.replace("\\", "\\\\").replace('"', '\\"')
if not date_val:
    date_val = now_full

while body_lines and body_lines[0].strip() == "":
    body_lines.pop(0)

# Resolve final categories & tags (CLI args override front matter)
if cats_arg.strip():
    final_cats = parse_yaml_list_value(cats_arg)
elif fm_cats:
    final_cats = fm_cats
elif fm_category_single:
    final_cats = fm_category_single
else:
    final_cats = ["CTF"]

if tags_arg.strip():
    final_tags = parse_yaml_list_value(tags_arg)
elif fm_tags:
    final_tags = fm_tags
else:
    final_tags = []

# Compute destination post path early so image folder uses <slug>
slug = slugify(title) or slugify(base) or "post"
file_date = date_val[:10]
if not re.match(r"^[0-9]{4}-[0-9]{2}-[0-9]{2}$", file_date):
    file_date = now_date
dest_rel = f"_posts/{file_date}-{slug}.md"
dest_abs = os.path.join(repo_root, dest_rel)
existed_before = os.path.exists(dest_abs)

# --- 2. Build _posts index for internal wikilinks [[Other Post]] ---
post_index: dict[str, str] = {}
posts_dir = os.path.join(repo_root, "_posts")
if os.path.isdir(posts_dir):
    for fname in os.listdir(posts_dir):
        if not fname.endswith(".md"):
            continue
        post_stem = fname[:-3]  # YYYY-MM-DD-slug
        post_slug = re.sub(r"^\d{4}-\d{2}-\d{2}-", "", post_stem)
        post_index[post_slug.lower()] = post_stem
        post_index[post_stem.lower()] = post_stem
        try:
            with open(os.path.join(posts_dir, fname), "r", encoding="utf-8", errors="ignore") as pf:
                head = [pf.readline() for _ in range(15)]
            for hl in head:
                tm = re.match(r'^title:[ \t]*(.+)$', hl.strip())
                if tm:
                    pt = tm.group(1).strip().strip('"').strip("'")
                    post_index[pt.lower()] = post_stem
                    ps = slugify(pt)
                    if ps:
                        post_index[ps] = post_stem
                    break
        except OSError:
            pass

# --- 3. Lazy Obsidian vault image resolver & copier ---
IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg", ".bmp", ".avif"}

def find_vault_root(start_dir: str) -> str:
    cur = start_dir
    for _ in range(10):
        if os.path.isdir(os.path.join(cur, ".obsidian")):
            return cur
        parent = os.path.dirname(cur)
        if parent == cur:
            break
        cur = parent
    return start_dir

vault_root = find_vault_root(src_dir)
vault_image_index: dict[str, str] | None = None
copied_images: dict[str, str] = {}

def resolve_image(ref: str) -> str | None:
    global vault_image_index
    ref_clean = unquote(ref).strip().replace("\\", "/")
    # 1. Direct relative to note directory or vault root
    for base_dir in (src_dir, vault_root):
        cand = os.path.normpath(os.path.join(base_dir, ref_clean))
        if os.path.isfile(cand):
            return cand
    # 2. Search vault by basename (built lazily)
    if vault_image_index is None:
        vault_image_index = {}
        skip_dirs = {".git", ".obsidian", "node_modules", ".trash", "vendor"}
        for root, dirs, files in os.walk(vault_root):
            dirs[:] = [d for d in dirs if d not in skip_dirs]
            for fn in files:
                ext = os.path.splitext(fn)[1].lower()
                if ext in IMAGE_EXTS:
                    vault_image_index.setdefault(fn.lower(), os.path.join(root, fn))
    return vault_image_index.get(os.path.basename(ref_clean).lower())

def copy_image_to_assets(img_src: str) -> str:
    if img_src in copied_images:
        return copied_images[img_src]
    stem, ext = os.path.splitext(os.path.basename(img_src))
    clean_stem = slugify(stem) or "image"
    clean_name = f"{clean_stem}{ext.lower()}"
    target_dir = os.path.join(repo_root, "assets", "img", "posts", slug)
    os.makedirs(target_dir, exist_ok=True)
    target_abs = os.path.join(target_dir, clean_name)
    # Avoid collisions between different source images with same slugified name
    counter = 2
    while os.path.exists(target_abs) and os.path.abspath(img_src) != os.path.abspath(target_abs):
        if filecmp.cmp(img_src, target_abs, shallow=False):
            break
        clean_name = f"{clean_stem}-{counter}{ext.lower()}"
        target_abs = os.path.join(target_dir, clean_name)
        counter += 1
    shutil.copy2(img_src, target_abs)
    web_path = f"/assets/img/posts/{slug}/{clean_name}"
    copied_images[img_src] = web_path
    return web_path

# --- 4. Convert Obsidian Markdown -> Chirpy / Kramdown ---
CALLOUT_MAP = {
    "tip": "prompt-tip",
    "hint": "prompt-tip",
    "important": "prompt-tip",
    "success": "prompt-tip",
    "check": "prompt-tip",
    "done": "prompt-tip",
    "flag": "prompt-tip",
    "warning": "prompt-warning",
    "caution": "prompt-warning",
    "attention": "prompt-warning",
    "question": "prompt-warning",
    "help": "prompt-warning",
    "faq": "prompt-warning",
    "danger": "prompt-danger",
    "error": "prompt-danger",
    "bug": "prompt-danger",
    "failure": "prompt-danger",
    "fail": "prompt-danger",
    "missing": "prompt-danger",
}

LANG_ALIAS = {
    # C / C++ / C# / F# / Objective-C
    "c++": "cpp",
    "cxx": "cpp",
    "cc": "cpp",
    "hpp": "cpp",
    "hh": "cpp",
    "c#": "csharp",
    "cs": "csharp",
    "f#": "fsharp",
    "fs": "fsharp",
    "objc": "objective_c",
    "obj-c": "objective_c",
    "objective-c": "objective_c",
    "objectivec": "objective_c",
    # Assembly / CTF / Debugger
    "assembly": "nasm",
    "asm": "nasm",
    "x86": "nasm",
    "x86asm": "nasm",
    "x86_64": "nasm",
    "intel": "nasm",
    "gdb": "console",
    "pwndbg": "console",
    "gef": "console",
    "lldb": "console",
    # Shell / Terminal / Windows
    "shell-session": "console",
    "shell_session": "console",
    "shellsession": "console",
    "terminal": "console",
    "term": "console",
    "ps": "powershell",
    "ps1": "powershell",
    "pwsh": "powershell",
    "posh": "powershell",
    "bat": "batchfile",
    "batch": "batchfile",
    "cmd": "batchfile",
    "dos": "batchfile",
    "dosbatch": "batchfile",
    # Python / JS / TS / Web
    "py": "python",
    "py3": "python",
    "python3": "python",
    "js": "javascript",
    "node": "javascript",
    "nodejs": "javascript",
    "mjs": "javascript",
    "cjs": "javascript",
    "ts": "typescript",
    "mts": "typescript",
    "cts": "typescript",
    "htm": "html",
    "xhtml": "html",
    "svg": "xml",
    "svelte": "html",
    "jsonc": "json",
    "json5": "json",
    # Systems / JVM / Scripting
    "rs": "rust",
    "rb": "ruby",
    "kt": "kotlin",
    "kts": "kotlin",
    "golang": "go",
    "vbnet": "vb",
    "vb.net": "vb",
    "pl": "perl",
    # DevOps / Config / Data / Docs
    "yml": "yaml",
    "dockerfile": "docker",
    "makefile": "make",
    "mk": "make",
    "env": "ini",
    "dotenv": "ini",
    "conf": "ini",
    "cfg": "ini",
    "config": "ini",
    "md": "markdown",
    "mkd": "markdown",
    "latex": "tex",
    "mysql": "sql",
    "postgres": "sql",
    "postgresql": "sql",
    "psql": "sql",
    "sqlite": "sql",
    "sqlite3": "sql",
    "txt": "plaintext",
    "plain": "plaintext",
    "text": "plaintext",
    "none": "plaintext",
    "no-highlight": "plaintext",
    "nohighlight": "plaintext",
    "output": "plaintext",
    "log": "plaintext",
    "raw": "plaintext",
}

def is_valid_lang(token: str) -> bool:
    if not token:
        return True
    return bool(re.match(r"^[A-Za-z0-9_+#.-]{1,25}$", token))

def normalize_lang(token: str) -> str:
    lower = token.strip().lower()
    return LANG_ALIAS.get(lower, lower) if lower else ""

def parse_fence_info(rest: str) -> tuple[bool, str, str | None]:
    """Parse Obsidian fence info string -> (is_valid, rouge_lang, optional_filename)."""
    if not rest:
        return True, "", None
    if is_valid_lang(rest):
        return True, normalize_lang(rest), None
    # Support Obsidian fence metadata like: python title="solve.py", cpp {1-3}, bash ln
    parts = rest.split(None, 1)
    first, meta = parts[0], parts[1].strip()
    if is_valid_lang(first) and re.search(
        r'(?:^|\s)(?:title|file|hl_lines|ln|line-numbers|fold)(?:=|:|\s|$)|\{[0-9,\s-]+\}',
        meta,
        re.IGNORECASE,
    ):
        fm = re.search(r'(?:title|file)\s*[:=]\s*(?:"([^"]+)"|\'([^\']+)\'|([^\s]+))', meta, re.IGNORECASE)
        filename = (fm.group(1) or fm.group(2) or fm.group(3)) if fm else None
        return True, normalize_lang(first), filename
    return False, "plaintext", None

math_detected = False

def replace_obsidian_image(m: re.Match) -> str:
    target = m.group(1).strip()
    spec = (m.group(2) or "").strip()
    ext = os.path.splitext(target)[1].lower()
    if ext not in IMAGE_EXTS:
        # Non-image embed (e.g. ![[note]]) -> keep plain text
        return spec or target
    found = resolve_image(target)
    if not found:
        sys.stderr.write(f"Warning: image not found in vault: {target}\n")
        return m.group(0)
    web_path = copy_image_to_assets(found)
    alt = os.path.splitext(os.path.basename(target))[0]
    width_attr = ""
    if spec:
        wm = re.match(r"^(\d+)(?:x\d+)?$", spec)
        if wm:
            width_attr = f'{{: width="{wm.group(1)}" }}'
        else:
            alt = spec
    return f"![{alt}]({web_path}){width_attr}"

def replace_md_image(m: re.Match) -> str:
    alt, raw_ref = m.group(1), m.group(2).strip()
    # Strip optional title ("..." or '...') and optional <...>
    ref = re.sub(r'[ \t]+(?:"[^"]*"|\'[^\']*\')[ \t]*$', "", raw_ref).strip()
    if ref.startswith("<") and ref.endswith(">"):
        ref = ref[1:-1].strip()
    if re.match(r"^(https?://|/|data:)", ref, re.IGNORECASE):
        return m.group(0)
    ext = os.path.splitext(ref.split("?")[0])[1].lower()
    if ext not in IMAGE_EXTS:
        return m.group(0)
    found = resolve_image(ref)
    if not found:
        sys.stderr.write(f"Warning: image not found: {ref}\n")
        return m.group(0)
    web_path = copy_image_to_assets(found)
    return f"![{alt}]({web_path})"

def replace_wikilink(m: re.Match) -> str:
    raw_target = m.group(1).strip()
    alias = (m.group(2) or "").strip()
    anchor = ""
    if "#" in raw_target:
        page_part, anchor_part = raw_target.split("#", 1)
        page_part = page_part.strip()
        anchor = "#" + slugify(anchor_part) if anchor_part.strip() else ""
    else:
        page_part = raw_target
    display = alias or (page_part if page_part else raw_target.lstrip("#"))
    if not page_part and anchor:
        return f"[{display}]({anchor})"
    key_lower = page_part.lower()
    key_slug = slugify(page_part)
    matched = post_index.get(key_lower) or post_index.get(key_slug)
    if matched:
        return f"[{display}]({{% post_url {matched} %}}{anchor})"
    return display

def transform_inline(text: str) -> str:
    global math_detected
    # Split on inline code spans so we don't alter code inside backticks
    parts = re.split(r"(`+[^`]+`+)", text)
    for i in range(0, len(parts), 2):
        seg = parts[i]
        # 1. Obsidian embedded images: ![[img.png]] or ![[img.png|500]]
        seg = re.sub(r"!\[\[([^\]|]+?)(?:\|([^\]]+))?\]\]", replace_obsidian_image, seg)
        # 2. Standard relative markdown images: ![alt](path with spaces.png)
        seg = re.sub(r"!\[([^\]]*)\]\(([^)\n]+)\)", replace_md_image, seg)
        # 3. Obsidian wikilinks: [[Target|Alias]] or [[Target]]
        seg = re.sub(r"(?<!!)\[\[([^\]|]+?)(?:\|([^\]]+))?\]\]", replace_wikilink, seg)
        # 4. Obsidian highlights: ==text== -> <mark>text</mark> (avoid "a == b and c == d")
        seg = re.sub(r"==(?=\S)([^=\n]*?\S)==", r"<mark>\1</mark>", seg)
        # 5. Detect existing $$...$$ inline/display math
        if re.search(r"\$\$.+?\$\$", seg):
            math_detected = True
        # 6. Convert Obsidian inline LaTeX $...$ -> $$...$$ for Chirpy/Kramdown MathJax
        def _inline_math(mm: re.Match) -> str:
            global math_detected
            inner = mm.group(1)
            # Skip obvious currency like $100
            if re.match(r"^\d+(?:[.,]\d+)?$", inner):
                return mm.group(0)
            math_detected = True
            return f"$${inner}$$"
        seg = re.sub(
            r"(?<!\\)(?<!\$)\$(?=\S)(?!\d+(?:[.,]\d+)?\s)([^$\n]*?\S)\$(?!\$)(?!\d)",
            _inline_math,
            seg,
        )
        parts[i] = seg
    return "".join(parts)

out: list[str] = []
in_fence = False
fence_char = ""
fence_len = 0
fence_in_bq = False
fence_filename: str | None = None
in_comment = False
in_math_block = False
active_callout: str | None = None      # e.g. "prompt-danger"
in_collapsible = False                 # True when inside <details markdown="1">

def close_callout_if_active():
    global active_callout, in_collapsible
    if active_callout:
        while out and out[-1].strip() == ">":
            out.pop()
        out.append(f"{{: .{active_callout} }}")
        active_callout = None
    if in_collapsible:
        while out and out[-1].strip() == "":
            out.pop()
        out.append("")
        out.append("</details>")
        in_collapsible = False

def is_empty_bullet(s: str) -> bool:
    return bool(re.match(r"^[ \t]*([-*+]|\d+\.)[ \t]*$", s))

for line in body_lines:
    # Handle multi-line Obsidian comments %% ... %% outside fences
    if not in_fence and in_comment:
        if "%%" in line:
            after = line.split("%%", 1)[1]
            in_comment = False
            if after.strip() == "":
                continue
            line = after
        else:
            continue

    # If inside a fenced code block
    if in_fence:
        if fence_in_bq:
            bq_m = re.match(r"^>[ \t]?(.*)$", line)
            if not bq_m:
                # Blockquote ended without closing fence -> close fence first
                close_p = "" if in_collapsible else "> "
                out.append(f"{close_p}{fence_char * fence_len}")
                if fence_filename:
                    out.append(f'{close_p}{{: file="{fence_filename}" }}')
                    fence_filename = None
                in_fence = False
                fence_in_bq = False
                close_callout_if_active()
                # Fall through to process current line normally
            else:
                inner = bq_m.group(1)
                if re.match(rf"^[ \t]{{0,3}}{re.escape(fence_char)}{{{fence_len},}}[ \t]*$", inner):
                    close_p = "" if in_collapsible else "> "
                    out.append(f"{close_p}{fence_char * fence_len}")
                    if fence_filename:
                        out.append(f'{close_p}{{: file="{fence_filename}" }}')
                        fence_filename = None
                    in_fence = False
                    fence_in_bq = False
                else:
                    if in_collapsible:
                        out.append(inner)
                    else:
                        out.append("> " + inner if inner != "" else ">")
                continue
        else:
            if re.match(rf"^[ \t]{{0,3}}{re.escape(fence_char)}{{{fence_len},}}[ \t]*$", line):
                out.append(fence_char * fence_len)
                if fence_filename:
                    out.append(f'{{: file="{fence_filename}" }}')
                    fence_filename = None
                in_fence = False
            else:
                out.append(line)
            continue

    # Outside code fence: strip inline/multi-line %% comments (ignore %% inside inline `code`)
    if "%%" in line:
        parts_c = re.split(r"(`+[^`]+`+)", line)
        new_parts = []
        opened_multiline = False
        for idx_p, part in enumerate(parts_c):
            if idx_p % 2 == 1:
                new_parts.append(part)
            else:
                stripped = re.sub(r"%%.*?%%", "", part)
                if "%%" in stripped:
                    new_parts.append(stripped.split("%%", 1)[0])
                    opened_multiline = True
                    break
                new_parts.append(stripped)
        rebuilt = "".join(new_parts)
        if opened_multiline:
            in_comment = True
            if rebuilt.strip() == "":
                continue
            line = rebuilt
        else:
            if rebuilt.strip() == "":
                continue
            line = rebuilt

    # Detect multi-line display math $$ ... $$
    if re.match(r"^[ \t]*\$\$[ \t]*$", line):
        math_detected = True
        if not in_math_block:
            if out and out[-1].strip() != "":
                out.append("")
            out.append("$$")
            in_math_block = True
        else:
            out.append("$$")
            in_math_block = False
        continue
    if in_math_block:
        out.append(line)
        continue

    # Detect blockquote prefix
    bq_m = re.match(r"^>[ \t]?(.*)$", line)
    is_bq = bq_m is not None
    content = bq_m.group(1) if is_bq else line

    # If we were in a callout/collapsible and left the blockquote, close it
    if (active_callout or in_collapsible) and not is_bq:
        close_callout_if_active()

    # Check for Obsidian callout start: > [!type][+-]? Optional Title
    if is_bq and not active_callout and not in_collapsible:
        cm = re.match(r"^\[!([A-Za-z0-9_-]+)\]([+-])?[ \t]*(.*)$", content)
        if cm:
            ctype = cm.group(1).lower()
            fold = cm.group(2)
            ctitle = cm.group(3).strip() or cm.group(1).capitalize()
            if fold == "-":
                in_collapsible = True
                if out and out[-1].strip() != "":
                    out.append("")
                out.append('<details markdown="1">')
                out.append(f"<summary>{ctitle}</summary>")
                out.append("")
            else:
                active_callout = CALLOUT_MAP.get(ctype, "prompt-info")
                out.append(f"> **{ctitle}**")
                out.append(">")
            continue

    # Handle nested callout header inside an active blockquote (e.g. >> [!tip] Sub)
    if is_bq and (active_callout or in_collapsible):
        nested_cm = re.match(r"^>[ \t]*\[!([A-Za-z0-9_-]+)\][+-]?[ \t]*(.*)$", content)
        if nested_cm:
            ntitle = nested_cm.group(2).strip() or nested_cm.group(1).capitalize()
            if in_collapsible:
                out.append(f"> **{ntitle}**")
                out.append(">")
            else:
                out.append(f"> > **{ntitle}**")
                out.append("> >")
            continue

    # Check for fenced code block opener (``` or ~~~); ignore single-line inline ```code```
    fm_fence = re.match(r"^([ \t]{0,3})(`{3,}|~{3,})(.*)$", content)
    if fm_fence and (fm_fence.group(2) not in fm_fence.group(3)):
        indent, fence, rest = fm_fence.group(1), fm_fence.group(2), fm_fence.group(3).strip()
        fence_char = fence[0]
        fence_len = len(fence)
        in_fence = True
        fence_in_bq = is_bq

        if is_bq and not in_collapsible:
            if out and out[-1].startswith(">") and out[-1].strip() != ">":
                out.append(">")
            prefix = "> "
        else:
            # Remove empty bullet right before code block (breaks Kramdown)
            while out and is_empty_bullet(out[-1]):
                out.pop()
            if out and out[-1].strip() != "":
                out.append("")
            prefix = ""

        valid_lang, lang, fence_filename = parse_fence_info(rest)
        if valid_lang:
            out.append(f"{prefix}{fence}{lang}")
        else:
            # Text accidentally placed on the same line as ``` -> move to next line
            fence_filename = None
            out.append(f"{prefix}{fence}plaintext")
            out.append(f"{prefix}{rest}")
        continue

    # Normal line (or blockquote/collapsible line)
    if is_bq and in_collapsible:
        transformed = transform_inline(content)
        if out and re.match(r"^(`{3,}|~{3,})$", out[-1]) and transformed.strip() != "":
            out.append("")
        out.append(transformed)
    elif is_bq:
        transformed = transform_inline(content)
        if out and re.match(r"^> (`{3,}|~{3,})$", out[-1]) and transformed.strip() != "":
            out.append(">")
        elif (
            active_callout
            and out
            and out[-1].startswith("> ")
            and not out[-1].startswith("> **")
            and not out[-1].startswith("> ```")
            and not out[-1].startswith("> ~~~")
            and transformed.strip() != ""
        ):
            if not out[-1].endswith("  "):
                out[-1] = out[-1].rstrip() + "  "
        out.append("> " + transformed if transformed != "" else ">")
    else:
        if out and (re.match(r"^(`{3,}|~{3,})$", out[-1]) or out[-1] == "$$") and line.strip() != "":
            out.append("")
        out.append(transform_inline(line))

# Close any unclosed fence or callout at EOF
if in_fence:
    close_p = "> " if (fence_in_bq and not in_collapsible) else ""
    out.append(f"{close_p}{fence_char * fence_len}")
    if fence_filename:
        out.append(f'{close_p}{{: file="{fence_filename}" }}')
        fence_filename = None
close_callout_if_active()

# Auto-detect interactive terminal sessions (-> console) & protect Liquid syntax ({{ / {%) in code blocks
SHELL_LANGS = {"bash", "sh", "shell", "zsh"}
PROMPT_RE = re.compile(r"^(?:[A-Za-z0-9_.-]+@[A-Za-z0-9_.~-]+:[^\s]*[$#]\s+|[$]\s+\S|\(gdb\)\s+|pwndbg>\s+|gef➤\s+)")
final_out: list[str] = []
idx = 0
while idx < len(out):
    ln = out[idx]
    m_open = re.match(r"^(>[ \t]?)?(`{3,}|~{3,})([^`~]*)$", ln)
    if m_open:
        bq_p = m_open.group(1) or ""
        f_tok = m_open.group(2)
        f_lang = m_open.group(3).strip()
        f_ch = f_tok[0]
        f_ln = len(f_tok)
        block = [ln]
        idx += 1
        while idx < len(out):
            block.append(out[idx])
            chk = out[idx][len(bq_p):] if bq_p and out[idx].startswith(bq_p) else out[idx]
            if re.match(rf"^[ \t]{{0,3}}{re.escape(f_ch)}{{{f_ln},}}[ \t]*$", chk):
                idx += 1
                break
            idx += 1
        if f_lang.lower() in SHELL_LANGS and len(block) > 2:
            inner_lines = [
                (l[len(bq_p):] if bq_p and l.startswith(bq_p) else l)
                for l in block[1:-1]
            ]
            if any(PROMPT_RE.match(l) for l in inner_lines):
                block[0] = f"{bq_p}{f_tok}console"
        joined = "\n".join(block)
        if ("{{" in joined or "{%" in joined) and "{% raw %}" not in joined:
            final_out.append(f"{bq_p}{{% raw %}}")
            final_out.extend(block)
            final_out.append(f"{bq_p}{{% endraw %}}")
        else:
            final_out.extend(block)
    else:
        final_out.append(ln)
        idx += 1
out = final_out

# Auto-enable math: true in front matter when LaTeX math is detected
if math_detected and not has_math_key:
    extra_lines.append("math: true")

def fmt_yaml_list(items: list[str]) -> str:
    formatted = []
    for item in items:
        if re.search(r'[:#\[\]{},&*?|>!%@`"\'\\]', item):
            escaped = item.replace("\\", "\\\\").replace('"', '\\"')
            formatted.append(f'"{escaped}"')
        else:
            formatted.append(item)
    return "[" + ", ".join(formatted) + "]"

os.makedirs(posts_dir, exist_ok=True)
with open(dest_abs, "w", encoding="utf-8") as df:
    df.write("---\n")
    df.write(f'title: "{title_yaml}"\n')
    df.write(f"date: {date_val}\n")
    df.write(f"categories: {fmt_yaml_list(final_cats)}\n")
    df.write(f"tags: {fmt_yaml_list(final_tags)}\n")
    for el in extra_lines:
        df.write(f"{el}\n")
    df.write("---\n\n")
    df.write("\n".join(out).rstrip() + "\n")

with open(meta_path, "w", encoding="utf-8") as mf:
    mf.write(f"{title}\n")
    mf.write(f"{dest_rel}\n")
    mf.write(f"{'update' if existed_before else 'add'}\n")
    mf.write(f"{len(copied_images)}\n")
PYEOF

title=$(sed -n '1p' "$meta_file")
dest=$(sed -n '2p' "$meta_file")
action=$(sed -n '3p' "$meta_file")
img_count=$(sed -n '4p' "$meta_file")

if [ "$action" = "update" ]; then
  echo "Updated: $dest"
  commit_msg="Update post: $title"
else
  echo "Created: $dest"
  commit_msg="Add post: $title"
fi
[ "$img_count" -gt 0 ] && echo "Copied $img_count image(s) into assets/img/posts/."

# --- publish ---
git add _posts assets
if git diff --cached --quiet; then
  echo "No changes to commit."
else
  git commit -m "$commit_msg" >/dev/null
  if [ -z "$NO_PUSH" ]; then
    git pull --rebase --autostash -q
    git push -q
    echo "Pushed. Blog will update in ~1 minute."
  else
    echo "NO_PUSH set: committed locally, not pushed."
  fi
fi
