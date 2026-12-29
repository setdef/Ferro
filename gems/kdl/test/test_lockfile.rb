# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# An extension built against another gem's shared library imports its
# symbols by names that Cargo's hash of each crate's build makes, which
# takes in the crate's version, the versions of the crates below it, and
# the release profile (gems/rb_sys/docs/contributors/design.md, "A gem
# that uses ferro-rb_sys"), and, for the patched magnus, its path in the
# workspace (gems/magnus/docs/contributors/design.md, "magnus's path"). So
# this gem locks and builds each crate whose library another gem carries as
# that gem does.
class TestLockfile < Minitest::Test
  include KdlSuite

  # The crates whose names have a hyphen, by their gems' features.
  HYPHENATED = {
    "ferro/rb_sys" => "rb-sys",
    "ferro/cfg_if" => "cfg-if",
    "ferro/num_traits" => "num-traits",
    "ferro/unicode_width" => "unicode-width",
  }.freeze

  # Each gem this one requires that carries a crate's library, by its
  # feature, with that crate's name. std's crate comes with rustc, so no
  # lockfile lists it.
  CRATES = NEEDED_FEATURES.drop(1).to_h do |feature|
    [feature, HYPHENATED.fetch(feature) { feature.delete_prefix("ferro/") }]
  end.freeze

  # A [[package]] block of a lockfile: its name, its version, and its
  # dependencies, each a name, and a version where the lockfile locks two.
  def self.package(block)
    dependencies = block[/^dependencies = \[\n(.*?)^\]/m, 1].to_s.scan(/"([^"]+)"/).flatten.map(&:split)
    { name: block[/^name = "([^"]+)"$/, 1], version: block[/^version = "([^"]+)"$/, 1], dependencies: }
  end

  # The crate +name+, at +version+ where the lockfile locks two, and each
  # crate below it, as +lockfile+ locks them, each as its name and version.
  def self.locked_below(lockfile, name, version = nil)
    packages = File.read(lockfile).split(/^\[\[package\]\]$/).drop(1).map { |block| package(block) }
    found = {}
    wanted = [[name, version]]
    until wanted.empty?
      wanted_name, wanted_version = wanted.shift
      packages.select { |package| package[:name] == wanted_name && (wanted_version.nil? || package[:version] == wanted_version) }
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
    File.join(File.dirname(KdlSuite.lib_of(feature)), "Cargo.lock")
  end

  def test_the_gem_locks_each_crate_of_another_gem_s_library_as_that_gem_does
    CRATES.each do |feature, crate|
      theirs = TestLockfile.locked_below(lockfile_of(feature), crate)

      # kdl 4.7.1, for v1, brings a miette of its own beside ferro-miette's.
      version = theirs.to_h.fetch(crate)

      assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), crate, version), crate
    end
  end

  def test_the_gem_takes_the_patched_magnus_from_ferro_magnus_s_path
    patch = /^\[patch\.crates-io\]\nmagnus = \{ path = "([^"]+)" \}$/
    theirs = File.read(File.join(File.dirname(KdlSuite.lib_of("ferro/magnus")), "Cargo.toml"))[patch, 1]

    assert_equal "vendor/magnus_magnus", theirs
    assert_equal theirs, File.read(File.join(ROOT, "Cargo.toml"))[patch, 1]
  end

  def test_the_release_profile_is_ferro_rb_sys_s
    rb_sys = File.dirname(KdlSuite.lib_of("ferro/rb_sys"))
    theirs, ours = [rb_sys, ROOT].map do |dir|
      File.read(File.join(dir, "Cargo.toml"))[/^\[profile\.release\]\n(?:[^\[\n].*\n)+/]
    end

    refute_nil theirs
    assert_equal theirs, ours
  end
end
