# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the release of once_cell it binds where a tool
# reads it (metadata), where Cargo locks it (Cargo.lock), and where a user
# reads it (README), and the releases of the gems it runs on where
# RubyGems reads them (the gemspec) and where the build reads them
# (needs.yml). They must agree.
class TestGem < Minitest::Test
  ROOT = OnceCellSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-once_cell.gemspec"))

  # once_cell's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "once_cell"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_once_cell
    assert_equal "1.21.4", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("once_cell_version")
  end

  # The union of the features that the crates in Ferro's gems ask for on
  # Linux, macOS, and Windows
  # (gems/once_cell/docs/contributors/design.md, "once_cell's features").
  def test_the_library_builds_once_cell_with_the_features_ferro_s_programs_ask_for
    manifest = File.read(File.join(ROOT, "ext", "ferro_once_cell_dylib", "Cargo.toml"))

    assert_equal %w[alloc race std],
      manifest[/^once_cell = \{.*features = \[(.*)\] \}$/, 1].scan(/"([^"]+)"/).flatten
  end

  def test_the_readme_names_that_once_cell
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "once_cell #{LOCKED}"
  end

  # rake pins:check says whether needs.yml requires the right releases
  # (tasks/needs_check.rb).
  def test_the_gem_requires_what_needs_yml_lists
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_once_cell", "needs.yml"))
    required = SPEC.runtime_dependencies.to_h { |dependency| [dependency.name, dependency.requirement] }

    assert_equal needs.transform_values { |requirement| Gem::Requirement.new(requirement) }, required.except("rb_sys")
  end

  def test_the_gem_takes_once_cell_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
