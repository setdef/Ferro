# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "tmpdir"
require_relative "../../tasks/ferro_gems"
require_relative "../../tasks/version_files"

# Tests the rewrite of a gem's version files in a throwaway folder laid out
# as Ferro's gems are.
class TestVersionFiles < Minitest::Test
  GEM = FerroGem.new(short_name: "demo", name: "ferro-demo", crate: "ext/ferro_demo", extension: "lib/ferro/demo/ferro_demo",
    packaged: [], native_namespace: "Ferro::Demo", platform_sigs: {}, platform_probe: "", smoke: "")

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
    File.write(File.join(@root, path), content)
  end

  private def read(path)
    File.read(File.join(@root, path))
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
end
