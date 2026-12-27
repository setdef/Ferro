# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the release of smallvec it binds where a tool
# reads it (metadata), where Cargo locks it (Cargo.lock), and where a user
# reads it (README), and the releases of the gems it runs on where
# RubyGems reads them (the gemspec) and where the build reads them
# (needs.yml). They must agree.
class TestGem < Minitest::Test
  ROOT = SmallvecSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-smallvec.gemspec"))

  # smallvec's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "smallvec"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_smallvec
    assert_equal "1.16.6", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("smallvec_version")
  end

  # The union of the features that the crates in Ferro's gems ask for on
  # Linux, macOS, and Windows
  # (gems/smallvec/docs/contributors/design.md, "smallvec's features").
  def test_the_library_builds_smallvec_with_the_features_ferro_s_programs_ask_for
    manifest = File.read(File.join(ROOT, "ext", "ferro_smallvec_dylib", "Cargo.toml"))

    assert_equal %w[const_generics const_new union],
      manifest[/^smallvec = \{.*features = \[(.*)\] \}$/, 1].scan(/"([^"]+)"/).flatten
  end

  def test_the_readme_names_that_smallvec
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "smallvec #{LOCKED}"
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_smallvec", "needs.yml"))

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

  def test_the_gem_takes_smallvec_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
