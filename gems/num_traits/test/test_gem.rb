# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the release of num-traits it binds where a tool
# reads it (metadata), where Cargo locks it (Cargo.lock), and where a user
# reads it (README), and the releases of the gems it runs on where
# RubyGems reads them (the gemspec) and where the build reads them
# (needs.yml). They must agree.
class TestGem < Minitest::Test
  ROOT = NumTraitsSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-num_traits.gemspec"))

  # num-traits's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "num-traits"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_num_traits
    assert_equal "0.2.19", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("num_traits_version")
  end

  # The union of the features that the crates in Ferro's gems ask for on
  # Linux, macOS, and Windows
  # (gems/num_traits/docs/contributors/design.md, "num-traits's features").
  def test_the_library_builds_num_traits_with_the_features_ferro_s_programs_ask_for
    manifest = File.read(File.join(ROOT, "ext", "ferro_num_traits_dylib", "Cargo.toml"))

    assert_equal %w[i128],
      manifest[/^num-traits = \{.*features = \[(.*)\] \}$/, 1].scan(/"([^"]+)"/).flatten
  end

  def test_the_readme_names_that_num_traits
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "num-traits #{LOCKED}"
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_num_traits", "needs.yml"))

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

  def test_the_gem_takes_num_traits_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
