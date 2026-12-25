#!/usr/bin/env ruby
# frozen_string_literal: true

# Sync post publish date with exact GitHub commit timestamp (down to the second)
# AFTER front matter is read (:site, :post_read), then re-sort site.posts.docs
# so pagination, home page, and archives all reflect exact GitHub upload order.

require 'time'

Jekyll::Hooks.register :site, :post_read do |site|
  site.posts.docs.each do |post|
    added_date = `git log --diff-filter=A --follow --format="%cI" -- "#{post.path}"`.lines.last&.strip
    if added_date.nil? || added_date.empty?
      added_date = `git log --reverse --format="%cI" -- "#{post.path}"`.lines.first&.strip
    end

    if added_date && !added_date.empty?
      begin
        # Clamp to site.time so minor clock skew doesn't cause Jekyll (future: false) to skip writing the post
        post.data['date'] = [Time.parse(added_date), site.time].min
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

  site.posts.docs.sort!
end
