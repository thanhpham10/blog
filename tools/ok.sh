#!/usr/bin/env bash
# Publish an existing Markdown file as a blog post.
#
# Usage: tools/ok.sh <file.md> [categories] [tags]
# Ex:    tools/ok.sh ~/wu/sqli.md "CTF,PicoCTF" "web,sqli"
#
# What it does:
#   1. Adds/updates the front matter (title, date, categories, tags)
#   2. Copies the file to _posts/YYYY-MM-DD-slug.md (keeps original file)
#   3. git add + commit + push  (blog auto-deploys)
# Set NO_PUSH=1 to skip the push.
set -e
cd "$(dirname "$0")/.."

src="${1:?Missing file. Usage: tools/ok.sh <file.md> [categories] [tags]}"
cats="${2:-CTF}"
tags="${3:-}"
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
[ -f "$src" ] || { echo "File not found: $src"; exit 1; }
src=$(realpath "$src")

base=$(basename "$src" .md)
now_date=$(date '+%F')
now_full=$(date '+%F %T %z')

# --- split & convert front matter + body (Obsidian -> Chirpy/Kramdown) ---
parsed_file=$(mktemp)
trap 'rm -f "$parsed_file"' EXIT

python3 - "$src" "$base" "$now_full" "$now_date" "$cats" "$tags" > "$parsed_file" <<'PYEOF'
import re
import sys

src_path, base, now_full, now_date, cats_arg, tags_arg = sys.argv[1:7]

with open(src_path, "r", encoding="utf-8", errors="replace") as f:
    raw = f.read()

# Normalize Windows line endings and non-breaking spaces
raw = raw.replace("\r\n", "\n").replace("\r", "\n").replace("\u00a0", " ")
lines = raw.split("\n")

# --- 1. Split front matter / body ---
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

# Parse front matter fields and filter out multi-line title/date/categories/tags
title = ""
date_val = ""
extra_lines = []
skip_keys = {"title", "date", "categories", "tags"}
skipping = False

for line in fm_lines:
    m = re.match(r"^([A-Za-z0-9_-]+):[ \t]*(.*)$", line)
    if m:
        key, val = m.group(1), m.group(2).strip()
        val_unquoted = re.sub(r'^"(.*)"$', r"\1", re.sub(r"^'(.*)'$", r"\1", val))
        if key == "title" and not title:
            title = val_unquoted
        elif key == "date" and not date_val:
            date_val = val_unquoted
        if key in skip_keys:
            skipping = True
        else:
            skipping = False
            extra_lines.append(line)
    elif skipping and (re.match(r"^[ \t]+", line) or line.strip() == ""):
        # Continuation of a skipped multi-line key (e.g. "  - ctf/writeup")
        continue
    else:
        skipping = False
        if line.strip():
            extra_lines.append(line)

# If no title in front matter -> use first "# Heading", else file name
if not title:
    for idx, line in enumerate(body_lines):
        if line.startswith("# "):
            title = line[2:].strip()
            body_lines.pop(idx)
            break
    if not title:
        title = base

title = title.replace('"', "'")
if not date_val:
    date_val = now_full

# Drop leading blank lines in body
while body_lines and body_lines[0].strip() == "":
    body_lines.pop(0)

# --- 2. Convert Obsidian Markdown -> Chirpy / Kramdown ---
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
    "assembly": "nasm",
}

def is_valid_lang(token: str) -> bool:
    if not token:
        return True
    return bool(re.match(r"^[A-Za-z0-9_+#.-]{1,25}$", token))

def transform_inline(text: str) -> str:
    # Split on inline code spans so we don't alter code inside backticks
    parts = re.split(r"(`+[^`]+`+)", text)
    for i in range(0, len(parts), 2):
        seg = parts[i]
        # Obsidian highlights: ==text== -> <mark>text</mark> (avoid matching "a == b and c == d")
        seg = re.sub(r"==(?=\S)([^=\n]*?\S)==", r"<mark>\1</mark>", seg)
        # Obsidian wikilinks (non-image): [[Target|Alias]] -> Alias, [[Target]] -> Target
        seg = re.sub(r"(?<!!)\[\[([^\]|]+)\|([^\]]+)\]\]", r"\2", seg)
        seg = re.sub(r"(?<!!)\[\[([^\]]+)\]\]", r"\1", seg)
        parts[i] = seg
    return "".join(parts)

out = []
in_fence = False
fence_char = ""
fence_len = 0
fence_in_bq = False
in_comment = False
active_callout = None  # e.g. "prompt-danger"

