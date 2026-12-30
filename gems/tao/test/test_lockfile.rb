# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"
# An extension built against another gem's shared library imports its
# symbols by names that Cargo's hash of the crate's build makes, which takes
# in the crate's version and features, those of every crate below it, proc
# macros and build scripts' crates among them, and the release profile
# (gems/rb_sys/docs/contributors/design.md, "A gem that uses ferro-rb_sys"),
# and, for the patched magnus, its path in the workspace
# (gems/magnus/docs/contributors/design.md, "magnus's path"). So this gem
# locks the crate of each library it uses as that library's gem does, and the
# fixture that stands for a gem that uses this one locks and builds tao and the
# crates below it as this gem does.
class TestLockfile < Minitest::Test
  include TaoSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The crate of each gem whose library the extension uses, by the gem's
  # feature: the gem's name, with a hyphen for each underscore where the
  # gem's lockfile lists that. ferro-std's std comes with rustc, and no
  # lockfile lists it.
  CRATES = (NEEDED_FEATURES - ["ferro/std"]).to_h do |feature|
    lockfile = File.read(File.join(File.dirname(TaoSuite.lib_of(feature)), "Cargo.lock"))
    name = feature.delete_prefix("ferro/")
    [feature, lockfile.include?(%(name = "#{name}"\n)) ? name : name.tr("_", "-")]
  end.freeze

  # The crates tao's lockfile lists for which Ferro has a gem that ferro-tao
  # doesn't require. Only build scripts, macros, or systems Ferro doesn't
  # build for reach them.
  NOT_IN_THE_PROGRAM = %w[either proc-macro2 regex serde serde_core thiserror unicode-ident windows-sys winnow].freeze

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

  # The lockfile of the gem whose feature is +feature+.
  private def lockfile_of(feature)
    File.join(File.dirname(TaoSuite.lib_of(feature)), "Cargo.lock")
  end

  def test_the_gem_locks_each_crate_of_another_gems_library_as_that_gem_does
    CRATES.each do |feature, name|
      theirs = TestLockfile.locked_below(lockfile_of(feature), name)

      refute_empty theirs, name
      assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), name), name
    end
  end

  def test_the_fixture_locks_tao_and_rb_sys_and_the_crates_below_them_as_the_gem_does
    %w[tao rb-sys].each do |crate|
      ours = TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), crate)

      assert_operator ours.size, :>, 1
      assert_equal ours, TestLockfile.locked_below(File.join(FIXTURE, "Cargo.lock"), crate), crate
    end
  end

  # A crate that gets a gem, or that tao comes to use, fails this until the
  # gem requires it, so that a process holds one copy.
  def test_every_crate_of_taos_that_has_a_gem_is_one_the_gem_requires
    gems = Dir.children(File.dirname(ROOT))
    locked = File.read(File.join(ROOT, "Cargo.lock")).scan(/^name = "([^"]+)"$/).flatten.uniq
    held = locked.select { |name| name != "tao" && gems.include?(name.tr("-", "_")) }

    assert_empty held - CRATES.values - NOT_IN_THE_PROGRAM
  end

  def test_the_gem_takes_the_patched_magnus_from_ferro_magnuss_path
    patch = /^\[patch\.crates-io\]\nmagnus = \{ path = "([^"]+)" \}$/
    theirs = File.read(File.join(File.dirname(TaoSuite.lib_of("ferro/magnus")), "Cargo.toml"))[patch, 1]

    assert_equal "vendor/magnus_magnus", theirs
    assert_equal theirs, File.read(File.join(ROOT, "Cargo.toml"))[patch, 1]
    assert_equal theirs, File.read(File.join(FIXTURE, "Cargo.toml"))[patch, 1]
  end

  def test_the_release_profile_is_ferro_rb_syss
    theirs, ours, fixture = [File.dirname(TaoSuite.lib_of("ferro/rb_sys")), ROOT, FIXTURE].map do |dir|
      File.read(File.join(dir, "Cargo.toml"))[/^\[profile\.release\]\n(?:[^\[\n].*\n)+/]
    end

    refute_nil theirs
    assert_equal theirs, ours
    assert_equal theirs, fixture
  end
end
