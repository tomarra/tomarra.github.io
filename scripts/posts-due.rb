#!/usr/bin/env ruby
# Prints "publish=true" when a post's date and time fell within the last few hours, so the hourly
# scheduled deploy only rebuilds when a future-dated post has come due. Jekyll leaves posts dated
# in the future out of the build (`future: false`), so a rebuild is what publishes them.
# Usage: ruby scripts/posts-due.rb [hours]   (default 3: covers late or skipped scheduled runs)

require "time"
require "yaml"

window = (ARGV[0] || 3).to_f * 3600
zone = (YAML.safe_load(File.read("_config.yml")) || {})["timezone"]
ENV["TZ"] = zone if zone # a date without an offset is read in the site's timezone, as Jekyll does
now = Time.now

due = Dir["_posts/*"].sort.select do |path|
  front = File.read(path)[/\A---\s*\n(.*?)\n---/m, 1].to_s
  raw = front[/^date:\s*["']?([^"'\n]+)/, 1]
  next false unless raw
  begin
    time = Time.parse(raw.strip)
  rescue ArgumentError
    next false
  end
  time <= now && time > now - window
end

due.each { |path| puts "Due: #{path}" }
puts "publish=#{!due.empty?}"
