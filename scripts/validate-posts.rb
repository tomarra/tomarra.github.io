#!/usr/bin/env ruby
# Checks every post's filename, front matter and image references, and prints GitHub annotations
# for what's wrong. Exits non-zero when any error is found. Masthead writes posts by these rules;
# this holds posts edited by hand or on github.com to them too.
# Usage: ruby scripts/validate-posts.rb [post ...]   (default: every file in _posts/)

require "date"
require "time"
require "yaml"

LAYOUTS = %w[post link_post micro].freeze
DESCRIPTION_LIMIT = 160 # head.html truncates the meta description here
IMAGE_REF = %r{(?:\{\{\s*site\.baseurl\s*\}\})?/images/posts/([^)\s"'?#]+)}

$errors = 0

# Jekyll reads `date` in the site's timezone; a time with an offset moves into it first.
SITE_ZONE = (YAML.safe_load(File.read("_config.yml")) || {})["timezone"]

# The calendar day Jekyll builds for a front-matter date such as `2026-12-03`,
# `2026-12-03 14:32:00` or `2026-12-03 20:32:00 -0600`.
def written_day(text)
  ymd = text.match(/\A(\d{4})-(\d{1,2})-(\d{1,2})/)
  return text unless ymd
  unless text =~ /\d{2}:\d{2}(:\d{2})?(\.\d+)?\s*(Z|[+-]\d{2}:?\d{2})\z/
    return format("%04d-%02d-%02d", *ymd.captures.map(&:to_i))
  end
  time = Time.parse(text)
  return time.strftime("%Y-%m-%d") unless SITE_ZONE
  saved = ENV["TZ"]
  begin
    ENV["TZ"] = SITE_ZONE
    time.getlocal.strftime("%Y-%m-%d")
  ensure
    ENV["TZ"] = saved
  end
end

def annotate(level, path, line, message)
  $errors += 1 if level == :error
  location = line ? "file=#{path},line=#{line}" : "file=#{path}"
  puts "::#{level} #{location}::#{message}"
end

posts = ARGV.empty? ? Dir["_posts/*"].sort : ARGV
posts.each do |path|
  name = File.basename(path)
  match = name.match(/\A(\d{4})-(\d{2})-(\d{2})-(.+)\.(md|markdown)\z/)
  unless match
    annotate(:error, path, nil, "Post filenames are YYYY-MM-DD-Slug.md")
    next
  end

  text = File.read(path)
  lines = text.lines
  front_end = lines[1..]&.index { |l| l.chomp == "---" }
  unless lines.first&.chomp == "---" && front_end
    annotate(:error, path, 1, "Missing front matter between --- lines")
    next
  end
  front_text = lines[1..front_end].join
  key_line = ->(key) { (lines[1..front_end].index { |l| l.start_with?("#{key}:") } || -1) + 2 }

  begin
    front = YAML.safe_load(front_text, permitted_classes: [Date, Time]) || {}
  rescue Psych::Exception => e
    annotate(:error, path, 2, "Front matter isn't valid YAML: #{e.message}")
    next
  end

  layout = front["layout"]
  unless LAYOUTS.include?(layout)
    annotate(:error, path, key_line.("layout"), "layout must be one of #{LAYOUTS.join(", ")} (found #{layout.inspect})")
  end

  raw_date = lines[1..front_end].find { |l| l.start_with?("date:") }&.delete_prefix("date:")&.strip&.delete('"\'')
  if raw_date.nil? || raw_date.empty?
    annotate(:error, path, nil, "date is missing")
  else
    day = written_day(raw_date)
    file_day = "#{match[1]}-#{match[2]}-#{match[3]}"
    if day != file_day
      annotate(:error, path, key_line.("date"),
               "date (#{day}) doesn't match the filename's #{file_day}; Jekyll builds the URL from date")
    end
  end

  if %w[post link_post].include?(layout) && front["title"].to_s.strip.empty?
    annotate(:error, path, nil, "title is missing")
  end
  if layout == "link_post" && front["link_url"].to_s.strip.empty?
    annotate(:error, path, nil, "link_url is missing")
  end

  tags = front["tags"]
  if tags.nil? || tags.to_s.strip.empty?
    annotate(:error, path, nil, "tags is missing")
  else
    words = tags.is_a?(Array) ? tags.map(&:to_s) : tags.to_s.split
    upper = words.reject { |t| t == t.downcase }
    annotate(:error, path, key_line.("tags"), "Tags are lowercase: #{upper.join(", ")}") unless upper.empty?
  end

  description = front["description"].to_s
  if description.length > DESCRIPTION_LIMIT
    annotate(:warning, path, key_line.("description"),
             "description is #{description.length} characters; search results and cards cut it at #{DESCRIPTION_LIMIT}")
  end

  if (image = front["image"]) && !image.to_s.empty?
    if image.to_s.include?("/")
      annotate(:error, path, key_line.("image"), "image is a bare filename in images/posts/ (found #{image})")
    elsif !File.exist?(File.join("images/posts", image.to_s))
      annotate(:error, path, key_line.("image"), "images/posts/#{image} doesn't exist")
    end
  end

  lines.each_with_index do |line, index|
    next if index <= front_end + 1
    line.scan(IMAGE_REF) do |(file)|
      next if File.exist?(File.join("images/posts", file))
      annotate(:error, path, index + 1, "images/posts/#{file} doesn't exist")
    end
  end
end

exit($errors.zero? ? 0 : 1)
