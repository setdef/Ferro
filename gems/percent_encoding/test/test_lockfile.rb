# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# An extension built against ferro-rb_sys's shared library imports rb-sys's
# symbols by names that Cargo's hash of rb-sys's build makes, which takes in
# rb-sys's version, the versions of the crates below it, and the release
# profile (gems/rb_sys/docs/contributors/design.md, "A gem that uses
# ferro-rb_sys"). So this gem, and the fixture that stands for a gem that
# uses it, lock and build them as ferro-rb_sys does.
class TestLockfile < Minitest::Test
  ROOT = PercentEncodingSuite::ROOT
  RB_SYS = File.expand_path("../rb_sys", ROOT)
  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # A [[package]] block of a lockfile: its name, its version, and its
  # dependencies, each a name, and a version where the lockfile locks two.
  def self.package(block)
    dependencies = block[/^dependencies = \[\n(.*?)^\]/m, 1].to_s.scan(/"([^"]+)"/).flatten.map(&:split)
    { name: block[/^name = "([^"]+)"$/, 1], version: block[/^version = "([^"]+)"$/, 1], dependencies: }
  end

  # rb-sys and each crate below it, as +lockfile+ locks them, each as its
  # name and version.
  def self.rb_sys_and_below(lockfile)
    packages = File.read(lockfile).split(/^\[\[package\]\]$/).drop(1).map { |block| package(block) }
    found = {}
    wanted = [["rb-sys"]]
    until wanted.empty?
      name, version = wanted.shift
      packages.select { |package| package[:name] == name && (version.nil? || package[:version] == version) }.each do |package|
        next if found[[name, package[:version]]]

        found[[name, package[:version]]] = true
        wanted.concat(package[:dependencies])
      end
    end
    found.keys.sort
  end

  # The versions of the crate +name+ that +lockfile+ locks.
  def self.locked(lockfile, name)
    File.read(lockfile).scan(/^name = "#{name}"\nversion = "([^"]+)"$/).flatten
  end

  THEIRS = rb_sys_and_below(File.join(RB_SYS, "Cargo.lock"))

  def test_ferro_rb_sys_s_lock_has_rb_sys_and_crates_below_it
    assert_includes THEIRS.map(&:first), "rb-sys"
    assert_operator THEIRS.size, :>, 1
  end

  def test_the_gem_locks_them_as_ferro_rb_sys_does
    assert_equal THEIRS, TestLockfile.rb_sys_and_below(File.join(ROOT, "Cargo.lock"))
  end

  def test_the_fixture_locks_them_as_ferro_rb_sys_does
    assert_equal THEIRS, TestLockfile.rb_sys_and_below(File.join(FIXTURE, "Cargo.lock"))
  end

  def test_the_fixture_locks_percent_encoding_as_the_gem_does
    ours = TestLockfile.locked(File.join(ROOT, "Cargo.lock"), "percent-encoding")

    assert_equal ["2.3.2"], ours
    assert_equal ours, TestLockfile.locked(File.join(FIXTURE, "Cargo.lock"), "percent-encoding")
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
