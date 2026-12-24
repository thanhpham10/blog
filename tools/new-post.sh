#!/usr/bin/env bash
# Usage: tools/new-post.sh "Title" [categories] [tags]
# Ex:    tools/new-post.sh "Web - SQLi login bypass" "CTF,PicoCTF" "web,sqli"
set -e
cd "$(dirname "$0")/.."
title="${1:?Missing title. Ex: tools/new-post.sh \"Title\" \"CTF,EventName\" \"web,sqli\"}"
cats="${2:-CTF}"
tags="${3:-}"
slug=$(echo "$title" | iconv -f utf8 -t ascii//TRANSLIT 2>/dev/null | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-|-$//g')
file="_posts/$(date +%F)-${slug}.md"
[ -e "$file" ] && { echo "Already exists: $file"; exit 1; }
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

- **Name:** 
- **Event / Category:** 
- **Points:** 

## Description



## Solution



## Flag

\`\`\`
flag{...}
\`\`\`
EOF
echo "$file"
