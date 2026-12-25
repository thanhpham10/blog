#!/usr/bin/env ruby
# frozen_string_literal: true

# Sync post publish date with exact GitHub commit timestamp (down to the second)
# and record last_modified_at for updated posts.

require 'time'

Jekyll::Hooks.register :posts, :post_init do |post|
  # Exact timestamp when the post was first added to git
  added_date = `git log --diff-filter=A --follow --format="%cI" -- "#{post.path}"`.lines.last&.strip
  added_date = `git log --reverse --format="%cI" -- "#{post.path}"`.lines.first&.strip if added_date.nil? || added_date.empty?

  if added_date && !added_date.empty?
    begin
      post.data['date'] = Time.parse(added_date)
    rescue ArgumentError
      # Keep front matter date if parsing fails
    end
  end

  commit_num = `git rev-list --count HEAD -- "#{post.path}"`
  if commit_num.to_i > 1
    lastmod_date = `git log -1 --pretty="%ad" --date=iso -- "#{post.path}"`.strip
    post.data['last_modified_at'] = lastmod_date unless lastmod_date.empty?
  end
end
