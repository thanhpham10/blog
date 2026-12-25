#!/usr/bin/env ruby
# frozen_string_literal: true

# Automatically normalize Obsidian-flavored Markdown to Chirpy/Kramdown
# during Jekyll build (:pre_render), so posts copied directly from Obsidian
# (or edited on GitHub) render cleanly without manual conversion.

module ObsidianCompat
  CALLOUT_MAP = {
    'tip' => 'prompt-tip',
    'hint' => 'prompt-tip',
    'important' => 'prompt-tip',
    'success' => 'prompt-tip',
    'check' => 'prompt-tip',
    'done' => 'prompt-tip',
    'flag' => 'prompt-tip',
    'warning' => 'prompt-warning',
    'caution' => 'prompt-warning',
    'attention' => 'prompt-warning',
    'question' => 'prompt-warning',
    'help' => 'prompt-warning',
    'faq' => 'prompt-warning',
    'danger' => 'prompt-danger',
    'error' => 'prompt-danger',
    'bug' => 'prompt-danger',
    'failure' => 'prompt-danger',
    'fail' => 'prompt-danger',
    'missing' => 'prompt-danger'
  }.freeze

  LANG_ALIAS = {
    'c++' => 'cpp', 'cxx' => 'cpp', 'cc' => 'cpp', 'hpp' => 'cpp', 'hh' => 'cpp',
    'c#' => 'csharp', 'cs' => 'csharp',
    'f#' => 'fsharp', 'fs' => 'fsharp',
    'objc' => 'objective_c', 'obj-c' => 'objective_c', 'objective-c' => 'objective_c', 'objectivec' => 'objective_c',
    'assembly' => 'nasm', 'asm' => 'nasm', 'x86' => 'nasm', 'x86asm' => 'nasm', 'x86_64' => 'nasm', 'intel' => 'nasm',
    'gdb' => 'console', 'pwndbg' => 'console', 'gef' => 'console', 'lldb' => 'console',
    'shell-session' => 'console', 'shell_session' => 'console', 'shellsession' => 'console', 'terminal' => 'console', 'term' => 'console',
    'ps' => 'powershell', 'ps1' => 'powershell', 'pwsh' => 'powershell', 'posh' => 'powershell',
    'bat' => 'batchfile', 'batch' => 'batchfile', 'cmd' => 'batchfile', 'dos' => 'batchfile', 'dosbatch' => 'batchfile',
    'py' => 'python', 'py3' => 'python', 'python3' => 'python',
    'js' => 'javascript', 'node' => 'javascript', 'nodejs' => 'javascript', 'mjs' => 'javascript', 'cjs' => 'javascript',
    'ts' => 'typescript', 'mts' => 'typescript', 'cts' => 'typescript',
    'htm' => 'html', 'xhtml' => 'html', 'svg' => 'xml', 'svelte' => 'html',
    'jsonc' => 'json', 'json5' => 'json',
    'rs' => 'rust', 'rb' => 'ruby', 'kt' => 'kotlin', 'kts' => 'kotlin', 'golang' => 'go',
    'vbnet' => 'vb', 'vb.net' => 'vb', 'pl' => 'perl',
    'yml' => 'yaml', 'dockerfile' => 'docker', 'makefile' => 'make', 'mk' => 'make',
    'env' => 'ini', 'dotenv' => 'ini', 'conf' => 'ini', 'cfg' => 'ini', 'config' => 'ini',
    'md' => 'markdown', 'mkd' => 'markdown', 'latex' => 'tex',
    'mysql' => 'sql', 'postgres' => 'sql', 'postgresql' => 'sql', 'psql' => 'sql', 'sqlite' => 'sql', 'sqlite3' => 'sql',
    'txt' => 'plaintext', 'plain' => 'plaintext', 'text' => 'plaintext', 'none' => 'plaintext',
    'no-highlight' => 'plaintext', 'nohighlight' => 'plaintext', 'output' => 'plaintext', 'log' => 'plaintext', 'raw' => 'plaintext'
  }.freeze

  def self.valid_lang?(token)
    token.empty? || /\A[A-Za-z0-9_+#.-]{1,25}\z/.match?(token)
  end

  def self.empty_bullet?(str)
    /\A[ \t]*([-*+]|\d+\.)[ \t]*\z/.match?(str)
  end

  def self.slugify(text)
    text.to_s
        .tr('đĐ', 'dD')
        .unicode_normalize(:nfkd)
        .encode('ASCII', invalid: :replace, undef: :replace, replace: '')
        .downcase
        .gsub(/[^a-z0-9]+/, '-')
        .gsub(/\A-+|-+\z/, '')
  end

  def self.build_post_index(site)
    return {} unless site && site.respond_to?(:posts) && site.posts

    index = {}
    site.posts.docs.each do |doc|
      stem = File.basename(doc.path, File.extname(doc.path))
      slug = stem.sub(/\A\d{4}-\d{2}-\d{2}-/, '')
      index[slug.downcase] = stem
      index[stem.downcase] = stem
      title = doc.data['title'].to_s.strip
      unless title.empty?
        index[title.downcase] = stem
        ts = slugify(title)
        index[ts] = stem unless ts.empty?
      end
    end
    index
  end

  def self.transform_inline(text, post_index, state)
    # Split on inline code spans so code inside backticks is untouched
    parts = text.split(/(`+[^`]+`+)/)
    parts.each_with_index do |seg, idx|
      next if idx.odd?

      # 1. Obsidian wikilinks: [[Target|Alias]] or [[Target]] (skip ![[embeds]])
      seg = seg.gsub(/(?<!!)\[\[([^\]|]+?)(?:\|([^\]]+))?\]\]/) do
        raw_target = Regexp.last_match(1).to_s.strip
        alias_text = Regexp.last_match(2).to_s.strip
        if raw_target.include?('#')
          page_part, anchor_part = raw_target.split('#', 2)
          page_part = page_part.strip
          anchor = anchor_part.strip.empty? ? '' : "##{slugify(anchor_part)}"
        else
          page_part = raw_target
          anchor = ''
        end
        display = alias_text.empty? ? (page_part.empty? ? raw_target.sub(/\A#+/, '') : page_part) : alias_text
        if page_part.empty? && !anchor.empty?
          "[#{display}](#{anchor})"
        else
          matched = post_index[page_part.downcase] || post_index[slugify(page_part)]
          matched ? "[#{display}]({% post_url #{matched} %}#{anchor})" : display
        end
      end

      # 2. Obsidian highlights: ==text== -> <mark>text</mark>
      seg = seg.gsub(/==(?=\S)([^=\n]*?\S)==/, '<mark>\1</mark>')

      # 3. Detect existing $$...$$ math
      state[:math] = true if seg.match?(/\$\$.+?\$\$/)

      # 4. Convert Obsidian inline LaTeX $...$ -> $$...$$ for Chirpy/Kramdown MathJax
      seg = seg.gsub(/(?<!\\)(?<!\$)\$(?=\S)(?!\d+(?:[.,]\d+)?\s)([^$\n]*?\S)\$(?!\$)(?!\d)/) do |m|
        inner = Regexp.last_match(1)
        if /\A\d+(?:[.,]\d+)?\z/.match?(inner)
          m
        else
          state[:math] = true
          "$$#{inner}$$"
        end
      end

      parts[idx] = seg
    end
    parts.join
  end

  def self.convert(raw, site: nil)
    text = raw.to_s.gsub("\r\n", "\n").gsub("\r", "\n").gsub("\u00a0", ' ')
    lines = text.split("\n", -1)
    post_index = build_post_index(site)

    out = []
    in_fence = false
    fence_char = ''
    fence_len = 0
    fence_in_bq = false
    in_comment = false
    in_math_block = false
    active_callout = nil
    in_collapsible = false
    state = { math: false }

    close_callout = lambda do
      if active_callout
        out.pop while !out.empty? && out[-1].strip == '>'
        out << "{: .#{active_callout} }"
        active_callout = nil
      end
      if in_collapsible
        out.pop while !out.empty? && out[-1].strip.empty?
        out << ''
        out << '</details>'
        in_collapsible = false
      end
    end

    lines.each do |line|
      # Multi-line Obsidian comments %% ... %% outside fences
      if !in_fence && in_comment
        if line.include?('%%')
          after = line.split('%%', 2)[1]
          in_comment = false
          next if after.strip.empty?

          line = after
        else
          next
        end
      end

      # Inside a fenced code block
      if in_fence
        close_re = /\A[ \t]{0,3}#{Regexp.escape(fence_char)}{#{fence_len},}[ \t]*\z/
        if fence_in_bq
          bq_m = /\A>[ \t]?(.*)\z/.match(line)
          if bq_m.nil?
            out << (in_collapsible ? (fence_char * fence_len) : "> #{fence_char * fence_len}")
            in_fence = false
            fence_in_bq = false
            close_callout.call
            # Fall through to process current line normally
          else
            inner = bq_m[1]
            if close_re.match?(inner)
              out << (in_collapsible ? (fence_char * fence_len) : "> #{fence_char * fence_len}")
              in_fence = false
              fence_in_bq = false
            elsif in_collapsible
              out << inner
            else
              out << (inner.empty? ? '>' : "> #{inner}")
            end
            next
          end
        else
          if close_re.match?(line)
            out << (fence_char * fence_len)
            in_fence = false
          else
            out << line
          end
          next
        end
      end

      # Outside code fence: strip inline / multi-line %% comments (ignore inside `code`)
      if line.include?('%%')
        parts_c = line.split(/(`+[^`]+`+)/)
        new_parts = []
        opened_multiline = false
        parts_c.each_with_index do |part, idx_p|
          if idx_p.odd?
            new_parts << part
          else
            stripped = part.gsub(/%%.*?%%/, '')
            if stripped.include?('%%')
              new_parts << stripped.split('%%', 2)[0]
              opened_multiline = true
              break
            end
            new_parts << stripped
          end
        end
        rebuilt = new_parts.join
        if opened_multiline
          in_comment = true
          next if rebuilt.strip.empty?

          line = rebuilt
        else
          next if rebuilt.strip.empty?

          line = rebuilt
        end
      end

      # Multi-line display math $$ ... $$
      if /\A[ \t]*\$\$[ \t]*\z/.match?(line)
        state[:math] = true
        if !in_math_block
          out << '' if !out.empty? && !out[-1].strip.empty?
          out << '$$'
          in_math_block = true
        else
          out << '$$'
          in_math_block = false
        end
        next
      end
      if in_math_block
        out << line
        next
      end

      # Blockquote prefix
      bq_m = /\A>[ \t]?(.*)\z/.match(line)
      is_bq = !bq_m.nil?
      content = is_bq ? bq_m[1] : line

      close_callout.call if (active_callout || in_collapsible) && !is_bq

      # Obsidian callout opener: > [!type][+-]? Optional Title
      if is_bq && active_callout.nil? && !in_collapsible
        cm = /\A\[!([A-Za-z0-9_-]+)\]([+-])?[ \t]*(.*)\z/.match(content)
        if cm
          ctype = cm[1].downcase
          fold = cm[2]
          ctitle = cm[3].strip
          ctitle = cm[1].capitalize if ctitle.empty?
          if fold == '-'
            in_collapsible = true
            out << '' if !out.empty? && !out[-1].strip.empty?
            out << '<details markdown="1">'
            out << "<summary>#{ctitle}</summary>"
            out << ''
          else
            active_callout = CALLOUT_MAP.fetch(ctype, 'prompt-info')
            out << "> **#{ctitle}**"
            out << '>'
          end
          next
        end
      end

      # Nested callout header inside active callout
      if is_bq && (active_callout || in_collapsible)
        nested_cm = /\A>[ \t]*\[!([A-Za-z0-9_-]+)\][+-]?[ \t]*(.*)\z/.match(content)
        if nested_cm
          ntitle = nested_cm[2].strip
          ntitle = nested_cm[1].capitalize if ntitle.empty?
          if in_collapsible
            out << "> **#{ntitle}**"
            out << '>'
          else
            out << "> > **#{ntitle}**"
            out << '> >'
          end
          next
        end
      end

      # Fenced code block opener (``` or ~~~); ignore single-line inline ```code```
      fm_fence = /\A([ \t]{0,3})(`{3,}|~{3,})(.*)\z/.match(content)
      if fm_fence && !fm_fence[3].include?(fm_fence[2])
        fence = fm_fence[2]
        rest = fm_fence[3].strip
        fence_char = fence[0]
        fence_len = fence.length
        in_fence = true
        fence_in_bq = is_bq

        if is_bq && !in_collapsible
          out << '>' if !out.empty? && out[-1].start_with?('>') && out[-1].strip != '>'
          prefix = '> '
        else
          out.pop while !out.empty? && empty_bullet?(out[-1])
          out << '' if !out.empty? && !out[-1].strip.empty? && out[-1].strip != '{% raw %}'
          prefix = ''
        end

        if valid_lang?(rest)
          lower = rest.downcase
          lang = rest.empty? ? '' : LANG_ALIAS.fetch(lower, lower)
          out << "#{prefix}#{fence}#{lang}"
        else
          out << "#{prefix}#{fence}text"
          out << "#{prefix}#{rest}"
        end
        next
      end

      # Normal line
      if is_bq && in_collapsible
        transformed = transform_inline(content, post_index, state)
        out << '' if !out.empty? && /\A(`{3,}|~{3,})\z/.match?(out[-1]) && !transformed.strip.empty? && transformed.strip != '{% endraw %}'
        out << transformed
      elsif is_bq
        transformed = transform_inline(content, post_index, state)
        if !out.empty? && /\A> (`{3,}|~{3,})\z/.match?(out[-1]) && !transformed.strip.empty? && transformed.strip != '{% endraw %}'
          out << '>'
        elsif active_callout &&
              !out.empty? &&
              out[-1].start_with?('> ') &&
              !out[-1].start_with?('> **') &&
              !out[-1].start_with?('> ```') &&
              !out[-1].start_with?('> ~~~') &&
              !transformed.strip.empty?
          out[-1] = "#{out[-1].rstrip}  " unless out[-1].end_with?('  ')
        end
        out << (transformed.empty? ? '>' : "> #{transformed}")
      else
        if !out.empty? && (/\A(`{3,}|~{3,})\z/.match?(out[-1]) || out[-1] == '$$') && !line.strip.empty? && line.strip != '{% endraw %}'
          out << ''
        end
        out << transform_inline(line, post_index, state)
      end
    end

    # Close any unclosed fence or callout at EOF
    if in_fence
      out << ((fence_in_bq && !in_collapsible ? '> ' : '') + (fence_char * fence_len))
    end
    close_callout.call

    # Protect Liquid syntax ({{ or {%) inside fenced code blocks unless already wrapped,
    # and auto-switch bash/sh/shell/zsh blocks containing terminal prompts to `console`
    shell_langs = %w[bash sh shell zsh].freeze
    prompt_re = /\A(?:[A-Za-z0-9_.-]+@[A-Za-z0-9_.~-]+:[^\s]*[$#]\s+|[$]\s+\S)/
    final_out = []
    idx = 0
    while idx < out.length
      ln = out[idx]
      m_open = /\A(>[ \t]?)?(`{3,}|~{3,})([^`~]*)\z/.match(ln)
      if m_open
        bq_p = m_open[1].to_s
        f_tok = m_open[2]
        f_lang = m_open[3].to_s.strip
        f_ch = f_tok[0]
        f_ln = f_tok.length
        block = [ln]
        idx += 1
        close_re = /\A[ \t]{0,3}#{Regexp.escape(f_ch)}{#{f_ln},}[ \t]*\z/
        while idx < out.length
          cur = out[idx]
          block << cur
          chk = !bq_p.empty? && cur.start_with?(bq_p) ? cur[bq_p.length..] : cur
          idx += 1
          break if close_re.match?(chk)
        end
        if shell_langs.include?(f_lang.downcase) && block.length > 2
          inner_lines = block[1...-1].map { |l| !bq_p.empty? && l.start_with?(bq_p) ? l[bq_p.length..] : l }
          if inner_lines.any? { |l| prompt_re.match?(l) }
            block[0] = "#{bq_p}#{f_tok}console"
          end
        end
        joined = block.join("\n")
        last_non_empty = final_out.reverse.find { |l| !l.strip.empty? }
        prev_is_raw = last_non_empty && last_non_empty.strip == "#{bq_p}{% raw %}".strip
        if (joined.include?('{{') || joined.include?('{%')) && !joined.include?('{% raw %}') && !prev_is_raw
          final_out << "#{bq_p}{% raw %}"
          final_out.concat(block)
          final_out << "#{bq_p}{% endraw %}"
        else
          final_out.concat(block)
        end
      else
        final_out << ln
        idx += 1
      end
    end

    [final_out.join("\n"), state[:math]]
  end
end

if defined?(Jekyll::Hooks)
  Jekyll::Hooks.register :posts, :pre_render do |post|
    converted, math_detected = ObsidianCompat.convert(post.content, site: post.site)
    post.content = converted
    post.data['math'] = true if math_detected && post.data['math'].nil?
  end
end
