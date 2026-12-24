<!-- # thanhpham10 blog

CTF writeup blog — Jekyll + [Chirpy](https://github.com/cotes2020/jekyll-theme-chirpy), deployed on GitHub Pages: https://thanhpham10.github.io/blog

## Run locally
```bash
bundle config set --local path vendor/bundle
bundle install
bundle exec jekyll s     # http://127.0.0.1:4000/blog/
```

## New post
Quick: `tools/new-post.sh "Title" "CTF,EventName" "web,sqli"` (creates a file from the writeup template).

Or manually:
Create file `_posts/YYYY-MM-DD-ten-bai.md`:
```yaml
---
title: Title
date: 2026-12-24 10:00:00 +0700
categories: [CTF, EventName]
tags: [web, sqli]
---
```
Put images in `assets/img/`. Pushing to `main` auto-deploys.

## Comments
Uses Giscus (GitHub Discussions). Install the app: https://github.com/apps/giscus for the `blog` repo. -->
