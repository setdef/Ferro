# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "json"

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
  ROOT = ImageSuite::ROOT
  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The crate of each gem whose library this gem's Rust uses, by the gem's
  # folder. ferro-std's std comes with rustc, and no lockfile lists it.
  CRATES = {
    "rb_sys" => "rb-sys",
    "bytes" => "bytes",
    "magnus" => "magnus",
    "bitflags" => "bitflags",
    "cfg_if" => "cfg-if",
    "crossbeam_utils" => "crossbeam-utils",
    "either" => "either",
    "num_traits" => "num-traits",
    "smallvec" => "smallvec",
  }.freeze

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

  # The crate +name+ and each crate below it that +dir+'s workspace builds for
  # this system, each with the features it builds them with: what Cargo's
  # tree lists for the version the workspace locks, less the paths. The
  # lines are compared, so they take no color, which CARGO_TERM_COLOR asks
  # for in CI.
  def self.features_below(dir, name)
    version = locked(File.join(dir, "Cargo.lock"), name).max_by { |each| Gem::Version.new(each) }
    target = FerroStdToolchain.of.target
    command = %W[cargo tree --color never --offline --locked -p #{name}@#{version} -e normal,build --prefix none -f {p}|{f}]
    command.push("--target", target) if target
    output, errors, status = Open3.capture3(ImageSuite::UNBUNDLED, *command, chdir: dir)
    raise "cargo tree failed in #{dir}:\n#{errors}" unless status.success?

    output.lines(chomp: true).grep_v(/\A(?:\[|\z)/).map { |line| line.delete_suffix(" (*)").sub(%r{ \((?:/|[A-Z]:)[^)]*\)}, "") }.uniq.sort
  end

  # image's features as its release declares them, each with what it turns on.
  def self.declared_features
    output, errors, status = Open3.capture3(ImageSuite::UNBUNDLED, *%w[cargo metadata --offline --locked --format-version 1], chdir: ROOT)
    raise "cargo metadata failed in #{ROOT}:\n#{errors}" unless status.success?

    JSON.parse(output).fetch("packages").find { |package| package["name"] == "image" }.fetch("features")
  end

  DECLARED = declared_features

  # The features this gem builds image with.
  BUILT = features_below(ROOT, "image").grep(/\Aimage v/).first.split("|").last.split(",").freeze

  # Each library's crate, as its own gem builds it and as this one does.
  # Asked as the file loads, not inside a test: Cargo waits for its package
  # cache, which another build may hold past the test watchdog's limit.
  FEATURES = CRATES.to_h do |gem, name|
    [name, [features_below(File.expand_path("../#{gem}", ROOT), name), features_below(ROOT, name)]]
  end.freeze

  # Every feature that image's default features turn on, but avif
  # (gems/image/docs/contributors/design.md, "image's features").
  def test_the_library_builds_image_with_every_default_feature_but_avif
    defaults = DECLARED.fetch("default") + DECLARED.fetch("default-formats")

    assert_equal (defaults - %w[default-formats avif]).sort, BUILT.sort
  end

  def test_each_library_s_crate_and_those_below_it_build_as_its_gem_builds_them
    FEATURES.each do |name, (theirs, ours)|
      assert theirs.any? { |line| line.start_with?("#{name} v") }, "no #{name} in #{theirs.inspect}"
      assert_equal theirs, ours, "#{name}'s gem builds it, or a crate below it, otherwise"
    end
  end

  def test_each_is_locked_as_its_gem_locks_it
    CRATES.each do |gem, name|
      theirs = TestLockfile.locked_below(File.expand_path("../#{gem}/Cargo.lock", ROOT), name)

      refute_empty theirs
      assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), name), name
    end
  end

  def test_the_fixture_locks_image_and_the_crates_below_it_as_the_gem_does
    ours = TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "image")

    assert_includes ours, ["image", "0.25.10"]
    assert_equal ours, TestLockfile.locked_below(File.join(FIXTURE, "Cargo.lock"), "image")
  end

  def test_the_gem_takes_the_patched_magnus_from_ferro_magnus_s_path
    patch = /^\[patch\.crates-io\]\nmagnus = \{ path = "([^"]+)" \}$/
    theirs = File.read(File.expand_path("../magnus/Cargo.toml", ROOT))[patch, 1]

    assert_equal "vendor/magnus_magnus", theirs
    assert_equal theirs, File.read(File.join(ROOT, "Cargo.toml"))[patch, 1]
  end

  def test_the_release_profile_is_ferro_rb_sys_s
    theirs, ours, fixture = [File.expand_path("../rb_sys", ROOT), ROOT, FIXTURE].map do |dir|
      File.read(File.join(dir, "Cargo.toml"))[/^\[profile\.release\]\n(?:[^\[\n].*\n)+/]
    end

    refute_nil theirs
    assert_equal theirs, ours
    assert_equal theirs, fixture
  end
end
