# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

require "test_helper"
require "yaml"

# The gem names the release of icu_properties it binds where a tool
# reads it (metadata), where Cargo locks it (Cargo.lock), and where a user
# reads it (README), and the releases of the gems it runs on where
# RubyGems reads them (the gemspec) and where the build reads them
# (needs.yml). They must agree.
class TestGem < Minitest::Test
  ROOT = IcuPropertiesSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-icu_properties.gemspec"))

  # icu_properties's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "icu_properties"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_icu_properties
    assert_equal "2.4.0", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("icu_properties_version")
  end

  def test_the_readme_names_that_icu_properties
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "icu_properties #{LOCKED}"
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_icu_properties", "needs.yml"))

    assert_equal(
      {
        "ferro-std" => Ferro::Std::VERSION,
        "ferro-rb_sys" => Ferro::RbSys::VERSION,
        "ferro-bytes" => Ferro::Bytes::VERSION,
        "ferro-magnus" => Ferro::Magnus::VERSION,
        "ferro-stable_deref_trait" => Ferro::StableDerefTrait::VERSION,
        "ferro-zerofrom" => Ferro::Zerofrom::VERSION,
        "ferro-yoke" => Ferro::Yoke::VERSION,
        "ferro-zerovec" => Ferro::Zerovec::VERSION,
        "ferro-tinystr" => Ferro::Tinystr::VERSION,
        "ferro-litemap" => Ferro::Litemap::VERSION,
        "ferro-writeable" => Ferro::Writeable::VERSION,
        "ferro-zerotrie" => Ferro::Zerotrie::VERSION,
        "ferro-icu_locale_core" => Ferro::IcuLocaleCore::VERSION,
        "ferro-potential_utf" => Ferro::PotentialUtf::VERSION,
        "ferro-utf8_iter" => Ferro::Utf8Iter::VERSION,
        "ferro-icu_collections" => Ferro::IcuCollections::VERSION,
        "ferro-icu_provider" => Ferro::IcuProvider::VERSION,
        "ferro-icu_properties_data" => Ferro::IcuPropertiesData::VERSION,
      },
      needs
    )
    needs.each do |name, version|
      assert_equal Gem::Requirement.new("= #{version}"), SPEC.dependencies.find { |dependency| dependency.name == name }.requirement
    end
  end

  def test_the_gem_takes_icu_properties_s_license_and_ruby_4
    assert_equal %w[Unicode-3.0], SPEC.licenses
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
