<!-- # thanhpham10 blog

Blog CTF writeup — Jekyll + [Chirpy](https://github.com/cotes2020/jekyll-theme-chirpy), deploy lên GitHub Pages: https://thanhpham10.github.io/blog

## Chạy local
```bash
bundle config set --local path vendor/bundle
bundle install
bundle exec jekyll s     # http://127.0.0.1:4000/blog/
```

## Viết bài mới
Nhanh: `tools/new-post.sh "Tên bài" "CTF,TenGiai" "web,sqli"` (tạo file với template WU sẵn).

Hoặc thủ công:
Tạo file `_posts/YYYY-MM-DD-ten-bai.md`:
```yaml
---
title: Tên bài
date: 2026-12-24 10:00:00 +0700
categories: [CTF, TenGiai]
tags: [web, sqli]
---
```
Ảnh để trong `assets/img/`. Push lên `main` là tự deploy.

## Comments
Dùng Giscus (GitHub Discussions). Cần cài app: https://github.com/apps/giscus cho repo `blog`. -->
