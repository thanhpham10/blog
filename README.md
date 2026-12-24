<!-- # thanhpham10 blog

CTF writeup blog — Jekyll + [Chirpy](https://github.com/cotes2020/jekyll-theme-chirpy), deployed on GitHub Pages: https://thanhpham10.github.io/blog

## Run locally
```bash
bundle config set --local path vendor/bundle
bundle install
bundle exec jekyll s     # http://127.0.0.1:4000/blog/
```

## Publish a post
Write a `.md` file anywhere, then:
```bash
tools/new-post.sh <file.md> "<categories>" "<tags>"
# e.g.
tools/new-post.sh ~/wu/sqli.md "CTF,PicoCTF" "web,sqli"
```
It adds the front matter, renames the file to `_posts/YYYY-MM-DD-slug.md`, then commits and pushes (blog auto-deploys).
Images go in `assets/img/` (commit them before or together with the post).

## Comments
Uses Giscus (GitHub Discussions). Install the app: https://github.com/apps/giscus for the `blog` repo.
