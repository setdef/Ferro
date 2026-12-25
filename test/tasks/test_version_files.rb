# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../../tasks/ferro_gems"
require_relative "../../tasks/version_files"

# Tests the rewrite of a gem's version files in a throwaway folder laid out
# as Ferro's gems are.
class TestVersionFiles < Minitest::Test
  GEM = FerroGem.new(short_name: "demo", name: "ferro-demo", crate: "ext/ferro_demo", extension: "lib/ferro/demo/ferro_demo",
    packaged: [], native_namespace: "Ferro::Demo", platform_sigs: {}, platform_probe: "", smoke: "")
  # A gem whose name starts with the other's, so that a tag of one starts
  # with the other's name too.
  LONGER = GEM.with(short_name: "demo_ext", name: "ferro-demo_ext")

  SCRIPT = File.expand_path("../../tasks/version_files.rb", __dir__)

  README = <<~README
    = ferro-demo

      gem "ferro-demo", git: "https://github.com/setdef/Ferro", tag: "ferro-demo/v0.1.0", glob: "gems/demo/*.gemspec"

    Its sibling is at tag "ferro-other/v0.1.0". Install ferro-demo-0.1.0-x86_64-linux-gnu.gem or ferro-other-0.1.0.gem.
  README

  def setup
    @root = Dir.mktmpdir("version-files")
    write("gems/demo/lib/ferro/demo/version.rb", %(module Ferro\n  module Demo\n    VERSION = "0.1.0"\n  end\nend\n))
    write("gems/demo/README.rdoc", README)
    write("gems/demo/ext/ferro_demo/Cargo.toml", %([package]\nname = "ferro_demo"\nversion = "0.1.0"\n\n) +
      %([dependencies]\nmagnus = { version = "0.1.0" }\n))
    write("gems/demo/Cargo.lock", %([[package]]\nname = "ferro_demo"\nversion = "0.1.0"\n\n[[package]]\nname = "magnus"\nversion = "0.1.0"\n))
    write("Gemfile.lock", "PATH\n  remote: gems/demo\n  specs:\n    ferro-demo (0.1.0)\n    ferro-other (0.1.0)\n\n" \
      "CHECKSUMS\n  ferro-demo (0.1.0)\n")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  private def write(path, content)
    FileUtils.mkdir_p(File.dirname(File.join(@root, path)))
    File.binwrite(File.join(@root, path), content)
  end

  private def read(path)
    File.binread(File.join(@root, path))
  end

  private def files
    VersionFiles.new(root: @root, gem: GEM)
  end

  def test_the_current_version_is_version_rbs
    assert_equal "0.1.0", files.current.to_s
  end

  def test_a_write_moves_every_file_from_the_current_version_and_nothing_else
    files.write!(GemVersion.parse("1.0.0-beta.1"))

    assert_equal "1.0.0-beta.1", files.current.to_s
    assert_equal %([package]\nname = "ferro_demo"\nversion = "1.0.0-beta.1"\n\n[dependencies]\nmagnus = { version = "0.1.0" }\n),
      read("gems/demo/ext/ferro_demo/Cargo.toml")
    assert_equal %([[package]]\nname = "ferro_demo"\nversion = "1.0.0-beta.1"\n\n[[package]]\nname = "magnus"\nversion = "0.1.0"\n),
      read("gems/demo/Cargo.lock")
    assert_equal "PATH\n  remote: gems/demo\n  specs:\n    ferro-demo (1.0.0.pre.beta.1)\n    ferro-other (0.1.0)\n\n" \
      "CHECKSUMS\n  ferro-demo (1.0.0.pre.beta.1)\n", read("Gemfile.lock")
    assert_equal README.sub("ferro-demo/v0.1.0", "ferro-demo/v1.0.0-beta.1")
      .sub("ferro-demo-0.1.0-x86_64", "ferro-demo-1.0.0.pre.beta.1-x86_64"), read("gems/demo/README.rdoc")
  end

  # Git writes a checkout's line endings by core.autocrlf, so a file may
  # end its lines with LF or CRLF, and a rewrite changes the version alone.
  def test_a_write_to_files_that_end_lines_with_lf_leaves_no_cr
    files.write!(GemVersion.parse("0.2.0"))

    refute_includes files.files.map { |path| read(path) }.join, "\r"
  end

  def test_a_write_to_files_that_end_lines_with_crlf_keeps_them
    files.files.each { |path| write(path, read(path).gsub("\n", "\r\n")) }
    files.write!(GemVersion.parse("0.2.0"))

    assert_equal "0.2.0", files.current.to_s
    files.files.each { |path| assert_equal read(path).lines.size, read(path).scan("\r\n").size, path }
    assert_includes read("Gemfile.lock"), "    ferro-demo (0.2.0)\r\n"
    assert_includes read("gems/demo/Cargo.lock"), %(name = "ferro_demo"\r\nversion = "0.2.0"\r\n)
    assert_includes read("gems/demo/ext/ferro_demo/Cargo.toml"), %(version = "0.2.0"\r\n)
  end

  def test_the_files_are_named_from_the_repository_root
    expected = %w[gems/demo/lib/ferro/demo/version.rb gems/demo/README.rdoc gems/demo/ext/ferro_demo/Cargo.toml]

    assert_equal [*expected, "gems/demo/Cargo.lock", "Gemfile.lock"], files.files
  end

  def test_a_crate_out_of_step_with_version_rb_is_refused
    write("gems/demo/ext/ferro_demo/Cargo.toml", %([package]\nname = "ferro_demo"\nversion = "0.0.9"\n))

    error = assert_raises(VersionFiles::Failure) { files.write!(GemVersion.parse("0.1.1")) }

    assert_equal "gems/demo/ext/ferro_demo/Cargo.toml has no version 0.1.0; keep it equal to the gem's version", error.message
  end

  def test_a_gemfile_lock_without_the_gem_is_refused
    write("Gemfile.lock", "PATH\n  specs:\n    ferro-other (0.1.0)\n")

    error = assert_raises(VersionFiles::Failure) { files.write!(GemVersion.parse("0.1.1")) }

    assert_equal "Gemfile.lock does not list ferro-demo 0.1.0", error.message
  end

  def test_a_readme_that_names_no_tag_of_its_gem_is_refused
    write("gems/demo/README.rdoc", "= ferro-demo\n\nIts sibling is at tag ferro-other/v0.1.0.\n")

    error = assert_raises(VersionFiles::Failure) { files.write!(GemVersion.parse("0.1.1")) }

    assert_equal "gems/demo/README.rdoc has no ferro-demo/vX.Y.Z; its install line names the release tag", error.message
  end

  def test_a_version_rb_without_a_version_is_refused
    write("gems/demo/lib/ferro/demo/version.rb", "module Ferro\nend\n")

    error = assert_raises(VersionFiles::Failure) { files.current }

    assert_equal "lib/ferro/demo/version.rb has no VERSION", error.message
  end

  # A gem whose extension uses ferro-demo's copy of a crate, and requires
  # ferro-demo at exactly its version (docs/contributors/adr/008.md).
  NEEDING = GEM.with(short_name: "needing", name: "ferro-needing", crate: "ext/ferro_needing", needs: %w[demo])

  private def write_needing(listed: "0.1.0")
    write("gems/needing/ext/ferro_needing/needs.yml", %(# The gems it needs.\nferro-demo: "#{listed}"\nferro-other: "0.1.0"\n))
    write("Gemfile.lock", "PATH\n  remote: gems/demo\n  specs:\n    ferro-demo (0.1.0)\n\nPATH\n  remote: gems/needing\n" \
      "  specs:\n    ferro-needing (0.3.0)\n      ferro-demo (= 0.1.0)\n      ferro-other (= 0.1.0)\n\nCHECKSUMS\n  ferro-demo (0.1.0)\n")
  end

  def test_a_write_moves_the_version_a_gem_that_needs_it_requires
    write_needing
    needing = VersionFiles.new(root: @root, gem: GEM, gems: [GEM, NEEDING])
    needing.write!(GemVersion.parse("1.0.0-beta.1"))

    assert_equal %(# The gems it needs.\nferro-demo: "1.0.0-beta.1"\nferro-other: "0.1.0"\n), read("gems/needing/ext/ferro_needing/needs.yml")
    assert_equal "PATH\n  remote: gems/demo\n  specs:\n    ferro-demo (1.0.0.pre.beta.1)\n\nPATH\n  remote: gems/needing\n" \
      "  specs:\n    ferro-needing (0.3.0)\n      ferro-demo (= 1.0.0.pre.beta.1)\n      ferro-other (= 0.1.0)\n\n" \
      "CHECKSUMS\n  ferro-demo (1.0.0.pre.beta.1)\n", read("Gemfile.lock")
    assert_includes needing.files, "gems/needing/ext/ferro_needing/needs.yml"
  end

  def test_a_needs_yml_out_of_step_with_the_gem_is_refused
    write_needing(listed: "0.0.9")

    error = assert_raises(VersionFiles::Failure) do
      VersionFiles.new(root: @root, gem: GEM, gems: [GEM, NEEDING]).write!(GemVersion.parse("0.1.1"))
    end

    assert_equal %(gems/needing/ext/ferro_needing/needs.yml has no ferro-demo: "0.1.0"; keep it equal to the gem's version), error.message
  end

  # ferro-urlpattern needs ferro-url, and requires it at no exact version.
  def test_a_gem_that_needs_it_without_a_needs_yml_has_no_file_to_move
    assert_equal files.files, VersionFiles.new(root: @root, gem: GEM, gems: [GEM, NEEDING]).files
  end

  def test_a_tag_finds_its_gem_and_its_version
    files, version = VersionFiles.for_tag(root: @root, tag: "ferro-demo/v0.2.0", gems: [LONGER, GEM])

    assert_equal "0.2.0", version.to_s
    assert_equal "gems/demo/lib/ferro/demo/version.rb", files.files.first
  end

  def test_a_tag_goes_to_the_gem_whose_whole_name_it_starts_with
    files, version = VersionFiles.for_tag(root: @root, tag: "ferro-demo_ext/v0.3.0", gems: [GEM, LONGER])

    assert_equal "0.3.0", version.to_s
    assert_equal "gems/demo_ext/lib/ferro/demo/version.rb", files.files.first
  end

  def test_a_tag_of_no_gem_is_refused
    error = assert_raises(VersionFiles::Failure) { VersionFiles.for_tag(root: @root, tag: "ferro-other/v0.2.0", gems: [GEM]) }

    assert_equal "ferro-other/v0.2.0 is the release tag of no gem; a tag is a gem's name, /v, and a version, " \
      "such as ferro-url/v0.11.4", error.message
  end

  def test_a_tag_whose_version_is_no_version_is_refused
    assert_raises(ArgumentError) { VersionFiles.for_tag(root: @root, tag: "ferro-demo/vnext", gems: [GEM]) }
  end

  # The script writes into the repository it lives in, so these runs give
  # it nothing it could write.
  def test_the_script_without_a_tag_says_how_to_call_it_and_fails
    output, status = Open3.capture2e(RbConfig.ruby, SCRIPT)

    refute_predicate status, :success?
    assert_equal "❌ name a release tag: ruby tasks/version_files.rb ferro-url/v0.11.4\n", output
  end

  def test_the_script_refuses_a_tag_of_no_gem
    output, status = Open3.capture2e(RbConfig.ruby, SCRIPT, "ferro-nothing/v1.0.0")

    refute_predicate status, :success?
    assert_includes output, "ferro-nothing/v1.0.0 is the release tag of no gem"
  end
end
