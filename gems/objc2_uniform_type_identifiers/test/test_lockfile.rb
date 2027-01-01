# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Zlib OR Apache-2.0 OR MIT
#++

require "test_helper"

# An extension built against the shared libraries of rb-sys, bytes, and
# magnus imports their symbols by names that Cargo's hash of each crate's
# build makes, which takes in the crate's version, the versions of the
# crates below it, and the release profile
# (gems/rb_sys/docs/contributors/design.md, "A gem that uses
# ferro-rb_sys"), and, for the patched magnus, its path in the workspace
# (gems/magnus/docs/contributors/design.md, "magnus's path"). So this gem
# locks and builds them as ferro-rb_sys, ferro-bytes, and ferro-magnus do,
# and the fixture that stands for a gem that uses this one locks and builds
# rb-sys and objc2-uniform-type-identifiers as this gem does.
class TestLockfile < Minitest::Test
  ROOT = Objc2UniformTypeIdentifiersSuite::ROOT
  RB_SYS = File.expand_path("../rb_sys", ROOT)
  BYTES = File.expand_path("../bytes", ROOT)
  MAGNUS = File.expand_path("../magnus", ROOT)
  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # A [[package]] block of a lockfile: its name, its version, and its
  # dependencies, each a name, and a version where the lockfile locks two.
  def self.package(block)
    dependencies = block[/^dependencies = \[\n(.*?)^\]/m, 1].to_s.scan(/"([^"]+)"/).flatten.map(&:split)
    { name: block[/^name = "([^"]+)"$/, 1], version: block[/^version = "([^"]+)"$/, 1], dependencies: }
  end

  # The crate +name+ and each crate below it, as +lockfile+ locks them,
  # each as its name and version.
  def self.locked_below(lockfile, name)
    packages = File.read(lockfile).split(/^\[\[package\]\]$/).drop(1).map { |block| package(block) }
    found = {}
    wanted = [[name]]
    until wanted.empty?
      wanted_name, version = wanted.shift
      packages.select { |package| package[:name] == wanted_name && (version.nil? || package[:version] == version) }
        .each do |package|
          next if found[[wanted_name, package[:version]]]

          found[[wanted_name, package[:version]]] = true
          wanted.concat(package[:dependencies])
        end
    end
    found.keys.sort
  end

  # The versions of the crate +name+ that +lockfile+ locks.
  def self.locked(lockfile, name)
    File.read(lockfile).scan(/^name = "#{name}"\nversion = "([^"]+)"$/).flatten
  end

  THEIRS = locked_below(File.join(RB_SYS, "Cargo.lock"), "rb-sys")

  def test_ferro_rb_sys_s_lock_has_rb_sys_and_crates_below_it
    assert_includes THEIRS.map(&:first), "rb-sys"
    assert_operator THEIRS.size, :>, 1
  end

  def test_the_gem_locks_them_as_ferro_rb_sys_does
    assert_equal THEIRS, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "rb-sys")
  end

  def test_the_fixture_locks_them_as_ferro_rb_sys_does
    assert_equal THEIRS, TestLockfile.locked_below(File.join(FIXTURE, "Cargo.lock"), "rb-sys")
  end

  def test_the_gem_locks_bytes_as_ferro_bytes_does
    theirs = TestLockfile.locked_below(File.join(BYTES, "Cargo.lock"), "bytes")

    refute_empty theirs
    assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "bytes")
  end

  def test_the_gem_locks_magnus_and_the_crates_below_it_as_ferro_magnus_does
    theirs = TestLockfile.locked_below(File.join(MAGNUS, "Cargo.lock"), "magnus")

    assert_includes theirs, ["magnus-macros", "0.10.0"]
    assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "magnus")
  end

  def test_the_gem_takes_the_patched_magnus_from_ferro_magnus_s_path
    patch = /^\[patch\.crates-io\]\nmagnus = \{ path = "([^"]+)" \}$/
    theirs = File.read(File.join(MAGNUS, "Cargo.toml"))[patch, 1]

    assert_equal "vendor/magnus_magnus", theirs
    assert_equal theirs, File.read(File.join(ROOT, "Cargo.toml"))[patch, 1]
  end

  def test_the_fixture_locks_objc2_uniform_type_identifiers_as_the_gem_does
    ours = TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "objc2-uniform-type-identifiers")

    assert_includes ours, ["objc2-uniform-type-identifiers", "0.3.2"]
    assert_equal ours, TestLockfile.locked_below(File.join(FIXTURE, "Cargo.lock"), "objc2-uniform-type-identifiers")
  end

  # Each crate that objc2-uniform-type-identifiers's library takes from
  # another gem's library, at the versions that gem locks it and the crates
  # below it.
  def test_the_gem_locks_the_crates_other_gems_hold_as_they_do
    { "objc2" => "objc2", "block2" => "block2", "libc" => "libc", "bitflags" => "bitflags", "dispatch2" => "dispatch2", "objc2_core_foundation" => "objc2-core-foundation", "objc2_foundation" => "objc2-foundation" }.each do |needed, crate|
      theirs = TestLockfile.locked_below(File.join(File.dirname(ROOT), needed, "Cargo.lock"), crate)

      refute_empty theirs
      assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), crate), crate
    end
  end

  def test_the_release_profile_is_ferro_rb_sys_s
    theirs, ours, fixture = [RB_SYS, ROOT, FIXTURE].map do |dir|
      File.read(File.join(dir, "Cargo.toml"))[/^\[profile\.release\]\n(?:[^\[\n].*\n)+/]
    end

    refute_nil theirs
    assert_equal theirs, ours
    assert_equal theirs, fixture
  end
end
