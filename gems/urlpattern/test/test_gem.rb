# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "yaml"

# The gem names the urlpattern it binds in one place a user reads (README),
# one a tool reads (metadata), and two Cargo reads (manifest, lockfile).
# They must agree.
class TestGem < Minitest::Test
  ROOT = UrlpatternSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-urlpattern.gemspec"))

  private def locked(name, root = ROOT)
    File.read(File.join(root, "Cargo.lock"))[/^name = "#{name}"\nversion = "([^"]+)"$/, 1]
  end

  def test_the_metadata_names_the_locked_urlpattern
    assert_equal locked("urlpattern"), SPEC.metadata.fetch("urlpattern_version")
  end

  def test_the_manifest_pins_that_urlpattern
    manifest = File.read(File.join(ROOT, "ext/ferro_urlpattern_dylib/Cargo.toml"))

    assert_includes manifest, %(urlpattern = "=#{locked('urlpattern')}")
  end

  def test_the_readme_names_that_urlpattern
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "urlpattern #{locked('urlpattern')}"
  end

  def test_the_gem_takes_urlpatterns_license_and_ruby_4
    assert_equal %w[MIT], SPEC.licenses
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end

  # rake pins:check says whether needs.yml requires the right releases
  # (tasks/needs_check.rb).
  def test_the_gem_requires_what_needs_yml_lists
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_urlpattern", "needs.yml"))
    required = SPEC.runtime_dependencies.to_h { |dependency| [dependency.name, dependency.requirement] }

    assert_equal needs.transform_values { |requirement| Gem::Requirement.new(requirement) }, required.except("rb_sys")
    assert_includes needs.keys, "ferro-url"
    assert_includes needs.keys, "ferro-regex"
  end
end
