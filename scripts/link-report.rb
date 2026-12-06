#!/usr/bin/env ruby
# Turns lychee's JSON output into the "Link Checker Report" issue body: a readable list in the
# markdown shape lychee-action writes, then the same links as JSON in a fenced block for tools.
# Prints the number of broken links.
# Usage: ruby scripts/link-report.rb lychee/out.json lychee/issue.md

require "json"
require "time"

input, output = ARGV.fetch(0), ARGV.fetch(1)
report = JSON.parse(File.read(input))
root = "file://#{ENV.fetch("GITHUB_WORKSPACE", Dir.pwd)}"

links = []
{ "error_map" => "ERR", "timeout_map" => "TIMEOUT" }.each do |key, fallback|
  (report[key] || {}).each do |path, entries|
    entries.each do |entry|
      status = entry["status"] || {}
      code = status["code"]
      url = entry["url"].to_s
      # A missing local file comes back as an absolute file:// URL; show it from the site root.
      url = url.delete_prefix(root) if url.start_with?(root)
      span = entry["span"] || {}
      links << {
        "path" => path.delete_prefix("./"),
        "url" => url,
        "status" => code ? code.to_s : fallback,
        "detail" => (status["text"] || status["details"]).to_s.gsub(/\s+/, " ").strip,
        "line" => span["line"],
        "column" => span["column"],
      }.compact
    end
  end
end
links.sort_by! { |l| [l["path"], l["line"] || 0, l["column"] || 0] }

body = +"# Link Checker Report\n\n"
run = ENV["RUN_URL"]
summary = links.empty? ? "No broken links" : "#{links.size} broken #{links.size == 1 ? "link" : "links"}"
body << "#{summary} in #{report["total"]} checked#{run ? " ([run](#{run}))" : ""}.\n"

unless links.empty?
  body << "\n## Errors per input\n"
  links.group_by { |l| [l["status"] == "TIMEOUT" ? "Timeouts" : "Errors", l["path"]] }.each do |(kind, path), group|
    body << "\n### #{kind} in #{path}\n\n"
    group.each do |l|
      at = l["line"] ? " (at #{l["line"]}#{l["column"] ? ":#{l["column"]}" : ""})" : ""
      body << "* [#{l["status"]}] <#{l["url"]}>#{at} | #{l["detail"]}\n"
    end
  end
end

body << "\n<details><summary>Machine-readable report</summary>\n\n"
body << "```json\n#{JSON.generate({ "version" => 1, "checked_at" => Time.now.utc.iso8601, "total" => report["total"], "links" => links })}\n```\n\n</details>\n"

File.write(output, body)
puts links.size
