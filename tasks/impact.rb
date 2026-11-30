# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "open3"

# What a push can affect, from the files it changes, and so which of the
# gate's checks the pre-push hook runs (doc/contributors/design/gate.md, "What a push can affect").
#
# The whole gate checks all of Ferro's gems, which takes minutes, and a
# push to a busy trunk that takes minutes to check is often refused
# because trunk moved meanwhile. Each gem is its own Cargo workspace,
# gemspec, and Steep target, and no gem requires another, so a change
# inside one gem's folder can break only that gem's checks and the ones
# that read the whole repository. The tooling, the bundle, the pins, and
# CI are what every check runs on, so a change to any of them, or to a
# path no rule here names, runs every check.
#
# CI runs every check on every commit after the push, so what the
# selection leaves out is still checked, on a commit that already landed.
class Impact
  # Each check the gate runs, in its order, by the task the Rakefile's
  # default task names, with the tasks that stand in for it when the gate
  # checks only some gems: a name with <tt>%s</tt> once for each selected
  # gem's short name, and any other name once, since it reads the whole
  # repository. The Rakefile builds the gate from these keys, so a check
  # added to the gate is split by gem here or run whole, never dropped.
  CHECKS = {
    "compile:strict" => %w[compile:strict:%s],
    "test" => %w[test:tooling test:%s],
    "rubocop" => %w[rubocop:changed],
    "steep" => %w[steep:%s steep:no_untyped],
    "lint:rbs" => %w[steep:no_untyped rbs:validate:%s rbs:parity:%s],
    "rdoc:check" => %w[rdoc:check],
    "docs:placement" => %w[docs:placement:%s],
    "docs:visibility" => %w[docs:visibility:%s],
    "reuse:lint" => %w[reuse:lint],
    "lint:rust" => %w[rust:%s rust:no_allows],
    "pins:check" => %w[pins:check],
    "package:check" => %w[package:check:%s],
  }.freeze

  # The tasks every push runs, whichever gems it changes.
  WHOLE = CHECKS.values.flatten.uniq.grep_v(/%s/).freeze

  # Paths that no check reads but the tooling's tests, RuboCop, and REUSE,
  # which every push runs: the documents and the agents' skills.
  DOCUMENTS = [
    %r{\Adoc/},
    %r{\A\.agents/},
    %r{\A\.claude/},
    /\A(?:README|AGENTS|CLAUDE|CONTRIBUTING|SECURITY)\.md\z/,
  ].freeze

  # The paths that changed between +base+ and +head+ in the repository at
  # +chdir+, as an Impact on +gems+. With no base, a base that is not a
  # commit there, or one +head+ does not descend from, the diff cannot
  # show everything the push changes, so the Impact runs every check.
  def self.between(base, gems:, head: "HEAD", chdir: Dir.pwd)
    return new(paths: [], gems:, reason: "the push replaces no commit on the remote") if base.to_s.empty?

    short = base[0, 12]
    _, found = Open3.capture2e("git", "rev-parse", "--verify", "--quiet", "#{base}^{commit}", chdir:)
    return new(paths: [], gems:, reason: "#{short}, which the push replaces, is not a commit here") unless found.success?

    _, descends = Open3.capture2e("git", "merge-base", "--is-ancestor", base, head, chdir:)
    return new(paths: [], gems:, reason: "#{head} does not build on #{short}, which the push replaces") unless descends.success?

    listed, status = Open3.capture2e("git", "diff", "--name-only", "--no-renames", "-z", base, head, chdir:)
    raise "git diff #{base} #{head} failed: #{listed}" unless status.success?

    new(paths: listed.split("\0"), gems:, base:)
  end

  # The paths changed, relative to the repository.
  attr_reader :paths

  # Why every check runs, or +nil+ when the gate selects gems.
  attr_reader :reason

  # [paths] The changed paths, relative to the repository, as git names
  #   them.
  # [gems] Every gem, in the gate's order; each has a +short_name+ and a
  #   +dir+.
  # [reason] Why every check runs, whatever the paths, if it does.
  # [base] The commit the paths changed since, for #description.
  def initialize(paths:, gems:, reason: nil, base: nil)
    @paths = paths
    @all = gems
    @base = base
    @reason = reason || paths.lazy.filter_map { |path| shared(path) }.first
  end

  # Whether the gate runs every check.
  def full?
    !reason.nil?
  end

  # The gems the paths are in, in the gate's order, whose checks the gate
  # runs unless it runs every check.
  def gems
    @all.select { |gem| paths.any? { |path| path.start_with?("#{gem.dir}/") } }
  end

  # The tasks the gate runs, in order: +default+, the whole gate, or each
  # check cut to the selected gems.
  def tasks
    full? ? %w[default] : expand(CHECKS.values.flatten)
  end

  # The tasks that run the tests alone, which is what +rake test+ runs for
  # the whole repository.
  def test_tasks
    full? ? %w[test] : expand(CHECKS.fetch("test"))
  end

  # RuboCop's arguments for the changed files that exist under +root+,
  # limited to those a whole run inspects; none when there are none, since
  # RuboCop with no files inspects every file.
  def rubocop_arguments(root = Dir.pwd)
    files = paths.select { |path| File.file?(File.join(root, path)) }
    files.empty? ? [] : ["--force-exclusion", "--only-recognized-file-types", *files]
  end

  # One line that says what the gate runs, and why.
  def description
    return "every check, since #{reason}" if full?

    since = @base ? " since #{@base[0, 12]}" : ""
    checked = gems.empty? ? "no gem" : gems.map(&:short_name).join(" and ")
    "the checks of #{checked}, and the repository's, for #{paths.size} file(s) changed#{since}"
  end

  # Why +path+ runs every check, or +nil+ if it does not.
  private def shared(path)
    gem = @all.find { |each| path.start_with?("#{each.dir}/") }
    if gem
      "#{path} is a crate #{gem.dir} vendors, as every gem does" if path.start_with?("#{gem.dir}/vendor/")
    elsif DOCUMENTS.none? { |pattern| pattern.match?(path) }
      "#{path} changed, and it is in no gem's folder"
    end
  end

  private def expand(templates)
    templates.flat_map { |name| name.include?("%s") ? gems.map { |gem| format(name, gem.short_name) } : [name] }.uniq
  end
end
