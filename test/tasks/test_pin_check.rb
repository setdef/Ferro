# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require_relative "../../tasks/pin_check"
require_relative "../../tasks/ferro_gems"

# Tests the check that every gem links the same magnus and rb-sys
# (docs/contributors/design/repository.md), on lockfiles shaped like Cargo's.
class TestPinCheck < Minitest::Test
  REGISTRY = "registry+https://github.com/rust-lang/crates.io-index"

  private def lock(magnus: "0.9.3", rb_sys: "0.9.130", magnus_source: REGISTRY)
    <<~TOML
      version = 4

      [[package]]
      name = "arboard"
      version = "3.7.0"
      source = "#{REGISTRY}"

      [[package]]
      name = "magnus"
      version = "#{magnus}"
      #{%(source = "#{magnus_source}") if magnus_source}

      [[package]]
      name = "rb-sys"
      version = "#{rb_sys}"
      source = "#{REGISTRY}"

      [[package]]
      name = "ferro_arboard"
      version = "0.1.0-pre.1"
    TOML
  end

  private def check(lockfiles, requirements = lockfiles.transform_values { "~> 0.9.129" }, vendored: {})
    PinCheck.new(lockfiles:, requirements:, vendored:).check!
  end

  private def copy(**overrides)
    { "Cargo.toml" => "[package]\nname = \"magnus\"\n", "src/lib.rs" => "pub fn a() {}\n", "src/r_string.rs" => "// s\n" }.merge(overrides)
  end

  def test_gems_that_agree_pass_and_report_the_pins
    pins = check({ "ferro-a" => lock, "ferro-b" => lock })

    assert_equal({ "magnus" => "0.9.3 (#{REGISTRY})", "rb-sys" => "0.9.130 (#{REGISTRY})" }, pins)
  end

  def test_a_different_magnus_version_fails
    error = assert_raises(PinCheck::Failure) { check({ "ferro-a" => lock, "ferro-b" => lock(magnus: "0.9.2") }) }

    assert_includes error.message, "Gems disagree on magnus"
    assert_includes error.message, "ferro-b: 0.9.2"
  end

  def test_a_different_magnus_source_fails
    git = "git+https://github.com/matsadler/magnus?rev=2370a352#2370a352"

    error = assert_raises(PinCheck::Failure) do
      check({ "ferro-a" => lock, "ferro-b" => lock(magnus_source: git) })
    end

    assert_includes error.message, "ferro-b: 0.9.3 (#{git})"
  end

  # A gem that vendors magnus, patched, locks it as a path package, with no
  # source (docs/contributors/design/repository.md, "Builds").
  def test_a_vendored_magnus_of_the_same_version_passes
    pins = check({ "ferro-a" => lock, "ferro-b" => lock(magnus_source: nil) })

    assert_equal "0.9.3 (#{REGISTRY})", pins["magnus"]
  end

  def test_a_vendored_magnus_of_another_version_fails
    error = assert_raises(PinCheck::Failure) do
      check({ "ferro-a" => lock, "ferro-b" => lock(magnus: "0.9.4", magnus_source: nil) })
    end

    assert_includes error.message, "ferro-b: 0.9.4 (local)"
  end

  def test_a_different_rb_sys_crate_fails
    error = assert_raises(PinCheck::Failure) { check({ "ferro-a" => lock, "ferro-b" => lock(rb_sys: "0.9.129") }) }

    assert_includes error.message, "Gems disagree on rb-sys"
  end

  def test_a_different_rb_sys_gem_requirement_fails
    error = assert_raises(PinCheck::Failure) do
      check({ "ferro-a" => lock, "ferro-b" => lock }, { "ferro-a" => "~> 0.9.129", "ferro-b" => "~> 0.9.130" })
    end

    assert_includes error.message, "Gems disagree on the rb_sys gem"
  end

  def test_a_gem_without_a_native_extension_is_ignored
    assert check({ "ferro-a" => lock, "ferro-pure" => "version = 4\n" }, { "ferro-a" => "~> 0.9.129", "ferro-pure" => nil })
  end

  def test_two_versions_in_one_lockfile_are_both_reported
    double = "#{lock}\n[[package]]\nname = \"magnus\"\nversion = \"0.8.4\"\nsource = \"#{REGISTRY}\"\n"

    assert_equal "0.8.4 (#{REGISTRY}), 0.9.3 (#{REGISTRY})", PinCheck.pin(double, "magnus")
  end

  def test_identical_vendored_copies_pass
    assert check({ "ferro-a" => lock, "ferro-b" => lock }, vendored: { "ferro-a" => copy, "ferro-b" => copy })
  end

  def test_a_vendored_copy_that_differs_in_a_source_file_fails
    error = assert_raises(PinCheck::Failure) do
      check({ "ferro-a" => lock, "ferro-b" => lock }, vendored: { "ferro-a" => copy, "ferro-b" => copy("src/lib.rs" => "pub fn b() {}\n") })
    end

    assert_includes error.message, "Gems vendor different magnus copies"
    assert_includes error.message, "ferro-b differs from ferro-a in src/lib.rs"
  end

  def test_a_vendored_copy_with_a_file_the_other_lacks_fails_naming_the_first_such_file
    extra = copy("src/z.rs" => "", "src/b.rs" => "")

    error = assert_raises(PinCheck::Failure) do
      check({ "ferro-a" => lock, "ferro-b" => lock }, vendored: { "ferro-a" => copy, "ferro-b" => extra })
    end

    assert_includes error.message, "ferro-b differs from ferro-a in src/b.rs"
  end

  def test_a_gem_that_vendors_nothing_is_not_compared
    assert check({ "ferro-a" => lock, "ferro-b" => lock }, vendored: { "ferro-a" => copy, "ferro-b" => nil })
  end

  def test_the_repositorys_vendored_magnus_copies_are_identical
    root = File.expand_path("../..", __dir__)
    vendored = Tracked.files(root, "gems/*/vendor/magnus_*/**").group_by { |path| path.split("/")[1] }.transform_values do |paths|
      paths.to_h { |path| [path.split("/", 5).last, File.binread(File.join(root, path))] }
    end

    assert_equal FERRO_GEMS.map(&:short_name).sort, vendored.keys.sort
    assert PinCheck.new(lockfiles: {}, requirements: {}, vendored:).check!
  end

  def test_the_repositorys_gems_agree
    root = File.expand_path("../..", __dir__)
    lockfiles = Tracked.files(root, "gems/*/Cargo.lock").to_h { |path| [path, File.read(File.join(root, path))] }

    refute_empty lockfiles
    assert check(lockfiles)
  end
end