def close_callout_if_active():
    global active_callout
    if active_callout:
        while out and out[-1].strip() == ">":
            out.pop()
        out.append(f"{{: .{active_callout} }}")
        active_callout = None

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
                out.append(f"> {fence_char * fence_len}")
                in_fence = False
                fence_in_bq = False
                close_callout_if_active()
                # Fall through to process current line normally
            else:
                inner = bq_m.group(1)
                if re.match(rf"^[ \t]{{0,3}}{re.escape(fence_char)}{{{fence_len},}}[ \t]*$", inner):
                    out.append(f"> {fence_char * fence_len}")
                    in_fence = False
                    fence_in_bq = False
                else:
                    out.append("> " + inner if inner != "" else ">")
                continue
        else:
            if re.match(rf"^[ \t]{{0,3}}{re.escape(fence_char)}{{{fence_len},}}[ \t]*$", line):
                out.append(fence_char * fence_len)
                in_fence = False
            else:
                out.append(line)
            continue

    # Outside code fence: strip inline/multi-line %% comments
    if "%%" in line:
        stripped = re.sub(r"%%.*?%%", "", line)
        if "%%" in stripped:
            before = stripped.split("%%", 1)[0]
            in_comment = True
            if before.strip() == "":
                continue
            line = before
        else:
            if stripped.strip() == "":
                continue
            line = stripped

    # Detect blockquote prefix
    bq_m = re.match(r"^>[ \t]?(.*)$", line)
    is_bq = bq_m is not None
    content = bq_m.group(1) if is_bq else line

    # If we were in a callout and left the blockquote, emit Chirpy prompt class
    if active_callout and not is_bq:
        close_callout_if_active()

    # Check for Obsidian callout start: > [!type] Optional Title
    if is_bq and not active_callout:
        cm = re.match(r"^\[!([A-Za-z0-9_-]+)\][+-]?[ \t]*(.*)$", content)
        if cm:
            ctype = cm.group(1).lower()
            ctitle = cm.group(2).strip() or cm.group(1).capitalize()
            active_callout = CALLOUT_MAP.get(ctype, "prompt-info")
            out.append(f"> **{ctitle}**")
            out.append(">")
            continue

    # Check for fenced code block opener (``` or ~~~); ignore single-line inline ```code```
    fm_fence = re.match(r"^([ \t]{0,3})(`{3,}|~{3,})(.*)$", content)
    if fm_fence and (fm_fence.group(2) not in fm_fence.group(3)):
        indent, fence, rest = fm_fence.group(1), fm_fence.group(2), fm_fence.group(3).strip()
        fence_char = fence[0]
        fence_len = len(fence)
        in_fence = True
        fence_in_bq = is_bq

        if is_bq:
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

        if is_valid_lang(rest):
            lang = LANG_ALIAS.get(rest.lower(), rest) if rest else ""
            out.append(f"{prefix}{fence}{lang}")
        else:
            # Text accidentally placed on the same line as ``` -> move to next line
            out.append(f"{prefix}{fence}text")
            out.append(f"{prefix}{rest}")
        continue

    # Normal line (or normal blockquote line)
    if is_bq:
        transformed = transform_inline(content)
        # Ensure blank quote line after a closing code fence inside blockquote
        if out and re.match(r"^> (`{3,}|~{3,})$", out[-1]) and transformed.strip() != "":
            out.append(">")
        # Preserve single-newline breaks inside callouts/blockquotes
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
        # Ensure blank line after a closing code fence if next line is non-empty
        if out and re.match(r"^(`{3,}|~{3,})$", out[-1]) and line.strip() != "":
            out.append("")
        out.append(transform_inline(line))

# Close any unclosed fence or callout at EOF
if in_fence:
    out.append(("> " if fence_in_bq else "") + (fence_char * fence_len))
close_callout_if_active()

# Format categories and tags
def fmt_list(s: str) -> str:
    items = [x.strip() for x in s.split(",") if x.strip()]
    return "[" + ", ".join(items) + "]"

# Output metadata on first 2 lines for bash, then full markdown post
print(title)
print(date_val)
print("---")
print(f'title: "{title}"')
print(f"date: {date_val}")
print(f"categories: {fmt_list(cats_arg)}")
print(f"tags: {fmt_list(tags_arg)}")
for el in extra_lines:
    print(el)
print("---")
print()
print("\n".join(out).rstrip() + "\n", end="")
PYEOF

title=$(sed -n '1p' "$parsed_file")
date_val=$(sed -n '2p' "$parsed_file")

# --- file name ---
slugify() {
  printf '%s' "$1" | sed 's/đ/d/g; s/Đ/D/g' | iconv -f utf8 -t ascii//TRANSLIT 2>/dev/null \
    | tr '[:upper:]' '[:lower:]' | sed -E "s/[^a-z0-9]+/-/g; s/^-|-\$//g"
}
slug=$(slugify "$title")
[ -n "$slug" ] || slug=$(slugify "$base")
[ -n "$slug" ] || slug="post"
file_date="${date_val:0:10}"
echo "$file_date" | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' || file_date="$now_date"
dest="_posts/${file_date}-${slug}.md"
[ -e "$dest" ] && [ "$src" != "$(realpath "$dest")" ] && { echo "Already exists: $dest"; exit 1; }

# --- write post ---
mkdir -p _posts
tail -n +3 "$parsed_file" > "$dest"
echo "Created: $dest"

# --- publish ---
git add _posts assets
if git diff --cached --quiet; then
  echo "No changes to commit."
else
  git commit -m "Add post: $title" >/dev/null
  if [ -z "$NO_PUSH" ]; then
    git pull --rebase -q
    git push -q
    echo "Pushed. Blog will update in ~1 minute."
  else
    echo "NO_PUSH set: committed locally, not pushed."
  fi
fi
