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
# (gems/notify_rust/docs/contributors/design.md, "The crates it
# shares"). The fixture that stands for a gem that uses this one locks and
# builds notify-rust and the crates below it as this gem does.
class TestLockfile < Minitest::Test
  include NotifySuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The crate of each gem whose library this one uses, by the gem's
  # feature: the gem's name, with a hyphen for each underscore where the
  # gem's lockfile lists that. ferro-std's std comes with rustc, and no
  # lockfile lists it.
  CRATES = (NEEDED_FEATURES - ["ferro/std"]).to_h do |feature|
    lockfile = File.read(File.join(NotifySuite.dir_of(feature), "Cargo.lock"))
    name = feature.delete_prefix("ferro/")
    [feature, lockfile.include?(%(name = "#{name}"\n)) ? name : name.tr("_", "-")]
  end.freeze

  # The crates that have a gem, each by the folder of its gem under gems/.
  GEM_CRATES = Dir.children(File.join(ROOT, "..")).flat_map { |name| [name, name.tr("_", "-")] }.uniq.freeze

  # The arguments of each build the gem offers on Linux, the default first.
  LINUX_SETS = [
    [],
    %w[--features=d],
    %w[--features=d_vendored],
    %w[--no-default-features --features=d],
    %w[--no-default-features --features=d_vendored],
  ].freeze

  # Each build the gem offers: its target, and the arguments that choose it.
  # cargo tree reads a lockfile and builds nothing, so every system's builds
  # are asked about wherever the test runs.
  SETS = {
    "x86_64-unknown-linux-gnu" => LINUX_SETS,
    "aarch64-unknown-linux-gnu" => LINUX_SETS,
    "aarch64-apple-darwin" => [[], %w[--features=preview-macos-un]],
    "x86_64-pc-windows-gnullvm" => [[]],
    "aarch64-pc-windows-gnullvm" => [[]],
  }.flat_map { |target, sets| sets.map { |set| [target, set] } }.freeze

  # What Cargo's tree prints in +dir+ for +arguments+, a line for each
  # crate, less the paths. The lines are compared, so they take no color,
  # which CARGO_TERM_COLOR asks for in CI.
  def self.tree(dir, *arguments)
    command = ["cargo", "tree", "--color", "never", "--offline", "--locked", "--prefix", "none", "-f", "{p}|{f}", *arguments]
    output, errors, status = Open3.capture3(NotifySuite::UNBUNDLED, *command, chdir: dir)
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
  BUILDS = SETS.to_h do |target, set|
    [[target, set], tree(ROOT, "-p", "ferro_notify_rust", "-e", "normal,build", "--target", target, *set)]
  end.freeze

  # The names of the crates of the extension's program, on each system, in
  # each option set.
  PROGRAMS = SETS.to_h do |target, set|
    names = tree(ROOT, "-p", "ferro_notify_rust", "-e", "normal,no-proc-macro", "--target", target, *set).map { |line| line[/\A\S+/] }
    [[target, set], names - %w[notify-rust ferro_notify_rust ferro_notify_rust_core ferro_notify_rust_dylib]]
  end.freeze

  # For each build, the crates whose libraries notify-rust's library links, by
  # its own dependencies, and the names of the crates of its program without any
  # of those libraries, so that a crate that only its library brings is not
  # in the program.
  TAKEN = SETS.to_h do |target, set|
    # The library has no default feature, so the extension's is named here.
    chosen = set.include?("--no-default-features") ? set : [*set, "--features=z"]
    taken = tree(ROOT, "-p", "ferro_notify_rust_dylib", "-e", "normal", "--depth", "1", "--target", target, *chosen)
      .filter_map { |line| line[/\Aferro_(\w+)_dylib /, 1] }.reject { |name| name == "notify_rust" }.map { |name| CRATES.fetch("ferro/#{name}") }
    [[target, set], taken]
  end.freeze
  UNAIDED = SETS.to_h do |target, set|
    libraries = PROGRAMS.fetch([target, set]).grep(/\Aferro_\w+_dylib\z/)
    without = libraries.flat_map { |library| ["--prune", library] }
    lines = tree(ROOT, "-p", "ferro_notify_rust", "-e", "normal,no-proc-macro", "--target", target, *set, *without)
    [[target, set], lines.map { |line| line[/\A\S+/] }]
  end.freeze

  # Each library's crate on each system and option set whose program holds
  # it, as its own gem builds it and the crates below it.
  OWNERS = CRATES.to_a.product(SETS).filter_map do |(feature, name), (target, set)|
    next unless PROGRAMS.fetch([target, set]).include?(name)

    [[name, target, set], features_below(NotifySuite.dir_of(feature), name, target)]
  end.to_h.freeze

  def test_every_crate_of_the_program_that_has_a_gem_comes_from_that_gem
    PROGRAMS.each do |(target, set), program|
      shared = program.grep_v(/\Aferro_/) & GEM_CRATES

      assert_empty shared - CRATES.values, "#{target} #{set}"
    end
  end

  def test_notify_rusts_library_links_no_library_whose_crate_the_program_lacks
    TAKEN.each do |(target, set), taken|
      refute_empty taken
      assert_empty taken - UNAIDED.fetch([target, set]), "#{target} #{set}"
    end
  end

  def test_the_gem_needs_no_gem_whose_crate_every_program_lacks
    assert_empty CRATES.values - UNAIDED.values.flatten
  end

  # notify-rust's images feature asks image for avif, which brings in rav1e,
  # an AV1 encoder, and ferro-image's library is built without it
  # (gems/image/docs/contributors/design.md, "image's features").
  def test_no_build_holds_the_av1_encoder
    BUILDS.each { |(target, set), lines| assert_empty lines.grep(/\A(?:ravif|rav1e) v/), "#{target} #{set}" }
  end

  def test_each_librarys_crate_and_those_below_it_build_as_its_gem_builds_them
    refute_empty OWNERS
    OWNERS.each do |(name, target, set), theirs|
      assert_empty theirs - BUILDS.fetch([target, set]), "#{name}'s gem builds it, or a crate below it, otherwise on #{target} #{set}"
    end
  end

  # The crates that the lockfile in +dir+ locks, each as its name and version,
  # but for +extension+, which that workspace builds.
  private def locked(dir, extension)
    File.read(File.join(dir, "Cargo.lock")).scan(/^name = "([^"]+)"\nversion = "([^"]+)"$/).reject { |name, _| name == extension }
  end

  # A lockfile locks the crates of every feature, so this holds for each option
  # set.
  def test_the_fixture_locks_every_crate_as_the_gem_does
    ours = locked(ROOT, "ferro_notify_rust")

    assert_operator ours.size, :>, 100
    assert_equal ours.sort, locked(FIXTURE, "dependent").sort
  end

  def test_the_gem_takes_the_patched_magnus_from_ferro_magnuss_path
    patch = /^\[patch\.crates-io\]\nmagnus = \{ path = "([^"]+)" \}$/
    theirs = File.read(File.join(NotifySuite.dir_of("ferro/magnus"), "Cargo.toml"))[patch, 1]

    assert_equal "vendor/magnus_magnus", theirs
    assert_equal theirs, File.read(File.join(ROOT, "Cargo.toml"))[patch, 1]
    assert_equal theirs, File.read(File.join(FIXTURE, "Cargo.toml"))[patch, 1]
  end

  def test_the_release_profile_is_ferro_rb_syss
    theirs, ours, fixture = [NotifySuite.dir_of("ferro/rb_sys"), ROOT, FIXTURE].map do |dir|
      File.read(File.join(dir, "Cargo.toml"))[/^\[profile\.release\]\n(?:[^\[\n].*\n)+/]
    end

    refute_nil theirs
    assert_equal theirs, ours
    assert_equal theirs, fixture
  end
end
