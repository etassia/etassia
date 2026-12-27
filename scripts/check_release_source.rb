#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"

module Etassia
  # Guards the repository-owned release workflow against publishing from an
  # unchecked commit. The workflow never writes to main — the version it
  # ships arrives through a Release PR — so the only guard is that the
  # workflow source is the checked main head.
  module ReleaseSourceCheck
    REQUIRED_CHECKS = %w[fast-lane full-lane].freeze

    module_function

    def checked_main_problems(source_sha:, main_sha:, check_runs:)
      problems = []
      unless source_sha == main_sha
        problems << "workflow source #{source_sha} is not main head #{main_sha}"
      end

      REQUIRED_CHECKS.each do |name|
        next if successful_check?(check_runs, name, main_sha)

        problems << "main head #{main_sha} has no successful #{name} check"
      end
      problems
    end

    def successful_check?(check_runs, name, main_sha)
      latest = latest_check(check_runs, name, main_sha)
      latest&.values_at("status", "conclusion") == %w[completed success]
    end

    def latest_check(check_runs, name, main_sha)
      check_runs
        .select { |run| run.values_at("name", "head_sha") == [name, main_sha] }
        .max_by { |run| run.fetch("id", 0) }
    end
    private_class_method :latest_check, :successful_check?

    # Parses the small command-line interface separately from the checks.
    class CLI
      CHECKED_MAIN_USAGE =
        "usage: check_release_source.rb checked-main " \
        "SOURCE_SHA MAIN_SHA CHECKS_JSON"
      USAGE = "usage: check_release_source.rb checked-main ..."

      def initialize(arguments)
        @arguments = arguments.dup
      end

      def run
        problems = problems_for(@arguments.shift)
        return puts("release source OK") if problems.empty?

        warn(*problems.map { |problem| failure_message(problem) })
        exit 1
      end

      private

      def problems_for(mode)
        case mode
        when "checked-main" then checked_main_problems
        else abort USAGE
        end
      end

      def failure_message(problem)
        "release source check failed: #{problem}"
      end

      def checked_main_problems
        source_sha, main_sha, checks_path = @arguments
        abort CHECKED_MAIN_USAGE unless checks_path

        payload = JSON.parse(File.read(checks_path))
        ReleaseSourceCheck.checked_main_problems(
          source_sha: source_sha,
          main_sha: main_sha,
          check_runs: payload.fetch("check_runs"),
        )
      end
    end
  end
end

if __FILE__ == $PROGRAM_NAME
  Etassia::ReleaseSourceCheck::CLI.new(ARGV).run
end
