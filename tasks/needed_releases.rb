# frozen_string_literal: true

require "open3"
require "yaml"
require_relative "changelog"
require_relative "gem_version"
require_relative "../vendor/patched_crates"

# Whether each gem's next release requires releases of the gems it needs
# that ship the code it was checked with, and says so when the release it
# requires moves (docs/contributors/design/repository.md, "A gem another
# gem requires at its exact version").
#
# A gem that uses another gem's copy of a crate, as ferro-rb_sys uses
# ferro-std's std, requires that gem at the exact version its needs.yml
# lists. The gate checks the gem against the other gem's files in the
# working tree, and the gem's users install the other gem's release. Cutter
# releases a gem from a passing run on trunk when its CHANGELOG lists
# something new, and writes the version it releases into each needs.yml
# that lists the gem, in its version commit before the release; it writes
# nothing into the CHANGELOG of a gem whose needs.yml it changes.
#
# So #problems answers a sentence that says what to do for each problem:
#
# - for a needed gem whose code changed since its latest release, or whose
#   next release would require other releases than that one did, while its
#   CHANGELOG lists nothing new, since Cutter releases none of that;
# - for a gem whose CHANGELOG lists something new, so that Cutter releases
#   it, when a gem it needs has no release of the version it would require
#   and lists nothing new either;
# - for a gem whose CHANGELOG lists something new, when its next release
#   would require another release of a gem it needs than its latest
#   release did, and no new entry says so.
#
# It reads releases from the tags of the clone, the commits HEAD descends
# from, and a gem's next version from its CHANGELOG by Cutter's rules
# (Cutter's docs/explanation/versions.md).
class NeededReleases
  # The files and folders of a gem whose files its release ships as code,
  # relative to the gem, beside its gemspec and the patched crates it takes.
  # The README, the CHANGELOG, the signatures, and the license texts are
  # documents, which a release of a needed gem need not wait for.
  CODE = %w[lib ext Cargo.toml Cargo.lock].freeze

  # The version Cutter picks for a release after +latest+, a GemVersion,
  # with the new +entries+, Changelog::Entry values: a breaking entry raises
  # the major number, or the minor before 1.0.0; from 1.0.0 on, an entry
  # under Added, Changed, or Deprecated raises the minor number; and any
  # other raises the patch (Cutter's docs/explanation/versions.md, "The
  # rules").
  def self.version_after(latest, entries)
    major, minor, patch = latest.to_gem_version.segments.first(3)
    breaking = entries.any?(&:breaking?)
    if major.zero? then GemVersion.parse(breaking ? "0.#{minor + 1}.0" : "0.#{minor}.#{patch + 1}")
    elsif breaking then GemVersion.parse("#{major + 1}.0.0")
    elsif entries.any? { |entry| %w[Added Changed Deprecated].include?(entry.heading) } then GemVersion.parse("#{major}.#{minor + 1}.0")
    else GemVersion.parse("#{major}.#{minor}.#{patch + 1}")
    end
  end

  # [root] The repository's root, a git checkout with the tags of the
  #   gems' releases.
  # [gems] The FerroGems of the repository.
  def initialize(root:, gems:)
    @root = root
    @gems = gems
    @releases = Hash.new { |releases, gem| releases[gem] = NextRelease.new(root:, gem:) }
  end

  # Each problem, as a sentence that says what to do, or none.
  def problems
    needing = @gems.reject { |gem| needs(gem).empty? }
    needed = needing.flat_map { |gem| needs(gem) }.uniq
    needed.flat_map { |gem| unreleased(gem, needing.select { |each| needs(each).include?(gem) }) } +
      needing.flat_map { |gem| missing_releases(gem) + unsaid_moves(gem) }
  end

  # The gems +gem+ requires at their exact versions, by its needs.yml.
  private def needs(gem)
    @releases[gem].needs.keys.map { |name| @gems.find { |each| each.name == name } || raise("#{gem.name} needs #{name}, no gem here") }
  end

  # What +gem+, which the gems +needing+ need, changed since its latest
  # release, when Cutter would release none of it.
  private def unreleased(gem, needing)
    release = @releases[gem]
    return [] if release.latest.nil? || release.new?

    names = needing.map(&:name).join(" and ")
    changed = release.changed_code.map do |path|
      "#{path} differs from #{release.tag}'s, and #{changelog(gem)} lists nothing new, so the next release of " \
        "#{names} would run on #{gem.name} #{release.latest} without the change: add an entry to #{changelog(gem)} for it"
    end
    changed + moves(gem).map do |needed, was, now|
      "#{gem.name}'s next release would require #{needed.name} #{now}, where #{release.tag} requires #{was || 'none'}, " \
        "and #{changelog(gem)} lists nothing new, so the next release of #{names} would require #{gem.name} " \
        "#{release.latest}, and with it #{needed.name} #{was || 'none'}: add an entry to #{changelog(gem)} that says it " \
        "requires #{needed.name} #{now}"
    end
  end

  # The gems +gem+ needs, when Cutter would release it, whose versions it
  # would require have no release and none to come.
  private def missing_releases(gem)
    return [] unless @releases[gem].new?

    needs(gem).filter_map do |needed|
      release = @releases[needed]
      next if release.new? || release.released?(release.version)

      "#{gem.name}'s next release would require #{needed.name} #{release.version}, which has no release, and " \
        "#{changelog(needed)} lists nothing new, so Cutter would not release it: add an entry to #{changelog(needed)}"
    end
  end

  # The moves of +gem+'s requirements, when Cutter would release it, that
  # no new entry of its CHANGELOG says.
  private def unsaid_moves(gem)
    release = @releases[gem]
    return [] unless release.new?

    moves(gem).filter_map do |needed, was, now|
      named = /(?<![\w-])#{Regexp.escape(needed.name)} #{Regexp.escape(now.to_s)}(?![\w-]|\.\w)/
      next if release.entries.any? { |entry| entry.text.match?(named) }

      "#{gem.name}'s next release would require #{needed.name} #{now}, where #{release.tag} requires " \
        "#{was || 'none'}, and no new entry in #{changelog(gem)} says so: add one that does, such as " \
        "\"Requires #{needed.name} #{now}.\""
    end
  end

  # Each gem +gem+ needs whose version its next release would require
  # differs from the one its latest release requires: the gem, the version
  # the latest release requires or nil, and the version the next would.
  # A gem with no release has nothing to compare with.
  private def moves(gem)
    release = @releases[gem]
    return [] if release.latest.nil?

    before = release.needs(at: release.tag)
    needs(gem).filter_map do |needed|
      now = @releases[needed].version
      was = before[needed.name]
      [needed, was, now] unless was == now
    end
  end

  private def changelog(gem)
    File.join(gem.dir, gem.changelog)
  end

  # One gem's latest release and the release that Cutter would make of it
  # next, read from the clone's tags, the gem's CHANGELOG, and its
  # version.rb.
  class NextRelease
    # [root] The repository's root.
    # [gem] The FerroGem.
    def initialize(root:, gem:)
      @root = root
      @gem = gem
    end

    # The highest version of the gem tagged on a commit HEAD descends from,
    # or nil before its first release.
    def latest
      tagged.max
    end

    # The tag of #latest, or nil.
    def tag
      "#{@gem.tag_prefix}#{latest}" if latest
    end

    # Whether +version+, a GemVersion, is tagged on a commit HEAD descends
    # from.
    def released?(version)
      tagged.include?(version)
    end

    # The entries under Unreleased that Cutter counts as new since #latest:
    # every entry, when the CHANGELOG has a section for #latest or there is
    # no release, and otherwise those left once the entries under Unreleased
    # at #tag are taken away, one for one, as before Cutter records a
    # release.
    def entries
      @entries ||= begin
        changelog = Changelog.read(path(@gem.changelog))
        listed = changelog.unreleased_entries
        if latest && !changelog.released?(latest)
          Changelog.new(show(@gem.changelog, tag).to_s).unreleased_entries.each do |entry|
            index = listed.index(entry)
            listed.delete_at(index) if index
          end
        end
        listed
      end
    end

    # Whether Cutter would release the gem: its CHANGELOG lists something
    # new.
    def new?
      !entries.empty?
    end

    # The version of the gem's next release, or #written when its CHANGELOG
    # lists nothing new: #written when there is no release before it, or
    # once Cutter's version commit, or a person, has raised version.rb
    # above #latest, and otherwise the version Cutter picks after #latest
    # (NeededReleases.version_after).
    def version
      return written if !new? || latest.nil? || written > latest

      NeededReleases.version_after(latest, entries)
    end

    # The version version.rb states.
    def written
      GemVersion.parse(File.read(path(@gem.version_file))[/(?<=VERSION = ")[^"]+(?=")/])
    end

    # The version of each gem the gem requires at its exact version, by name,
    # as its needs.yml lists them in the working tree, or in the commit
    # +at+, where a gem with no needs.yml requires none.
    def needs(at: nil)
      text = at ? show(needs_file, at) : (File.read(path(needs_file)) if File.file?(path(needs_file)))
      (text ? YAML.safe_load(text) : {}).transform_values { |version| GemVersion.parse(version) }
    end

    # The files of the gem's code that differ from #tag's, relative to the
    # root, leaving out its needs.yml, whose versions #needs compares.
    def changed_code
      paths = [@gem.gemspec_path, *CODE.map { |each| File.join(@gem.dir, each) }, *PatchedCrates.new(root: @root).sources(@gem.dir)]
      git("diff", "--name-only", "-z", tag, "--", *paths, ":(exclude)#{File.join(@gem.dir, needs_file)}").split("\0")
    end

    private def tagged
      @tagged ||= git("tag", "--merged", "HEAD", "--list", "#{@gem.tag_prefix}*").split.filter_map do |name|
        GemVersion.parse(name.delete_prefix(@gem.tag_prefix))
      rescue ArgumentError
        nil
      end
    end

    private def needs_file
      File.join(@gem.crate, "needs.yml")
    end

    private def path(relative)
      File.join(@root, @gem.dir, relative)
    end

    # The text of the gem's file at +relative+ in +commit+, or nil when the
    # commit has no such file.
    private def show(relative, commit)
      object = "#{commit}:#{File.join(@gem.dir, relative)}"
      git("show", object) if system("git", "cat-file", "-e", object, chdir: @root, err: File::NULL)
    end

    private def git(*arguments)
      output, error, status = Open3.capture3("git", *arguments, chdir: @root)
      raise "git #{arguments.join(' ')} in #{@root} failed: #{error.strip}" unless status.success?

      output
    end
  end
  private_constant :NextRelease
end
