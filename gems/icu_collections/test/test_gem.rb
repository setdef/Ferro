# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

require "test_helper"
require "yaml"

# The gem names the release of icu_collections it binds where a tool
# reads it (metadata), where Cargo locks it (Cargo.lock), and where a user
# reads it (README), and the releases of the gems it runs on where
# RubyGems reads them (the gemspec) and where the build reads them
# (needs.yml). They must agree.
class TestGem < Minitest::Test
  ROOT = IcuCollectionsSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-icu_collections.gemspec"))

  # icu_collections's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "icu_collections"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_icu_collections
    assert_equal "2.4.0", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("icu_collections_version")
  end

  def test_the_readme_names_that_icu_collections
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "icu_collections #{LOCKED}"
  end

  # rake pins:check says whether needs.yml requires the right releases
  # (tasks/needs_check.rb).
  def test_the_gem_requires_what_needs_yml_lists
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_icu_collections", "needs.yml"))
    required = SPEC.runtime_dependencies.to_h { |dependency| [dependency.name, dependency.requirement] }

    assert_equal needs.transform_values { |requirement| Gem::Requirement.new(requirement) }, required.except("rb_sys")
  end

  def test_the_gem_takes_icu_collections_s_license_and_ruby_4
    assert_equal %w[Unicode-3.0], SPEC.licenses
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
