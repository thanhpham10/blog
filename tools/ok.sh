#!/usr/bin/env bash
# Publish an existing Markdown file as a blog post.
#
# Usage: tools/ok.sh <file.md> [categories] [tags]
# Ex:    tools/ok.sh ~/wu/sqli.md "CTF,PicoCTF" "web,sqli"
#
# What it does:
#   1. Adds/updates the front matter (title, date, categories, tags)
#   2. Renames + moves the file to _posts/YYYY-MM-DD-slug.md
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

# --- split existing front matter / body ---
if [ "$(head -n1 "$src")" = "---" ]; then
  end=$(awk 'NR>1 && /^---[ \t]*$/ {print NR; exit}' "$src")
  [ -n "$end" ] || { echo "Front matter is not closed with ---"; exit 1; }
  fm=$(sed -n "2,$((end-1))p" "$src")
  body=$(sed -n "$((end+1)),\$p" "$src")
else
  fm=""
  body=$(cat "$src")
fi

get() { printf '%s\n' "$fm" | sed -n "s/^$1:[[:space:]]*//p" | head -n1 | sed -E 's/^"(.*)"$/\1/; s/^'"'"'(.*)'"'"'$/\1/'; }

title=$(get title)
date_val=$(get date)

# no title in front matter -> use first "# Heading", else file name
if [ -z "$title" ]; then
  h1=$(printf '%s\n' "$body" | grep -m1 -E '^# ' || true)
  if [ -n "$h1" ]; then
    title="${h1#\# }"
    body=$(printf '%s\n' "$body" | awk 'BEGIN{d=0} !d && /^# /{d=1; next} {print}')
  else
    title="$base"
  fi
fi
title="${title//\"/\'}"
[ -n "$date_val" ] || date_val="$now_full"
body=$(printf '%s\n' "$body" | sed '/./,$!d')   # drop leading blank lines

# keep any other front matter lines (image, math, pin, ...)
extra=$(printf '%s\n' "$fm" | grep -vE '^(title|date|categories|tags):' | grep -v '^[[:space:]]*$' || true)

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
tmp=$(mktemp)
{
  echo "---"
  echo "title: \"$title\""
  echo "date: $date_val"
  echo "categories: [${cats//,/, }]"
  echo "tags: [${tags//,/, }]"
  [ -n "$extra" ] && echo "$extra"
  echo "---"
  echo
  printf '%s\n' "$body"
} > "$tmp"
[ "$src" = "$(realpath "$dest")" ] || rm -f "$src"
mv "$tmp" "$dest"
echo "Created: $dest"

# --- publish ---
git add _posts assets
git commit -m "Add post: $title" >/dev/null
if [ -z "$NO_PUSH" ]; then
  git pull --rebase -q
  git push -q
  echo "Pushed. Blog will update in ~1 minute."
else
  echo "NO_PUSH set: committed locally, not pushed."
fi
