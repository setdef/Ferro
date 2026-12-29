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
# that gem does, with the same features on each system that builds it, and the
# fixture that stands for a gem that uses this one
# locks and builds global-hotkey and the crates below it as this gem does.
class TestLockfile < Minitest::Test
  include HotkeySuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The crates whose names have hyphens, by their gems' features.
  HYPHENATED = %w[
    rb_sys
    crossbeam_utils
    crossbeam_channel
    objc2_core_foundation
    objc2_foundation
    objc2_core_graphics
    objc2_uniform_type_identifiers
    objc2_app_kit
  ].to_h { |name| ["ferro/#{name}", name.tr("_", "-")] }.freeze

  # Each gem this one requires that carries a crate's library, by its
  # feature, with that crate's name. std's crate comes with rustc, so no
  # lockfile lists it.
  CRATES = NEEDED_FEATURES.drop(1).to_h do |feature|
    [feature, HYPHENATED.fetch(feature) { feature.delete_prefix("ferro/") }]
  end.freeze

  # The systems' targets, so that each is asked about the same way wherever
  # the test runs: cargo tree reads a lockfile and builds nothing.
  TARGETS = %w[x86_64-unknown-linux-gnu aarch64-apple-darwin x86_64-pc-windows-gnullvm].freeze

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

  # The crate +name+ and each crate below it that the workspace in +dir+
  # builds for +target+, each with the features it builds them with, as
  # Cargo's tree lists them, less the paths; nothing where the workspace
  # builds no such crate for +target+. The lines are compared, so they take
  # no color, which CARGO_TERM_COLOR asks for in CI.
  def self.features_below(dir, name, target)
    versions = File.read(File.join(dir, "Cargo.lock")).scan(/^name = "#{name}"\nversion = "([^"]+)"$/).flatten
    version = versions.max_by { |each| Gem::Version.new(each) }
    command = %W[cargo tree --color never --offline --locked -p #{name}@#{version} -e normal,build --prefix none -f {p}|{f} --target #{target}]
    output, errors, status = Open3.capture3(HotkeySuite::UNBUNDLED, *command, chdir: dir)
    raise "cargo tree failed in #{dir}:\n#{errors}" unless status.success?

    output.lines(chomp: true).grep_v(/\A(?:\[|\z)/).map { |line| line.delete_suffix(" (*)").sub(%r{ \((?:/|[A-Z]:)[^)]*\)}, "") }.uniq.sort
  end

  # Each library's crate on each system, as its own gem builds it and as this
  # one does. Asked as the file loads, not inside a test: Cargo waits for its
  # package cache, which another build may hold past the test watchdog's
  # limit.
  FEATURES = CRATES.to_a.product(TARGETS).to_h do |(feature, name), target|
    dir = File.dirname(HotkeySuite.lib_of(feature))
    [[name, target], [features_below(dir, name, target), features_below(HotkeySuite::ROOT, name, target)]]
  end.freeze

  # A crate that this gem's program doesn't build for a system is one whose
  # gem's library isn't there either.
  def test_each_library_s_crate_and_those_below_it_build_as_its_gem_builds_them
    FEATURES.each do |(name, target), (theirs, ours)|
      next assert_empty(ours, "#{name} on #{target}") if ours.empty?

      assert_equal theirs, ours, "#{name}'s gem builds it, or a crate below it, otherwise on #{target}"
    end
    assert_empty CRATES.values.reject { |name| TARGETS.any? { |target| FEATURES.fetch([name, target]).last.any? } }
  end

  # The lockfile of the gem whose feature is +feature+.
  private def lockfile_of(feature)
    File.join(File.dirname(HotkeySuite.lib_of(feature)), "Cargo.lock")
  end

  def test_the_gem_locks_each_crate_of_another_gem_s_library_as_that_gem_does
    CRATES.each do |feature, crate|
      theirs = TestLockfile.locked_below(lockfile_of(feature), crate)

      refute_empty theirs, crate
      assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), crate), crate
    end
  end

  def test_the_fixture_locks_global_hotkey_and_the_crates_below_it_as_the_gem_does
    ours = TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "global-hotkey")

    assert_includes ours, %w[global-hotkey 0.11.0]
    assert_equal ours, TestLockfile.locked_below(File.join(FIXTURE, "Cargo.lock"), "global-hotkey")
  end

  def test_the_fixture_locks_rb_sys_and_the_crates_below_it_as_the_gem_does
    ours = TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "rb-sys")

    assert_operator ours.size, :>, 1
    assert_equal ours, TestLockfile.locked_below(File.join(FIXTURE, "Cargo.lock"), "rb-sys")
  end

  def test_the_gem_takes_the_patched_magnus_from_ferro_magnus_s_path
    patch = /^\[patch\.crates-io\]\nmagnus = \{ path = "([^"]+)" \}$/
    theirs = File.read(File.join(File.dirname(HotkeySuite.lib_of("ferro/magnus")), "Cargo.toml"))[patch, 1]

    assert_equal "vendor/magnus_magnus", theirs
    assert_equal theirs, File.read(File.join(ROOT, "Cargo.toml"))[patch, 1]
    assert_equal theirs, File.read(File.join(FIXTURE, "Cargo.toml"))[patch, 1]
  end

  def test_the_release_profile_is_ferro_rb_sys_s
    rb_sys = File.dirname(HotkeySuite.lib_of("ferro/rb_sys"))
    theirs, ours, fixture = [rb_sys, ROOT, FIXTURE].map do |dir|
      File.read(File.join(dir, "Cargo.toml"))[/^\[profile\.release\]\n(?:[^\[\n].*\n)+/]
    end

    refute_nil theirs
    assert_equal theirs, ours
    assert_equal theirs, fixture
  end
end
