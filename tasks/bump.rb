# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "date"
require "open3"
require_relative "changelog"
require_relative "gem_version"

# Bumps one gem's version and commits the release.
#
# A gem's version lives in five files besides its CHANGELOG: version.rb,
# which the gemspec reads; the crate's Cargo.toml and the gem's Cargo.lock,
# which spell it Cargo's way; the root Gemfile.lock, which records the
# path gem; and the gem's README, whose install line names the release tag.
# Editing them by hand, one is always missed. This bump rewrites
# them all, releases the CHANGELOG's Unreleased entries, and commits
# <tt>chore(arboard): release 0.1.0.pre.2</tt>, a scoped Conventional
# Commit, so <tt>git log -- gems/arboard</tt> shows it. A patch release of a
# gem whose folder changed since its last release commit may have no entries
# under Unreleased, and writes its dated heading with none (#check_empty_release!). It runs no gate:
# the pre-push hook runs the gate on the release commit when it is pushed,
# and a bump that ran it first would give one changeset two runs.
# Tagging that commit is a separate step (Release#tag!).
#
# Following ratatui_ruby-devtools 0.4.1's bump workflow
# (<tt>lib/ratatui_ruby/devtools/tasks/bump/bump_workflow.rb</tt>), it bumps
# only on a clean trunk. That workflow also cuts a release branch for each
# minor version from 1.0 on; Ferro does not: a gem at 1.0.0 or later releases
# from trunk as a 0.x gem does, and a release branch is cut from a tag only
# when a released version needs a fix trunk cannot ship (<tt>repository.md</tt>,
# "Versions and releases"). Whether a gem may be 1.0.0 is the maintainer's
# approval, which this task does not stand in for. A prerelease is an opt-in
# preview of a coming release, so the first public versions are plain 0.x
# releases, and a dotted
# <tt>0.1.0.pre.4</tt> is released as <tt>0.1.0</tt> with a bump and no label
# (AGENTS.md, "Committing").
#
# Versions are written as SemVer, <tt>1.0.0-beta.1</tt>, in version.rb, the
# CHANGELOG, and the tag; Gemfile.lock holds RubyGems' form,
# <tt>1.0.0.pre.beta.1</tt> (GemVersion).
class Bump
  # Raised when the bump must not proceed; the message says why.
  class Failure < StandardError; end

  # The footer AGENTS.md asks every commit to end with.
  FOOTER = <<~FOOTER.chomp
    Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
  FOOTER

  # Where version.rb writes the version.
  VERSION = /(?<=VERSION = ")[^"]+(?=")/

  # [root] The repository root.
  # [gem] The FerroGem to bump.
  # [date] The release date for the CHANGELOG.
  def initialize(root:, gem:, date: Date.today)
    @root = root
    @gem = gem
    @date = date
  end

  # The version the gem has now.
  def current
    GemVersion.parse(File.read(path(@gem.version_file))[VERSION] || raise(Failure, "#{@gem.version_file} has no VERSION"))
  end

  # Bumps to the version the block returns, given the current one.
  def run!
    preflight!
    from = current
    target = yield(from)
    check_target!(from, target)
    commit!(from, target)
  rescue Changelog::Failure, ArgumentError => e
    raise Failure, e.message
  end

  # Releases the version the gem has now, without moving it.
  #
  # A new gem starts at <tt>0.1.0</tt> with its changes under Unreleased.
  # #run! only moves forward, so without this the first release would skip
  # to <tt>0.1.1</tt>. Releasing the current version is safe only while nobody has it,
  # so this refuses when the gem's tag exists here or on origin (asking
  # origin, so a missing remote is a failure, not a pass), when the
  # CHANGELOG already has the version's section, or when a later version is
  # already tagged here or in the CHANGELOG.
  def release_current!
    preflight!
    version = current
    check_unreleased!(version)
    check_target!(nil, version)
    commit!(version, version)
  rescue Changelog::Failure, ArgumentError => e
    raise Failure, e.message
  end

  # The release commit's message: a scoped Conventional Commit subject, a
  # short prose body, and the footer AGENTS.md asks for.
  #
  # +entries+ is false for a release whose CHANGELOG had none to move.
  def commit_message(target, entries: true)
    moved = if entries
      "The entries that were under Unreleased in its CHANGELOG are now the #{target} section, dated #{@date.iso8601}"
    else
      "Its CHANGELOG has no entries to move, since nothing the gem's callers reach changed, so the #{target} " \
        "section, dated #{@date.iso8601}, lists none"
    end
    <<~MESSAGE
      chore(#{@gem.short_name}): release #{target}

      #{wrap("Release #{@gem.name} #{target}. #{moved}, and version.rb, the crate's Cargo.toml, its Cargo.lock, the " \
        "root Gemfile.lock, and the README's install line name #{target}. Tag it with " \
        "rake release:#{@gem.short_name}:tag.")}

      #{FOOTER}
    MESSAGE
  end

  # Writes +target+ over +from+ and commits the release.
  private def commit!(from, target)
    entries = changelog.entries?
    check_empty_release!(from, target) unless entries
    edit(from, target)
    git("add", "--", *files)
    git("commit", "--quiet", "--message", commit_message(target, entries:))
    target
  end

  # Refuses a release with no CHANGELOG entries unless it is a patch of a
  # gem whose folder changed since its last release commit: a change a
  # caller cannot reach is not in the CHANGELOG, but a gem's README and RDoc
  # ship only in a release. No entry says what broke or what was added, so
  # no other level may have none, and a release of nothing helps nobody.
  private def check_empty_release!(from, target)
    reason = if target != from.next(:patch)
      "only a patch release may have none"
    elsif (release = last_release_commit).nil?
      "#{@gem.dir} has no release commit to compare with"
    elsif git("log", "--format=%H", "#{release}..HEAD", "--", @gem.dir).empty?
      "#{@gem.dir} has not changed since its release commit"
    end
    raise Failure, "#{File.join(@gem.dir, @gem.changelog)} has nothing under Unreleased to release, and #{reason}" if reason
  end

  # The newest commit that changed the gem's folder and has a release
  # commit's subject, whatever version it released, or nil.
  private def last_release_commit
    git("log", "--format=%H %s", "--", @gem.dir).lines.map { |line| line.chomp.split(" ", 2) }
      .find { |_, subject| subject.start_with?("chore(#{@gem.short_name}): release ") }&.first
  end

  private def changelog
    Changelog.new(path(@gem.changelog), tag_prefix: @gem.tag_prefix)
  end

  # Rewrites every file, or none: the tree was clean, so a failure part way
  # restores what was written.
  private def edit(from, target)
    changelog.release(target, date: @date, allow_empty: true)
    write_versions(from, target)
  rescue Failure, Changelog::Failure
    git("checkout", "--", *files)
    raise
  end

  # +text+ wrapped at 72 columns, as commit bodies are.
  private def wrap(text)
    text.gsub(/(.{1,72})(?:\s+|\z)/, "\\1\n").chomp
  end

  private def preflight!
    branch = git("rev-parse", "--abbrev-ref", "HEAD").strip
    check_detached_head! if branch == "HEAD"
    raise Failure, "bump on trunk, not #{branch}" unless branch == "trunk" || branch == "HEAD"
    raise Failure, "commit or stash your changes first" unless git("status", "--porcelain").empty?
  end

  # A worktree cannot check out trunk while the main clone has it, so its
  # HEAD is detached (AGENTS.md, Committing). That is trunk's tip, where a
  # release is cut, only when it is the commit origin's trunk names now.
  private def check_detached_head!
    git("fetch", "--quiet", "origin", "refs/heads/trunk")
    return if git("rev-parse", "HEAD") == git("rev-parse", "FETCH_HEAD")

    raise Failure, "bump on trunk's tip: this detached HEAD is not origin's trunk; fetch and check out origin/trunk"
  end

  # Refuses a +version+ anyone could already have.
  private def check_unreleased!(version)
    tag = "#{@gem.tag_prefix}#{version}"
    _, status = Open3.capture2e("git", "rev-parse", "--quiet", "--verify", "refs/tags/#{tag}", chdir: @root)
    raise Failure, "#{tag} already exists, so #{version} is released; bump past it" if status.success?
    unless git("ls-remote", "--tags", "origin", "refs/tags/#{tag}").empty?
      raise Failure, "origin already has #{tag}, so #{version} is released; bump past it"
    end
    if changelog.released?(version)
      raise Failure, "#{File.join(@gem.dir, @gem.changelog)} already has a #{version} section; bump past it"
    end

    newest = released_versions.max
    raise Failure, "#{version} is below #{newest}, which is released; bump past it" if newest && newest > version
  end

  # The versions the gem's local tags and CHANGELOG sections name.
  private def released_versions
    tags = git("tag", "--list", "#{@gem.tag_prefix}*").lines.map { |line| line.strip.delete_prefix(@gem.tag_prefix) }
    sections = File.read(path(@gem.changelog)).scan(/^## \[([^\]]+)\]/).flatten - ["Unreleased"]
    (tags + sections).filter_map do |text|
      GemVersion.parse(text)
    rescue ArgumentError
      nil
    end
  end

  # Refuses a +target+ that does not follow +from+ (+nil+ when the version
  # stays).
  private def check_target!(from, target)
    raise Failure, "#{target} does not come after #{from}" if from && !(target > from)
  end

  private def write_versions(from, target)
    rewrite(@gem.version_file, VERSION, target.to_s, "VERSION")
    manifest = File.join(@gem.crate, "Cargo.toml")
    rewrite(manifest, /^version = "#{Regexp.escape(from.cargo)}"$/, %(version = "#{target.cargo}"), "version #{from.cargo}")
    rewrite("Cargo.lock", /^(name = "#{Regexp.escape(@gem.extension_name)}"\nversion = )"#{Regexp.escape(from.cargo)}"$/,
      %(\\1"#{target.cargo}"), "#{@gem.extension_name} #{from.cargo}")
    gemfile_lock = File.join(@root, "Gemfile.lock")
    text = File.read(gemfile_lock)
    pattern = /^(\s+#{Regexp.escape(@gem.name)}) \(#{Regexp.escape(from.rubygems)}\)$/
    raise Failure, "Gemfile.lock does not list #{@gem.name} #{from.rubygems}" unless text.match?(pattern)

    File.write(gemfile_lock, text.gsub(pattern, "\\1 (#{target.rubygems})"))
    write_readme(target)
  end

  # Points each of the gem's own release tags in its README, the install
  # line's and the release page's, and each of its gem file names, at
  # +target+. Fails when it names no tag: a README that tells a user how to
  # install the gem names the tag.
  private def write_readme(target)
    file = path(@gem.readme)
    text = File.read(file)
    unless text.match?(@gem.readme_tag)
      raise Failure, "#{File.join(@gem.dir, @gem.readme)} has no #{@gem.tag_prefix}X.Y.Z; its install line names the release tag"
    end

    text = text.gsub(@gem.readme_tag, "#{@gem.tag_prefix}#{target}")
    File.write(file, text.gsub(@gem.readme_gem_file) { |file_name| file_name.sub(Regexp.last_match(1), target.rubygems) })
  end

  # Replaces +pattern+ in the gem's file at +relative+, failing when the
  # file does not hold +what+.
  private def rewrite(relative, pattern, replacement, what)
    file = path(relative)
    text = File.read(file)
    raise Failure, "#{File.join(@gem.dir, relative)} has no #{what}; keep it equal to the gem's version" unless text.match?(pattern)

    File.write(file, text.sub(pattern, replacement))
  end

  private def files
    [@gem.version_file, @gem.changelog, @gem.readme, File.join(@gem.crate, "Cargo.toml"), "Cargo.lock"]
      .map { |relative| File.join(@gem.dir, relative) } + ["Gemfile.lock"]
  end

  private def path(relative)
    File.join(@root, @gem.dir, relative)
  end

  private def git(*arguments)
    output, status = Open3.capture2e("git", *arguments, chdir: @root)
    raise Failure, "git #{arguments.join(' ')} failed: #{output}" unless status.success?

    output
  end
end
