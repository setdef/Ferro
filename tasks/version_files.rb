# frozen_string_literal: true

require_relative "gem_version"

# The files besides its CHANGELOG that name one gem's version, and their
# rewrite to another.
#
# A gem's version lives in five files: version.rb, which the gemspec
# reads; the crate's Cargo.toml and the gem's Cargo.lock, which spell it
# Cargo's way; the root Gemfile.lock, which records the path gem; and the
# gem's README, whose install line names the release tag and whose
# install steps name the gem's files. Edited by hand, one is always
# missed, so every task that moves the version moves all five here.
#
# A gem whose extension links another gem's shared library requires that
# gem at its exact version (docs/contributors/adr/007.md), so the version
# also stands in the dependent's line of Gemfile.lock and in a constant of
# its extconf.rb named for the gem, such as ferro-url's RUNTIME, which
# finds the installed ferro-runtime; those move with it.
#
# Versions are written as SemVer, <tt>1.0.0-beta.1</tt>, in version.rb and
# the tag; Gemfile.lock and a gem file's name hold RubyGems' form,
# <tt>1.0.0.pre.beta.1</tt> (GemVersion).
#
# Run as a script with a release tag, <tt>ruby tasks/version_files.rb
# ferro-url/v0.11.4</tt>, it writes the tag's version into its gem's files.
# CI runs it before it builds each gem a run releases, by the run's tag or
# by the version Cutter's version job names on trunk
# (<tt>.github/workflows/ci.yml</tt>), in jobs that install Ruby and no
# bundle, so the script needs nothing beyond Ruby's standard library.
# Cutter writes the same lines itself, in a commit before the release, by
# the declarations in <tt>.config/cutter.yml</tt>, which
# <tt>test/tasks/test_cutter_version_files.rb</tt> holds to these files.
class VersionFiles
  # Raised when a file does not name the version where it should; the
  # message says which.
  class Failure < StandardError; end

  # What ends a line, whichever line endings the file has.
  LINE_END = '\r?$'

  # Where version.rb writes the version.
  VERSION = /(?<=VERSION = ")[^"]+(?=")/

  # The files of the gem in +gems+ whose release tags +tag+ is one of, such
  # as ferro-url's for <tt>ferro-url/v0.11.4</tt>, and the tag's version.
  # Raises Failure for a tag of no gem, and ArgumentError for a version
  # GemVersion cannot read.
  def self.for_tag(root:, tag:, gems:)
    gem = gems.select { |each| tag.start_with?(each.tag_prefix) }.max_by { |each| each.tag_prefix.size }
    raise Failure, "#{tag} is the release tag of no gem; a tag is a gem's name, /v, and a version, such as ferro-url/v0.11.4" unless gem

    [new(root:, gem:, dependents: dependents(gem, gems)), GemVersion.parse(tag.delete_prefix(gem.tag_prefix))]
  end

  # The gems of +gems+ whose Cargo workspace takes folders of +gem+'s, since
  # their extensions link its shared library (FerroGem#takes).
  def self.dependents(gem, gems)
    gems.select { |each| each.takes(gems).key?(gem.name) }
  end

  # [root] The repository root.
  # [gem] The FerroGem whose files these are.
  # [dependents] The FerroGems that need it, whose extconf.rb names its
  #   version. None by default.
  def initialize(root:, gem:, dependents: [])
    @root = root
    @gem = gem
    @dependents = dependents
  end

  # The version the gem has now, as version.rb writes it.
  def current
    GemVersion.parse(read(path(@gem.version_file))[VERSION] || raise(Failure, "#{@gem.version_file} has no VERSION"))
  end

  # The files #write! rewrites, relative to the repository root.
  def files
    [@gem.version_file, @gem.readme, File.join(@gem.crate, "Cargo.toml"), "Cargo.lock"]
      .map { |relative| File.join(@gem.dir, relative) } + ["Gemfile.lock"] + @dependents.map { |dependent| extconf(dependent) }
  end

  # The constant of a dependent's extconf.rb that names this gem's version.
  def constant
    @gem.short_name.upcase
  end

  # Rewrites every file from the version the gem has now to +target+, a
  # GemVersion. Raises Failure, part way, when a file does not name the
  # version the gem has now; restoring what was written is the caller's.
  def write!(target)
    from = current
    rewrite(@gem.version_file, VERSION, target.to_s, "VERSION")
    manifest = File.join(@gem.crate, "Cargo.toml")
    rewrite(manifest, /^version = "#{Regexp.escape(from.cargo)}"(?=#{LINE_END})/, %(version = "#{target.cargo}"), "version #{from.cargo}")
    rewrite("Cargo.lock", /^(name = "#{Regexp.escape(@gem.extension_name)}"\r?\nversion = )"#{Regexp.escape(from.cargo)}"(?=#{LINE_END})/,
      %(\\1"#{target.cargo}"), "#{@gem.extension_name} #{from.cargo}")
    write_gemfile_lock(from, target)
    write_readme(target)
    write_dependents(from, target)
  end

  # Points each dependent's extconf.rb at +target+.
  private def write_dependents(from, target)
    @dependents.each do |dependent|
      file = File.join(@root, extconf(dependent))
      text = read(file)
      pattern = /^(#{constant} = )"#{Regexp.escape(from.to_s)}"(?=#{LINE_END})/
      raise Failure, "#{extconf(dependent)} has no #{constant} = \"#{from}\"; keep it equal to #{@gem.name}'s version" unless text.match?(pattern)

      write(file, text.sub(pattern, %(\\1"#{target}")))
    end
  end

  # A dependent's extconf.rb, relative to the repository root.
  private def extconf(dependent)
    File.join(dependent.dir, dependent.crate, "extconf.rb")
  end

  private def write_gemfile_lock(from, target)
    gemfile_lock = File.join(@root, "Gemfile.lock")
    text = read(gemfile_lock)
    pattern = /^(\s+#{Regexp.escape(@gem.name)}) \((= )?#{Regexp.escape(from.rubygems)}\)(?=#{LINE_END})/
    raise Failure, "Gemfile.lock does not list #{@gem.name} #{from.rubygems}" unless text.match?(pattern)

    write(gemfile_lock, text.gsub(pattern, "\\1 (\\2#{target.rubygems})"))
  end

  # Points each of the gem's own release tags in its README, the install
  # line's and the release page's, and each of its gem file names, at
  # +target+. Fails when it names no tag: a README that tells a user how to
  # install the gem names the tag.
  private def write_readme(target)
    file = path(@gem.readme)
    text = read(file)
    unless text.match?(@gem.readme_tag)
      raise Failure, "#{File.join(@gem.dir, @gem.readme)} has no #{@gem.tag_prefix}X.Y.Z; its install line names the release tag"
    end

    text = text.gsub(@gem.readme_tag, "#{@gem.tag_prefix}#{target}")
    write(file, text.gsub(@gem.readme_gem_file) { |file_name| file_name.sub(Regexp.last_match(1), target.rubygems) })
  end

  # Replaces +pattern+ in the gem's file at +relative+, failing when the
  # file does not hold +what+.
  private def rewrite(relative, pattern, replacement, what)
    file = path(relative)
    text = read(file)
    raise Failure, "#{File.join(@gem.dir, relative)} has no #{what}; keep it equal to the gem's version" unless text.match?(pattern)

    write(file, text.sub(pattern, replacement))
  end

  # Bytes, so that a file keeps the line endings its checkout gave it:
  # Ruby's text mode on Windows would turn each LF into CRLF as it writes.
  private def read(file)
    File.binread(file).force_encoding(Encoding::UTF_8)
  end

  private def write(file, text)
    File.binwrite(file, text)
  end

  private def path(relative)
    File.join(@root, @gem.dir, relative)
  end
end

if $PROGRAM_NAME == __FILE__
  require_relative "ferro_gems"

  begin
    tag = ARGV.fetch(0) { raise VersionFiles::Failure, "name a release tag: ruby tasks/version_files.rb ferro-url/v0.11.4" }
    files, version = VersionFiles.for_tag(root: File.expand_path("..", __dir__), tag:, gems: FERRO_GEMS)
    files.write!(version)
    puts "#{tag}: #{files.files.join(', ')} name #{version}"
  rescue VersionFiles::Failure, ArgumentError => e
    abort "❌ #{e.message}"
  end
end
