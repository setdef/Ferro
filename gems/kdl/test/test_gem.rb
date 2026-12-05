# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# The gem names the kdl it binds in one place a user reads (README), one a
# tool reads (metadata), and two Cargo reads (manifest, lockfile). They must
# agree.
class TestGem < Minitest::Test
  ROOT = KdlSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-kdl.gemspec"))

  private def locked(name)
    # The newest, since the lockfile also locks kdl 4.7.1 for the v1
    # feature, and miette 5 beside the miette kdl 6.7.1 uses.
    File.read(File.join(ROOT, "Cargo.lock")).scan(/^name = "#{name}"\nversion = "([^"]+)"$/).flatten
      .max_by { |each| Gem::Version.new(each) }
  end

  def test_the_metadata_names_the_locked_kdl
    assert_equal locked("kdl"), SPEC.metadata.fetch("kdl_version")
  end

  # kdl's default features are span and serde. The gem builds both in and
  # leaves the v1 features for the slice that binds what they add, and pins
  # serde at the version Cargo locks for kdl's
  # (docs/contributors/design/gems/kdl.md, "Cargo features", "Dependency").
  def test_the_manifest_pins_that_kdl_with_its_span_and_serde_features
    manifest = File.read(File.join(ROOT, "ext/ferro_kdl/Cargo.toml"))

    assert_includes manifest,
      %(kdl = { version = "=#{locked('kdl')}", default-features = false, features = ["span", "serde"] })
    assert_includes manifest, %(serde = "=#{locked('serde')}")
  end

  def test_the_readme_names_that_kdl
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "kdl #{locked('kdl')}"
  end

  def test_the_gem_takes_kdls_license_and_ruby_4
    assert_equal ["Apache-2.0"], SPEC.licenses
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end

  # Apache-2.0, section 4(d), asks that the NOTICE of a work travel with
  # what is derived from it (docs/contributors/design/gems/kdl.md,
  # "Licenses").
  def test_the_package_carries_kdls_notice_as_the_crate_ships_it
    notice = File.join(KdlSuite.crate_dir, "NOTICE")

    assert_equal File.read(notice), File.read(File.join(ROOT, "NOTICE"))
    assert_includes SPEC.files, "NOTICE"
  end
end
