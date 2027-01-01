# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the release of core-foundation-sys it binds where a tool
# reads it (metadata), where Cargo locks it (Cargo.lock), and where a user
# reads it (README), and the releases of the gems it runs on where
# RubyGems reads them (the gemspec) and where the build reads them
# (needs.yml). They must agree.
class TestGem < Minitest::Test
  ROOT = CoreFoundationSysSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-core_foundation_sys.gemspec"))

  # core-foundation-sys's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "core-foundation-sys"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_core_foundation_sys
    assert_equal "0.8.7", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("core_foundation_sys_version")
  end

  def test_the_readme_names_that_core_foundation_sys
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "core-foundation-sys #{LOCKED}"
  end

  # rake pins:check says whether needs.yml requires the right releases
  # (tasks/needs_check.rb).
  def test_the_gem_requires_what_needs_yml_lists
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_core_foundation_sys", "needs.yml"))
    required = SPEC.runtime_dependencies.to_h { |dependency| [dependency.name, dependency.requirement] }

    assert_equal needs.transform_values { |requirement| Gem::Requirement.new(requirement) }, required.except("rb_sys")
  end

  def test_the_gem_takes_core_foundation_sys_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
