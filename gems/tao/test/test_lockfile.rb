# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"
require "open3"
# ferro-std's toolchain, as ext/ferro_tao/extconf.rb loads it, for the
# target the libraries build for.
require File.join(File.dirname(TaoSuite.lib_of("ferro/std")), "ext", "ferro_std", "toolchain")

# An extension built against another gem's shared library imports its
# symbols by names that Cargo's hash of the crate's build makes, which takes
# in the crate's version and features, those of every crate below it, proc
# macros and build scripts' crates among them, and the release profile
# (gems/rb_sys/docs/contributors/design.md, "A gem that uses ferro-rb_sys"),
# and, for the patched magnus, its path in the workspace
# (gems/magnus/docs/contributors/design.md, "magnus's path"). So this gem
# locks and builds the crate of each library it uses as that library's gem
# does.
class TestLockfile < Minitest::Test
  include TaoSuite

  # The crates whose names hold a hyphen, by their gems' features.
  HYPHENATED = { "ferro/rb_sys" => "rb-sys" }.freeze

  # The crate of each gem whose library the extension uses, by the gem's
  # feature. ferro-std's std comes with rustc, and no lockfile lists it.
  CRATES = (NEEDED_FEATURES - ["ferro/std"]).to_h do |feature|
    [feature, HYPHENATED.fetch(feature) { feature.delete_prefix("ferro/") }]
  end.freeze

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

  # The crate +name+ and each crate below it that +dir+'s workspace builds for
  # this system, each with the features it builds them with: what Cargo's
  # tree lists for the newest version the workspace locks, less the paths.
  def self.features_below(dir, name)
    version = File.read(File.join(dir, "Cargo.lock")).scan(/^name = "#{name}"\nversion = "([^"]+)"$/).flatten
      .max_by { |each| Gem::Version.new(each) }
    target = FerroStdToolchain.of.target
    command = %W[cargo tree --offline --locked -p #{name}@#{version} -e normal,build --prefix none -f {p}|{f}]
    command.push("--target", target) if target
    output, errors, status = Open3.capture3(UNBUNDLED, *command, chdir: dir)
    raise "cargo tree failed in #{dir}:\n#{errors}" unless status.success?

    output.lines(chomp: true).grep_v(/\A(?:\[|\z)/).map { |line| line.delete_suffix(" (*)").sub(%r{ \((?:/|[A-Z]:)[^)]*\)}, "") }.uniq.sort
  end

  # Each library's crate that this system's build of the gem has, as its own
  # gem builds it and as this one does. Asked as the file loads, not inside a
  # test: Cargo waits for its package cache, which another build may hold
  # past the test watchdog's limit.
  FEATURES = CRATES.filter_map do |feature, name|
    ours = locked_below(File.join(ROOT, "Cargo.lock"), name)
    next if ours.empty?

    owner = File.dirname(TaoSuite.lib_of(feature))
    [name, [features_below(owner, name), features_below(ROOT, name)]]
  end.to_h.freeze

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

  def test_each_librarys_crate_and_those_below_it_build_as_its_gem_builds_them
    refute_empty FEATURES
    FEATURES.each do |name, (theirs, ours)|
      assert_equal theirs, ours, "#{name}'s gem builds it, or a crate below it, otherwise"
    end
  end

  def test_the_gem_takes_the_patched_magnus_from_ferro_magnuss_path
    patch = /^\[patch\.crates-io\]\nmagnus = \{ path = "([^"]+)" \}$/
    theirs = File.read(File.join(File.dirname(TaoSuite.lib_of("ferro/magnus")), "Cargo.toml"))[patch, 1]

    assert_equal "vendor/magnus_magnus", theirs
    assert_equal theirs, File.read(File.join(ROOT, "Cargo.toml"))[patch, 1]
  end

  def test_the_release_profile_is_ferro_rb_syss
    theirs, ours = [File.dirname(TaoSuite.lib_of("ferro/rb_sys")), ROOT].map do |dir|
      File.read(File.join(dir, "Cargo.toml"))[/^\[profile\.release\]\n(?:[^\[\n].*\n)+/]
    end

    refute_nil theirs
    assert_equal theirs, ours
  end
end
