# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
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
# rb-sys, icu_properties, and the crates below it as this gem does.
class TestLockfile < Minitest::Test
  ROOT = IcuPropertiesSuite::ROOT
  RB_SYS = File.expand_path("../rb_sys", ROOT)
  BYTES = File.expand_path("../bytes", ROOT)
  MAGNUS = File.expand_path("../magnus", ROOT)
  STABLE_DEREF_TRAIT = File.expand_path("../stable_deref_trait", ROOT)
  ZEROFROM = File.expand_path("../zerofrom", ROOT)
  YOKE = File.expand_path("../yoke", ROOT)
  ZEROVEC = File.expand_path("../zerovec", ROOT)
  TINYSTR = File.expand_path("../tinystr", ROOT)
  LITEMAP = File.expand_path("../litemap", ROOT)
  WRITEABLE = File.expand_path("../writeable", ROOT)
  ZEROTRIE = File.expand_path("../zerotrie", ROOT)
  ICU_LOCALE_CORE = File.expand_path("../icu_locale_core", ROOT)
  POTENTIAL_UTF = File.expand_path("../potential_utf", ROOT)
  UTF8_ITER = File.expand_path("../utf8_iter", ROOT)
  ICU_COLLECTIONS = File.expand_path("../icu_collections", ROOT)
  ICU_PROVIDER = File.expand_path("../icu_provider", ROOT)
  ICU_PROPERTIES_DATA = File.expand_path("../icu_properties_data", ROOT)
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

  def test_the_gem_locks_zerofrom_and_the_crates_below_it_as_ferro_zerofrom_does
    theirs = TestLockfile.locked_below(File.join(ZEROFROM, "Cargo.lock"), "zerofrom")

    assert_includes theirs, ["zerofrom", "0.1.8"]
    assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "zerofrom")
  end

  def test_the_gem_locks_stable_deref_trait_as_ferro_stable_deref_trait_does
    theirs = TestLockfile.locked(File.join(STABLE_DEREF_TRAIT, "Cargo.lock"), "stable_deref_trait")

    assert_equal ["1.2.1"], theirs
    assert_equal theirs, TestLockfile.locked(File.join(ROOT, "Cargo.lock"), "stable_deref_trait")
  end

  def test_the_gem_locks_yoke_and_the_crates_below_it_as_ferro_yoke_does
    theirs = TestLockfile.locked_below(File.join(YOKE, "Cargo.lock"), "yoke")

    assert_includes theirs, ["yoke", "0.8.4"]
    assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "yoke")
  end

  def test_the_gem_locks_zerovec_and_the_crates_below_it_as_ferro_zerovec_does
    theirs = TestLockfile.locked_below(File.join(ZEROVEC, "Cargo.lock"), "zerovec")

    assert_includes theirs, ["zerovec", "0.11.9"]
    assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "zerovec")
  end

  def test_the_gem_locks_tinystr_and_the_crates_below_it_as_ferro_tinystr_does
    theirs = TestLockfile.locked_below(File.join(TINYSTR, "Cargo.lock"), "tinystr")

    assert_includes theirs, ["tinystr", "0.8.5"]
    assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "tinystr")
  end

  def test_the_gem_locks_litemap_as_ferro_litemap_does
    theirs = TestLockfile.locked(File.join(LITEMAP, "Cargo.lock"), "litemap")

    assert_equal ["0.8.3"], theirs
    assert_equal theirs, TestLockfile.locked(File.join(ROOT, "Cargo.lock"), "litemap")
  end

  def test_the_gem_locks_writeable_as_ferro_writeable_does
    theirs = TestLockfile.locked(File.join(WRITEABLE, "Cargo.lock"), "writeable")

    assert_equal ["0.6.4"], theirs
    assert_equal theirs, TestLockfile.locked(File.join(ROOT, "Cargo.lock"), "writeable")
  end

  def test_the_gem_locks_zerotrie_and_the_crates_below_it_as_ferro_zerotrie_does
    theirs = TestLockfile.locked_below(File.join(ZEROTRIE, "Cargo.lock"), "zerotrie")

    assert_includes theirs, ["zerotrie", "0.2.5"]
    assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "zerotrie")
  end

  def test_the_gem_locks_icu_locale_core_and_the_crates_below_it_as_ferro_icu_locale_core_does
    theirs = TestLockfile.locked_below(File.join(ICU_LOCALE_CORE, "Cargo.lock"), "icu_locale_core")

    assert_includes theirs, ["icu_locale_core", "2.4.0"]
    assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "icu_locale_core")
  end

  def test_the_gem_locks_potential_utf_and_the_crates_below_it_as_ferro_potential_utf_does
    theirs = TestLockfile.locked_below(File.join(POTENTIAL_UTF, "Cargo.lock"), "potential_utf")

    assert_includes theirs, ["potential_utf", "0.1.6"]
    assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "potential_utf")
  end

  def test_the_gem_locks_utf8_iter_and_the_crates_below_it_as_ferro_utf8_iter_does
    theirs = TestLockfile.locked_below(File.join(UTF8_ITER, "Cargo.lock"), "utf8_iter")

    assert_includes theirs, ["utf8_iter", "1.1.0"]
    assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "utf8_iter")
  end

  def test_the_gem_locks_icu_collections_and_the_crates_below_it_as_ferro_icu_collections_does
    theirs = TestLockfile.locked_below(File.join(ICU_COLLECTIONS, "Cargo.lock"), "icu_collections")

    assert_includes theirs, ["icu_collections", "2.4.0"]
    assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "icu_collections")
  end

  def test_the_gem_locks_icu_provider_and_the_crates_below_it_as_ferro_icu_provider_does
    theirs = TestLockfile.locked_below(File.join(ICU_PROVIDER, "Cargo.lock"), "icu_provider")

    assert_includes theirs, ["icu_provider", "2.4.0"]
    assert_equal theirs, TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "icu_provider")
  end

  def test_the_gem_locks_icu_properties_data_as_ferro_icu_properties_data_does
    theirs = TestLockfile.locked(File.join(ICU_PROPERTIES_DATA, "Cargo.lock"), "icu_properties_data")

    assert_equal ["2.4.0"], theirs
    assert_equal theirs, TestLockfile.locked(File.join(ROOT, "Cargo.lock"), "icu_properties_data")
  end

  def test_the_fixture_locks_icu_properties_and_the_crates_below_it_as_the_gem_does
    ours = TestLockfile.locked_below(File.join(ROOT, "Cargo.lock"), "icu_properties")

    assert_includes ours, ["icu_properties", "2.4.0"]
    assert_equal ours, TestLockfile.locked_below(File.join(FIXTURE, "Cargo.lock"), "icu_properties")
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
