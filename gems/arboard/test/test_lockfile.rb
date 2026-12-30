# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "open3"

# An extension built against another gem's shared library imports its
# symbols by names that Cargo's hash of the crate's build makes, which takes
# in the crate's version and features, those of every crate below it, and the
# release profile (gems/rb_sys/docs/contributors/design.md, "A gem that uses
# ferro-rb_sys"), and, for the patched magnus, its path in the workspace
# (gems/magnus/docs/contributors/design.md, "magnus's path"). So this gem
# locks and builds the crate of each library it uses as that library's gem
# does, and takes every crate its program shares from such a gem
# (gems/arboard/docs/contributors/design.md, "The crates"). The fixture that
# stands for a gem that uses this one locks and builds arboard and the crates
# below it as this gem does.
class TestLockfile < Minitest::Test
  include ClipboardSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The crates whose names have hyphens, by their gems' features.
  HYPHENATED = %w[
    rb_sys
    num_traits
    percent_encoding
    windows_link
    windows_sys
    objc2_core_foundation
    objc2_foundation
    objc2_core_graphics
    objc2_uniform_type_identifiers
    objc2_app_kit
    cfg_if
    crossbeam_utils
  ].to_h { |name| ["ferro/#{name}", name.tr("_", "-")] }.freeze

  # Each gem this one requires, by its feature, with its crate's name. std's
  # crate comes with rustc, so no lockfile lists it.
  CRATES = (NEEDED_FEATURES - ["ferro/std"]).to_h do |feature|
    [feature, HYPHENATED.fetch(feature) { feature.delete_prefix("ferro/") }]
  end.freeze

  # The crates that have a gem, each by the folder of its gem under gems/.
  GEM_CRATES = Dir.children(File.join(ROOT, "..")).flat_map { |name| [name, name.tr("_", "-")] }.uniq.freeze

  # The systems' targets, so that each is asked about the same way wherever
  # the test runs: cargo tree reads a lockfile and builds nothing.
  TARGETS = %w[x86_64-unknown-linux-gnu aarch64-apple-darwin x86_64-pc-windows-gnullvm].freeze

  # The arguments of each option set the gem offers, the default first.
  SETS = [[], ["--features=wayland-data-control"]].freeze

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

  # What Cargo's tree prints in +dir+ for +arguments+, a line for each
  # crate, less the paths. The lines are compared, so they take no color,
  # which CARGO_TERM_COLOR asks for in CI.
  def self.tree(dir, *arguments)
    command = ["cargo", "tree", "--color", "never", "--offline", "--locked", "--prefix", "none", "-f", "{p}|{f}", *arguments]
    output, errors, status = Open3.capture3(ClipboardSuite::UNBUNDLED, *command, chdir: dir)
    raise "cargo tree failed in #{dir}:\n#{errors}" unless status.success?

    output.lines(chomp: true).grep_v(/\A(?:\[|\z)/).map { |line| line.delete_suffix(" (*)").sub(%r{ \((?:/|[A-Z]:)[^)]*\)}, "") }.uniq.sort
  end

  # The crate +name+ and each crate below it that the workspace in +dir+
  # builds for +target+, each with the features it builds them with.
  def self.features_below(dir, name, target)
    version = File.read(File.join(dir, "Cargo.lock")).scan(/^name = "#{name}"\nversion = "([^"]+)"$/).flatten
      .max_by { |each| Gem::Version.new(each) }
    tree(dir, "-p", "#{name}@#{version}", "-e", "normal,build", "--target", target)
  end

  # Every crate the extension's build holds for each target and option set,
  # its build scripts' crates among them, each with its features. Asked as the
  # file loads, not inside a test, as the trees below are: Cargo waits for its
  # package cache, which another build may hold past the test watchdog's
  # limit.
  BUILDS = TARGETS.product(SETS).to_h do |target, set|
    [[target, set], tree(ROOT, "-p", "ferro_arboard", "-e", "normal,build", "--target", target, *set)]
  end.freeze

  # Each library's crate on each system and option set that builds it, as its
  # own gem builds it and the crates below it.
  OWNERS = CRATES.to_a.product(TARGETS, SETS).filter_map do |(feature, name), target, set|
    next unless BUILDS.fetch([target, set]).any? { |line| line.start_with?("#{name} v") }

    [[name, target, set], features_below(ClipboardSuite.dir_of(feature), name, target)]
  end.to_h.freeze

  # The names of the crates of the extension's program, on each system, in
  # each option set.
  PROGRAMS = TARGETS.product(SETS).to_h do |target, set|
    names = tree(ROOT, "-p", "ferro_arboard", "-e", "normal,no-proc-macro", "--target", target, *set).map { |line| line[/\A\S+/] }
    [[target, set], names - %w[arboard ferro_arboard ferro_arboard_core ferro_arboard_dylib]]
  end.freeze

  def test_every_crate_of_the_program_that_has_a_gem_comes_from_that_gem
    PROGRAMS.each do |(target, set), program|
      shared = program.grep_v(/\Aferro_/) & GEM_CRATES

      assert_includes shared, "image", "#{target} #{set}"
      assert_empty shared - CRATES.values, "#{target} #{set}"
    end
  end

  def test_the_gem_locks_each_crate_of_another_gems_library_as_that_gem_does
    CRATES.each do |feature, name|
      theirs = TestLockfile.locked_below(File.join(ClipboardSuite.dir_of(feature), "Cargo.lock"), name)

      refute_empty theirs, name
      assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), name), name
    end
  end

  # arboard's crates are those of both option sets, since a lockfile locks
  # each feature's.
  def test_the_fixture_locks_arboard_and_rb_sys_and_the_crates_below_them_as_the_gem_does
    %w[arboard rb-sys].each do |name|
      ours = TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), name)

      assert_operator ours.size, :>, 1, name
      assert_equal ours, TestLockfile.locked_below(File.join(FIXTURE, "Cargo.lock"), name), name
    end
    assert_includes TestLockfile.locked_below(File.join(FIXTURE, "Cargo.lock"), "arboard").map(&:first), "wl-clipboard-rs"
  end

  def test_each_librarys_crate_and_those_below_it_build_as_its_gem_builds_them
    refute_empty OWNERS
    OWNERS.each do |(name, target, set), theirs|
      assert_empty theirs - BUILDS.fetch([target, set]), "#{name}'s gem builds it, or a crate below it, otherwise on #{target} #{set}"
    end
  end

  def test_the_gem_takes_the_patched_magnus_from_ferro_magnuss_path
    patch = /^\[patch\.crates-io\]\nmagnus = \{ path = "([^"]+)" \}$/
    theirs = File.read(File.join(ClipboardSuite.dir_of("ferro/magnus"), "Cargo.toml"))[patch, 1]

    assert_equal "vendor/magnus_magnus", theirs
    assert_equal theirs, File.read(File.join(ROOT, "Cargo.toml"))[patch, 1]
    assert_equal theirs, File.read(File.join(FIXTURE, "Cargo.toml"))[patch, 1]
  end

  def test_the_release_profile_is_ferro_rb_syss
    theirs, ours, fixture = [ClipboardSuite.dir_of("ferro/rb_sys"), ROOT, FIXTURE].map do |dir|
      File.read(File.join(dir, "Cargo.toml"))[/^\[profile\.release\]\n(?:[^\[\n].*\n)+/]
    end

    refute_nil theirs
    assert_equal theirs, ours
    assert_equal theirs, fixture
  end
end
