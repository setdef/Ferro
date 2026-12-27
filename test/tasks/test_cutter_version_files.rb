# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"
require "yaml"
require_relative "../../tasks/ferro_gems"
require_relative "../../tasks/gem_version"
require_relative "../../tasks/version_files"

# Tests that the version files each package of .config/cutter.yml lists
# are every line that states its gem's version: the lines
# tasks/version_files.rb rewrites. Cutter writes the version into those
# lines in a commit before the release, so a tag's tree states its
# version, and refuses a tag whose files don't; a line left out would
# keep the release before's version, and one that no longer matches would
# stop the gem's next release.
#
# Cutter is no gem these tests can load, so Declaration reads a
# declaration by the rules of Cutter's docs/reference/release.md,
# "Declarations", at the commit in CUTTER, and Declaration::KINDS copies
# the kinds Ferro uses from that release's lib/cutter/version_file.rb.
class TestCutterVersionFiles < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # The commit of Cutter that ci.yml pins, v2.8.0. LARGEST_SETTINGS and
  # Declaration are copied from it.
  CUTTER = "c41af2bd8b5912cf8029a16388043864e177ecee"

  # A version no gem has, to write.
  TARGET = "9.8.7"

  # The most bytes of a settings file Cutter reads; it stops every run for
  # a larger one (its docs/reference/release.md, "The settings file").
  LARGEST_SETTINGS = 512 * 1024

  # One line a declaration describes: the first line, within the section
  # below +below+ when there is one, that holds +before+, then a version,
  # then +after+.
  class Declaration
    # What Cutter takes as a version.
    VERSION = /\A[0-9][0-9A-Za-z.+-]*\z/
    # The most bytes Cutter takes for a version.
    LONGEST = 256
    # The spaces and tabs that indent a line.
    INDENTATION = /\A[ \t]*/

    # The kinds the packages use, each as the lines Cutter declares for it,
    # with NAME for the package's name. In a Gemfile.lock with no CHECKSUMS
    # section, Cutter reads and writes the PATH line alone. Ferro's lockfile
    # has the section, so these require its line. Cutter's Gemfile.lock kind
    # also covers each line where another gem requires the named one at its
    # version, but leaves a line with an entry of its own to that entry
    # (Cutter's docs/reference/release.md, "Pins in a lockfile"), and Ferro
    # gives each such line one, so the kind here leaves them out.
    KINDS = {
      "version.rb" => [{ "before" => 'VERSION = "', "after" => '"' }],
      "Cargo.toml" => [{ "below" => "[package]", "before" => 'version = "', "after" => '"' }],
      "Cargo.lock" => [{ "below" => 'name = "NAME"', "before" => 'version = "', "after" => '"' }],
      "Gemfile.lock" => [
        { "before" => "    NAME (", "after" => ")" },
        { "below" => "CHECKSUMS", "before" => "  NAME (", "after" => ")" },
      ],
    }.freeze

    # Each line +entry+, one entry of +version-files+, declares.
    def self.of(entry)
      lines = entry["kind"] ? KINDS.fetch(entry.fetch("kind")) : [entry]
      lines.map do |line|
        texts = line.transform_values { |text| text.sub("NAME", entry.fetch("name", "")) }
        new(entry.fetch("path"), before: texts.fetch("before"), after: texts.fetch("after"), below: texts["below"])
      end
    end

    attr_reader :path

    def initialize(path, before:, after:, below: nil)
      @path = path
      # Bytes, as Cutter compares them.
      @before = before.b
      @after = after.b
      @below = below&.b
    end

    # Where the version stands in +text+: its byte offset and size, or nil.
    def place(text)
      lines(text).each do |start, line|
        found = within(line.chomp)
        return [start + found.first, found.last] if found
      end
      nil
    end

    # The version +text+ states on the declared line, or nil.
    def stated(text)
      at, size = place(text)
      text.byteslice(at, size) if at
    end

    # +text+ with +version+ on the declared line.
    def written(text, version)
      at, size = place(text)
      at ? text.byteslice(0, at) + version + text.byteslice((at + size)..) : text
    end

    def to_s
      [@path, @below, @before, @after].compact.join(" | ")
    end

    # Each line, by its byte offset, that the section below holds, or every
    # line. The section ends at the next line indented as the one it starts
    # below, that starts with that line's first character.
    private def lines(text)
      offset = 0
      all = text.b.each_line.map { |line| [offset, line].tap { offset += line.bytesize } }
      return all unless @below

      start = all.index { |_, line| line.sub(INDENTATION, "").start_with?(@below) }
      return [] unless start

      boundary = all.fetch(start).last[INDENTATION] + @below[0]
      all.drop(start + 1).take_while { |_, line| !line.start_with?(boundary) }
    end

    # The offset and size of a version within +content+, at the first place
    # +before+ stands that a version and then +after+ follow.
    private def within(content)
      starts(content).each do |at|
        size = @after.empty? ? content.bytesize - at : content.byteslice(at, LONGEST + @after.bytesize).to_s.index(@after)
        return [at, size] if size && size <= LONGEST && VERSION.match?(content.byteslice(at, size).to_s)
      end
      nil
    end

    private def starts(content)
      return [0] if @before.empty?

      found = []
      at = -1
      found << (at + @before.bytesize) while (at = content.index(@before, at + 1))
      found
    end
  end

  # The settings' packages, by tag prefix.
  def self.packages
    YAML.safe_load_file(File.join(ROOT, ".config/cutter.yml")).fetch("packages").to_h { |package| [package.fetch("prefix"), package] }
  end

  # The lines the package of +ferro_gem+ declares.
  def self.declarations(ferro_gem)
    packages.fetch(ferro_gem.tag_prefix.delete_suffix("v")).fetch("version-files").flat_map { |entry| Declaration.of(entry) }
  end

  FERRO_GEMS.each do |ferro_gem|
    name = ferro_gem.short_name.tr("-", "_")

    define_method("test_#{name}_s_declared_lines_each_state_its_version_and_no_two_are_one") do
      declarations = self.class.declarations(ferro_gem)
      places = declarations.map do |declaration|
        text = File.binread(File.join(ROOT, declaration.path))

        assert_equal ferro_gem.written_version, declaration.stated(text), "#{declaration} states another version, or none"
        [declaration.path, declaration.place(text)]
      end

      assert_equal places.uniq.size, places.size, "two of #{ferro_gem.name}'s declarations describe one line"
    end

    define_method("test_#{name}_s_declared_lines_are_the_lines_version_files_rewrites") do
      declarations = self.class.declarations(ferro_gem)
      version_files = VersionFiles.new(root: ROOT, gem: ferro_gem, gems: FERRO_GEMS)

      Dir.mktmpdir("cutter-version-files") do |dir|
        by_cutter = File.join(dir, "cutter")
        by_ferro = File.join(dir, "ferro")
        [by_cutter, by_ferro].each { |root| copy(version_files.files, root) }
        declarations.each do |declaration|
          file = File.join(by_cutter, declaration.path)
          File.binwrite(file, declaration.written(File.binread(file), TARGET))
        end
        VersionFiles.new(root: by_ferro, gem: ferro_gem, gems: FERRO_GEMS).write!(GemVersion.parse(TARGET))

        version_files.files.each do |path|
          assert_equal File.binread(File.join(by_ferro, path)), File.binread(File.join(by_cutter, path)),
            "#{path}: Cutter writes #{ferro_gem.name}'s declared lines, and tasks/version_files.rb writes others"
        end
      end
    end
  end

  def test_each_package_declares_its_version_files
    assert_equal FERRO_GEMS.map { |ferro_gem| ferro_gem.tag_prefix.delete_suffix("v") }.sort, self.class.packages.keys.sort
    self.class.packages.each_value { |package| refute_empty package.fetch("version-files"), package.fetch("prefix") }
  end

  # A move of ci.yml's pin fails here until LARGEST_SETTINGS and Declaration
  # are read again from the commit it moves to. TestCiRelease holds the
  # version job to the release job's commit.
  def test_ci_calls_the_commit_of_cutter_these_rules_are_copied_from
    uses = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml")).dig("jobs", "release", "uses")

    assert_equal "setdef/Cutter/.github/workflows/release.yml@#{CUTTER}", uses
  end

  # Cutter reads the file as git holds it, with LF line endings, whatever
  # endings a Windows checkout gives it.
  def test_cutter_reads_a_settings_file_of_this_size
    size = File.binread(File.join(ROOT, ".config/cutter.yml")).gsub("\r\n", "\n").bytesize

    assert_operator size, :<=, LARGEST_SETTINGS, ".config/cutter.yml is larger than Cutter reads"
  end

  # Cutter writes the declared files before the release, and the record
  # command would run after it, on a trunk where a later version commit may
  # have written a higher version.
  def test_no_record_command_writes_the_declared_files
    refute YAML.safe_load_file(File.join(ROOT, ".config/cutter.yml")).key?("record-command")
  end

  def test_a_declaration_takes_the_first_line_that_holds_its_texts_around_a_version
    declaration = Declaration.new("README", before: "gem install ferro-demo-", after: ".gem")
    text = "  gem install ferro-demo-0.1.0-x86_64-linux-gnu.gem\n  gem install ferro-demo-0.1.0.gem\n  gem install ferro-demo-0.1.0.gem\n"

    assert_equal "0.1.0", declaration.stated(text)
    assert_equal "  gem install ferro-demo-0.1.0-x86_64-linux-gnu.gem\n  gem install ferro-demo-2.0.0.gem\n  gem install ferro-demo-0.1.0.gem\n",
      declaration.written(text, "2.0.0")
  end

  # Cutter takes letters, digits, ., +, and - as a version, so a platform
  # of those characters alone would read as part of it.
  def test_a_platform_suffix_of_version_characters_reads_as_part_of_the_version
    declaration = Declaration.new("README", before: "ferro-demo-", after: ".gem")

    assert_equal "0.1.0-arm64-darwin", declaration.stated("ferro-demo-0.1.0-arm64-darwin.gem\n")
  end

  def test_a_declaration_below_a_line_looks_only_until_the_next_line_of_that_line_s_kind
    declaration = Declaration.of("path" => "Cargo.toml", "kind" => "Cargo.toml").first

    assert_nil declaration.stated(%([package]\nname = "ferro_demo"\n\n[dependencies]\nversion = "0.1.0"\n))
    assert_equal "0.2.0", declaration.stated(%([workspace]\nversion = "0.1.0"\n[package]\nversion = "0.2.0"\n))
  end

  def test_a_lockfile_kind_names_the_package
    lines = Declaration.of("path" => "Gemfile.lock", "kind" => "Gemfile.lock", "name" => "ferro-demo")
    text = "PATH\n  specs:\n    ferro-demo (0.1.0)\n\nCHECKSUMS\n  ferro-demo (0.1.0)\n"

    assert_equal ["0.1.0", "0.1.0"], lines.map { |line| line.stated(text) }
    assert_equal "PATH\n  specs:\n    ferro-demo (0.2.0)\n\nCHECKSUMS\n  ferro-demo (0.2.0)\n",
      lines.reduce(text) { |written, line| line.written(written, "0.2.0") }
  end

  private def copy(paths, root)
    paths.each do |path|
      FileUtils.mkdir_p(File.dirname(File.join(root, path)))
      FileUtils.cp(File.join(ROOT, path), File.join(root, path))
    end
  end
end
