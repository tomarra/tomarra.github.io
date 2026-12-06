#!/usr/bin/env ruby
# Turns the errors in a `jekyll build` log into GitHub annotations, so a failed Validate Build
# names the file and line instead of only "Process completed with exit code 1".
# Usage: ruby scripts/annotate-build-errors.rb build.log

root = Dir.pwd + "/"

# Lines before the content Liquid sees: the front matter, both `---` lines, and the blank lines
# after it, which Jekyll's front-matter match also swallows.
def front_matter_lines(path)
  lines = File.readlines(path)
  return 0 unless lines.first&.chomp == "---"
  closing = lines[1..].index { |l| l.chomp == "---" }
  return 0 unless closing
  count = closing + 2
  count += 1 while lines[count]&.strip&.empty?
  count
rescue StandardError
  0
end

def escape(text)
  text.gsub("%", "%25").gsub("\r", "%0D").gsub("\n", "%0A")
end

found = 0
File.foreach(ARGV.fetch(0)) do |raw|
  line = raw.gsub(/\e\[[\d;]*m/, "").strip
  path = nil
  number = nil
  message = nil

  if (m = line.match(/Liquid Exception: (.*) in (\S+)\z/))
    message, path = m[1], m[2].delete_prefix(root)
    # Liquid counts lines from the end of the front matter.
    if (n = message[/\(line (\d+)\)/, 1])
      number = n.to_i + front_matter_lines(path)
    end
  elsif (m = line.match(/YAML Exception reading (\S+?): (.*)\z/))
    path, message = m[1].delete_prefix(root), m[2]
    # YAML counts lines from the first line after the opening `---`.
    number = message[/at line (\d+)/, 1]&.to_i&.+(1)
  elsif (m = line.match(/\A(?:\S+ )?(?:Error|Exception):\s*(.+)\z/))
    message = m[1]
  else
    next
  end

  props = []
  props << "file=#{path}" if path
  props << "line=#{number}" if number
  puts "::error #{props.join(",")}::#{escape(message)}".sub("::error ::", "::error::")
  found += 1
end

puts "::error::The Jekyll build failed; see the log for details." if found.zero?
