# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the dpi it binds in one place a user reads (README), one a
# tool reads (metadata), and two Cargo reads (manifest, lockfile), and the
# releases of the gems it runs on where RubyGems reads them (the gemspec) and
# where the build reads them (needs.yml). They must agree.
class TestGem < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-dpi.gemspec"))

  private def locked(name)
    File.read(File.join(ROOT, "Cargo.lock"))[/^name = "#{name}"\nversion = "([^"]+)"$/, 1]
  end

  def test_the_metadata_names_the_locked_dpi
    assert_equal locked("dpi"), SPEC.metadata.fetch("dpi_version")
  end

  # The library is built with dpi's default feature, std, which every Ferro
  # program asks for (gems/dpi/docs/contributors/design.md, "dpi's
  # features"). With std, dpi's code is under Apache-2.0 alone.
  def test_the_manifests_pin_that_dpi_with_its_default_features
    %w[ferro_dpi ferro_dpi_core ferro_dpi_dylib].each do |crate|
      line = File.read(File.join(ROOT, "ext", crate, "Cargo.toml"))[/^dpi = .*$/]

      assert_equal %(dpi = "=#{locked('dpi')}"), line, crate
    end
  end

  def test_the_readme_names_that_dpi
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "dpi #{locked('dpi')}"
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_dpi", "needs.yml"))

    assert_equal(
      {
        "ferro-std" => Ferro::Std::VERSION,
        "ferro-rb_sys" => Ferro::RbSys::VERSION,
        "ferro-bytes" => Ferro::Bytes::VERSION,
        "ferro-magnus" => Ferro::Magnus::VERSION,
      },
      needs
    )
    needs.each do |name, version|
      assert_equal Gem::Requirement.new("= #{version}"), SPEC.dependencies.find { |dependency| dependency.name == name }.requirement
    end
  end

  def test_the_gem_takes_the_license_dpi_is_under_with_std_and_ruby_4
    assert_equal %w[Apache-2.0], SPEC.licenses
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end

  def test_the_version_is_semantic
    assert_match(/\A\d+\.\d+\.\d+\z/, Ferro::Dpi::VERSION)
  end
end
