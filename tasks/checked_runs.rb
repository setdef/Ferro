# frozen_string_literal: true

require "json"
require "open3"
require_relative "ferro_gems"
require_relative "impact"
require_relative "macos_checks"

# The runs on trunk that checked each gem and passed, read from the
# artifacts they keep, and so what a CI run on trunk checks
# (docs/contributors/design/gate.md, "What a trunk run checks").
#
# Once a run on trunk has passed every job that checks a gem, its package
# job keeps an artifact whose name says which gems it checked in full:
# +checked+ and the hex of a bitmap of their record numbers
# (FerroGem#record_number), as <tt>checked 5</tt> for those numbered 0 and
# 2. The next run's choose_gems job lists the
# repository's newest artifacts from GitHub's API, and this takes, for
# each gem, the newest commit the run builds on among the commits of the
# runs whose artifacts list it: the gem's base. A gem with none gets
# every check.
class CheckedRuns
  # The first word of a record's name; the gems' bitmap follows.
  PREFIX = "checked"

  # A bitmap as a record's name holds it.
  BITMAP = /\A\h+\z/

  # The branch whose runs keep records.
  BRANCH = "trunk"

  # [listing] What GitHub's API answers for a repository's artifacts,
  #   parsed: a Hash whose +artifacts+ each have a +name+, +expired+, and a
  #   +workflow_run+ with its +head_branch+, +head_sha+,
  #   +head_repository_id+, and +repository_id+.
  def initialize(listing)
    @records = listing.fetch("artifacts", []).filter_map do |artifact|
      prefix, bitmap, *rest = artifact.fetch("name").split
      run = artifact["workflow_run"]
      next unless prefix == PREFIX && bitmap&.match?(BITMAP) && rest.empty? && run && !artifact["expired"]
      next unless run["head_branch"] == BRANCH && run["head_repository_id"] == run["repository_id"]

      [run.fetch("head_sha"), bitmap.to_i(16)]
    end
  end

  # The bitmap of +gems+ for the name of their record, in hex, or empty
  # for none. GitHub takes an artifact name of at most 256 characters,
  # which the short names of every gem pass, and the hex of a thousand
  # bits doesn't.
  def self.record(gems)
    gems.empty? ? "" : gems.sum { |gem| 1 << gem.record_number }.to_s(16)
  end

  # Each gem's base, by its short name: the newest commit +head+ builds on
  # whose run checked the gem. A gem no such run checked has none.
  def bases(gems:, head: "HEAD", chdir: Dir.pwd)
    history, status = Open3.capture2e("git", "rev-list", "--topo-order", head, chdir:)
    raise "git rev-list #{head} failed: #{history}" unless status.success?

    order = history.split.each_with_index.to_h
    gems.filter_map do |gem|
      commits = @records.filter_map { |sha, checked| sha if checked[gem.record_number] == 1 && order.key?(sha) }
      [gem.short_name, commits.min_by { |sha| order.fetch(sha) }] unless commits.empty?
    end.to_h
  end

  # What the run checks, for the choose_gems job's outputs: +bases+, the
  # argument the gate's tasks take; +checked+, the gems every check runs
  # for, which the run records once it passes; +wayland+, those whose tests
  # run and can reach a display server (FerroGem#display), so run again under
  # Wayland; and +built+, those whose precompiled gems it builds, each a list
  # of short names; +record+, the bitmap of +checked+ for the name of the
  # run's record (CheckedRuns.record); +macos+, whether the run calls for
  # a check only macOS can show (MacosChecks), and so for a macOS runner.
  # +summary+ says why.
  def outputs(gems:, head: "HEAD", chdir: Dir.pwd)
    argument = Impact.bases_argument(bases(gems:, head:, chdir:))
    impact = Impact.for(argument, gems:, head:, chdir:)
    {
      "bases" => argument,
      "checked" => impact.checked_gems,
      "wayland" => impact.tested_gems.select(&:display),
      "built" => impact.precompiled_gems,
    }.transform_values { |value| value.is_a?(String) ? value : value.map(&:short_name).join(" ") }
      .merge("record" => self.class.record(impact.checked_gems), "macos" => MacosChecks.new(impact, gems:).any?.to_s,
        "summary" => impact.description)
  end
end

# ruby tasks/checked_runs.rb LISTING... prints the outputs for the
# LISTINGs, each a file of GitHub's answer for one page, or for no records
# without one, one name=value line each, as GITHUB_OUTPUT takes them.
if $PROGRAM_NAME == __FILE__
  artifacts = ARGV.flat_map { |listing| JSON.parse(File.read(listing)).fetch("artifacts") }
  CheckedRuns.new({ "artifacts" => artifacts }).outputs(gems: FERRO_GEMS).each { |name, value| puts "#{name}=#{value}" }
end
