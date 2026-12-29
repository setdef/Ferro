# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"
require "yaml"

# The gem names the release of pin-project-lite it binds where a tool reads it
# (metadata), where Cargo locks it (Cargo.lock), and where a user reads it
# (README), and the releases of the gems it runs on where RubyGems reads
# them (the gemspec) and where the build reads them (needs.yml). They must
# agree.
class TestGem < Minitest::Test
  ROOT = PinProjectLiteSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-pin_project_lite.gemspec"))

  # pin-project-lite's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "pin-project-lite"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_pin_project_lite
    assert_equal "0.2.19", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("pin_project_lite_version")
  end

  # The union of the features that the crates in Ferro's gems ask for
  # (gems/pin_project_lite/docs/contributors/design.md, "pin-project-lite's features").
  def test_the_library_builds_pin_project_lite_with_the_features_ferro_s_programs_ask_for
    manifest = File.read(File.join(ROOT, "ext", "ferro_pin_project_lite_dylib", "Cargo.toml"))

    assert_includes manifest, "pin-project-lite = \"=0.2.19\"\n"
  end

  def test_the_readme_names_that_pin_project_lite
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "pin-project-lite #{LOCKED}"
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_pin_project_lite", "needs.yml"))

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

  def test_the_gem_takes_pin_project_lite_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
