#!/usr/bin/env ruby
# frozen_string_literal: true

# Release preflight: is there a changelog entry for the version about to ship?
#
#   ruby scripts/check_changelog.rb <next_version> [CHANGELOG.md]
#     [lib/etassia/version.rb]
#
# The version that ships is the one in lib/etassia/version.rb: the release
# workflow never bumps it. A bump travels in a Release PR — version.rb, the
# CHANGELOG's `## [X.Y.Z] - YYYY-MM-DD` section and the Etassia::VERSION pin in
# spec/etassia_spec.rb, merged and checked on main.
#
# <next_version> is the release workflow's optional assertion: `skip` (its
# default) publishes version.rb as it stands; x.y.z requires version.rb to
# hold that same version; major, minor and patch are refused, because the
# workflow does not bump. pre/rc/etc are refused too, because the changelog
# must name the exact version.
#
# Releasable means: a `## [X.Y.Z] - YYYY-MM-DD` section exists for the shipped
# version and holds at least one bullet under an allowed category heading.
module Etassia
  module ChangelogCheck
    CATEGORIES = %w[Added Changed Deprecated Removed Fixed Security].freeze
    SECTION = Regexp.new(
      '\A## \[(?<version>[^\]]+)\]' \
      '(?: - (?<date>\d{4}-\d{2}-\d{2}))?\s*\z',
    )
    BUMPS = %w[major minor patch].freeze

    module_function

    # The shipped version is version.rb's. A dispatch may only assert it, so a
    # stale dispatch stops here instead of shipping something nobody merged.
    def target_version(next_version, current)
      return current if [nil, "", "skip"].include?(next_version)
      return current if next_version == current

      invalid_request!(next_version, current)
    end

    def invalid_request!(next_version, current)
      if BUMPS.include?(next_version)
        raise ArgumentError,
              "next_version #{next_version.inspect} would bump the version: " \
              "a bump travels in a Release PR, and the workflow publishes " \
              "lib/etassia/version.rb as it stands"
      end

      raise ArgumentError, "next_version #{next_version.inspect} must be " \
                           "skip or the version in version.rb (#{current})"
    end
    private_class_method :invalid_request!

    # Returns a list of problems; empty means releasable.
    def problems(changelog, version)
      section = section_lines(changelog, version)
      return missing_section(version) unless section

      problems = []
      problems << "section [#{version}] has no date" unless section[:dated]
      problems << missing_entry(version) unless entry?(section[:lines])
      problems
    end

    def missing_section(version)
      ["no `## [#{version}] - YYYY-MM-DD` section in the changelog"]
    end

    def missing_entry(version)
      "section [#{version}] has no bullet under #{CATEGORIES.join(', ')}"
    end

    def section_lines(changelog, version)
      lines = changelog.lines.map(&:chomp)
      start = lines.index { |l| SECTION.match(l)&.[](:version) == version }
      return nil unless start

      {
        lines: following_section_lines(lines, start),
        dated: !SECTION.match(lines[start])[:date].nil?,
      }
    end

    def following_section_lines(lines, start)
      rest = lines[(start + 1)..]
      stop = rest.index { |line| line.start_with?("## ") } || rest.size
      rest.first(stop)
    end
    private_class_method :following_section_lines

    def entry?(lines)
      category = nil
      lines.any? do |line|
        heading = line[/\A### (.+?)\s*\z/, 1]
        category = heading if heading
        !heading && CATEGORIES.include?(category) && line.match?(/\A[-*] \S/)
      end
    end

    def current_version(path)
      version = File.read(path)[/VERSION = ['"]([^'"]+)['"]/, 1]
      raise ArgumentError, "no VERSION in #{path}" unless version

      version
    end
  end
end

if __FILE__ == $PROGRAM_NAME
  next_version, changelog_path, version_path = ARGV
  unless next_version
    abort "usage: check_changelog.rb <next_version> [CHANGELOG.md] [version.rb]"
  end

  begin
    current = Etassia::ChangelogCheck.current_version(
      version_path || "lib/etassia/version.rb",
    )
    target = Etassia::ChangelogCheck.target_version(next_version, current)
    found = Etassia::ChangelogCheck.problems(
      File.read(changelog_path || "CHANGELOG.md"), target
    )
  rescue ArgumentError, SystemCallError => e
    abort "changelog check failed: #{e.message}"
  end

  if found.empty?
    puts "changelog OK for #{target}"
  else
    warn(*found.map { |p| "changelog check failed: #{p}" })
    exit 1
  end
end
