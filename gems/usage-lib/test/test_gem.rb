# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The gem names the usage-lib it binds in one place a user reads (README),
# one a tool reads (metadata), and two Cargo reads (manifest, lockfile).
# They must agree.
class TestGem < Minitest::Test
  ROOT = UsageSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-usage-lib.gemspec"))

  private def locked(name)
    File.read(File.join(ROOT, "Cargo.lock"))[/^name = "#{name}"\nversion = "([^"]+)"$/, 1]
  end

  def test_the_metadata_names_the_locked_usage_lib
    assert_equal locked("usage-lib"), SPEC.metadata.fetch("usage_lib_version")
  end

  # The crate's default features are built, and no other
  # (doc/contributors/design/cargo-features.md).
  def test_the_manifest_pins_that_usage_lib_with_its_defaults
    line = File.read(File.join(ROOT, "ext/ferro_usage/Cargo.toml"))[/^usage-lib = .*$/]

    assert_equal %(usage-lib = "=#{locked('usage-lib')}"), line
  end

  def test_the_readme_names_that_usage_lib
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "usage-lib #{locked('usage-lib')}"
  end

  def test_the_gem_is_mit_as_usage_lib_is
    assert_equal ["MIT"], SPEC.licenses
  end
end
