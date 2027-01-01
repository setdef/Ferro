# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the kdl it binds in one place a user reads (README), one a
# tool reads (metadata), and two Cargo reads (manifest, lockfile), and the
# releases of the gems it runs on where RubyGems reads them (the gemspec)
# and where the build reads them (needs.yml). They must agree.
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

  # kdl's default features are span and serde. The gem builds both in,
  # offers the v1 features at install, and pins serde at the version Cargo
  # locks for kdl's (gems/kdl/docs/contributors/design.md, "Cargo features"
  # and "Dependencies").
  def test_the_manifest_pins_that_kdl_with_its_span_and_serde_features
    manifest = File.read(File.join(ROOT, "ext/ferro_kdl/Cargo.toml"))

    assert_includes manifest,
      %(kdl = { version = "=#{locked('kdl')}", default-features = false, features = ["span", "serde"] })
    assert_includes manifest, %(serde = "=#{locked('serde')}")
  end

  # Each of the gem's three crates names kdl and serde, and the core and the
  # library miette, and Cargo would build a second copy of one at another
  # version.
  def test_the_gem_s_crates_ask_for_the_same_kdl_miette_and_serde
    extension, core, library = %w[ferro_kdl ferro_kdl_core ferro_kdl_dylib].map do |crate|
      File.read(File.join(ROOT, "ext", crate, "Cargo.toml")).scan(/^(?:kdl|miette|serde) = .*$/).sort
    end

    assert_equal 3, core.size
    assert_equal core, library
    assert_equal core.grep_v(/^miette/), extension
  end

  def test_the_readme_names_that_kdl
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "kdl #{locked('kdl')}"
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_kdl", "needs.yml"))

    assert_equal(
      {
        "ferro-std" => Ferro::Std::VERSION,
        "ferro-rb_sys" => Ferro::RbSys::VERSION,
        "ferro-bytes" => Ferro::Bytes::VERSION,
        "ferro-magnus" => Ferro::Magnus::VERSION,
        "ferro-memchr" => Ferro::Memchr::VERSION,
        "ferro-cfg_if" => Ferro::CfgIf::VERSION,
        "ferro-once_cell" => Ferro::OnceCell::VERSION,
        "ferro-num_traits" => Ferro::NumTraits::VERSION,
        "ferro-serde_core" => Ferro::SerdeCore::VERSION,
        "ferro-serde" => Ferro::Serde::VERSION,
        "ferro-unicode_width" => Ferro::UnicodeWidth::VERSION,
        "ferro-miette" => Ferro::Miette::VERSION,
      },
      needs
    )
    needs.each do |name, version|
      assert_equal Gem::Requirement.new("= #{version}"), SPEC.dependencies.find { |dependency| dependency.name == name }.requirement
    end
  end

  def test_the_gem_takes_kdls_license_and_ruby_4
    assert_equal ["Apache-2.0"], SPEC.licenses
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end

  # Apache-2.0, section 4(d), asks that the NOTICE of a work travel with
  # what is derived from it.
  def test_the_package_carries_kdls_notice_as_the_crate_ships_it
    notice = File.join(KdlSuite.crate_dir, "NOTICE")

    assert_equal File.read(notice), File.read(File.join(ROOT, "NOTICE"))
    assert_includes SPEC.files, "NOTICE"
  end
end
