# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The gem names the usage-lib it binds in one place a user reads (README),
# one a tool reads (metadata), and two Cargo reads (manifest, lockfile), and
# the releases of the gems it runs on where RubyGems reads them (the gemspec)
# and where the build reads them (needs.yml). They must agree.
class TestGem < Minitest::Test
  ROOT = UsageSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-usage_lib.gemspec"))

  private def locked(name)
    File.read(File.join(ROOT, "Cargo.lock"))[/^name = "#{name}"\nversion = "([^"]+)"$/, 1]
  end

  def test_the_metadata_names_the_locked_usage_lib
    assert_equal locked("usage-lib"), SPEC.metadata.fetch("usage_lib_version")
  end

  # The crate's default features come from the native crate's own default,
  # so --no-default-features can leave them out, and that default is the
  # crate's, and its miette feature is built in on the dependency line
  # (docs/contributors/design/cargo-features.md).
  def test_the_manifest_pins_that_usage_lib_with_its_defaults
    manifest = File.read(File.join(ROOT, "ext/ferro_usage_lib/Cargo.toml"))

    assert_equal %(usage-lib = { version = "=#{locked('usage-lib')}", default-features = false, features = ["miette"] }),
      manifest[/^usage-lib = .*$/]
    assert_equal 'default = ["docs"]', manifest[/^default = .*$/]
  end

  # usage-lib 7.6.0 declares roff = ["manpage"] and no cfg in its source tests
  # the feature, so no option set builds roff alone: --features=roff builds
  # what manpage does, because the gem's roff turns manpage on. The gem's
  # core crate takes each feature too.
  # (docs/contributors/design.md, "Cargo features").
  def test_roff_turns_on_manpage_as_usage_lib_does
    manifest = File.read(File.join(ROOT, "ext/ferro_usage_lib/Cargo.toml"))

    assert_equal 'roff = ["usage-lib/roff", "manpage", "ferro_usage_lib_core/roff", "ferro_usage_lib_dylib/roff"]', manifest[/^roff = .*$/]
  end

  def test_the_readme_names_that_usage_lib
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "usage-lib #{locked('usage-lib')}"
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_usage_lib", "needs.yml"))
    beside = UsageSuite::NEEDED_FEATURES.to_h do |feature|
      name = feature.sub("/", "-")
      dir = File.dirname(UsageSuite.lib_of(feature))
      [name, Gem::Specification.load(File.join(dir, "#{name}.gemspec")).version.to_s]
    end

    assert_equal beside, needs
    needs.each do |name, version|
      assert_equal Gem::Requirement.new("= #{version}"), SPEC.dependencies.find { |dependency| dependency.name == name }.requirement
    end
  end

  # The core and the library name usage-lib and miette, and the extension
  # usage-lib, and Cargo would build a second copy of one at another version.
  def test_the_gem_s_crates_ask_for_the_same_usage_lib_and_miette
    extension, core, library = %w[ferro_usage_lib ferro_usage_lib_core ferro_usage_lib_dylib].map do |crate|
      File.read(File.join(ROOT, "ext", crate, "Cargo.toml")).scan(/^(?:usage-lib|miette) = .*$/).sort
    end

    assert_equal 2, core.size
    assert_equal core, library
    assert_equal core.grep(/^usage-lib /), extension
  end

  def test_the_gem_is_mit_as_usage_lib_is
    assert_equal ["MIT"], SPEC.licenses
  end
end
