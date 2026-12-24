#!/usr/bin/env bash
# Dùng: tools/new-post.sh "Tên bài" [categories] [tags]
# VD:   tools/new-post.sh "Web - SQLi login bypass" "CTF,PicoCTF" "web,sqli"
set -e
cd "$(dirname "$0")/.."
title="${1:?Thiếu tên bài. VD: tools/new-post.sh \"Tên bài\" \"CTF,TenGiai\" \"web,sqli\"}"
cats="${2:-CTF}"
tags="${3:-}"
slug=$(echo "$title" | iconv -f utf8 -t ascii//TRANSLIT 2>/dev/null | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-|-$//g')
file="_posts/$(date +%F)-${slug}.md"
[ -e "$file" ] && { echo "Đã tồn tại: $file"; exit 1; }
cat > "$file" <<EOF
---
title: "$title"
date: $(date '+%F %T %z')
categories: [${cats//,/, }]
tags: [${tags//,/, }]
toc: true
comments: true
---

## Challenge

- **Tên:** 
- **Giải / Category:** 
- **Điểm:** 

## Mô tả



## Lời giải



## Flag

\`\`\`
flag{...}
\`\`\`
EOF
echo "$file"
