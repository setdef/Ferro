# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the release of parking it binds where a tool reads it
# (metadata), where Cargo locks it (Cargo.lock), and where a user reads it
# (README), and the releases of the gems it runs on where RubyGems reads
# them (the gemspec) and where the build reads them (needs.yml). They must
# agree.
class TestGem < Minitest::Test
  ROOT = ParkingSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-parking.gemspec"))

  # parking's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "parking"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_parking
    assert_equal "2.2.1", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("parking_version")
  end

  # parking has no default feature, and no crate in Ferro's gems asks for
  # loom (gems/parking/docs/contributors/design.md, "parking's features").
  def test_the_library_builds_parking_with_the_features_ferro_s_programs_ask_for
    manifest = File.read(File.join(ROOT, "ext", "ferro_parking_dylib", "Cargo.toml"))

    assert_includes manifest, "parking = \"=2.2.1\"\n"
  end

  def test_the_readme_names_that_parking
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "parking #{LOCKED}"
  end

  # rake pins:check says whether needs.yml requires the right releases
  # (tasks/needs_check.rb).
  def test_the_gem_requires_what_needs_yml_lists
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_parking", "needs.yml"))
    required = SPEC.runtime_dependencies.to_h { |dependency| [dependency.name, dependency.requirement] }

    assert_equal needs.transform_values { |requirement| Gem::Requirement.new(requirement) }, required.except("rb_sys")
  end

  def test_the_gem_takes_parking_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
