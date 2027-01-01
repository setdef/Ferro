# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the dirs it binds in one place a user reads (README), one
# a tool reads (metadata), and two Cargo reads (manifest, lockfile), and
# the releases of the gems it runs on where RubyGems reads them (the
# gemspec) and where the build reads them (needs.yml). They must agree.
class TestGem < Minitest::Test
  ROOT = DirsSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-dirs.gemspec"))

  private def locked(name)
    File.read(File.join(ROOT, "Cargo.lock"))[/^name = "#{name}"\nversion = "([^"]+)"$/, 1]
  end

  def test_the_metadata_names_the_locked_dirs
    assert_equal locked("dirs"), SPEC.metadata.fetch("dirs_version")
  end

  def test_the_manifest_pins_that_dirs
    manifest = File.read(File.join(ROOT, "ext/ferro_dirs/Cargo.toml"))

    assert_includes manifest, %(dirs = "=#{locked('dirs')}")
  end

  def test_the_readme_names_that_dirs
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "dirs #{locked('dirs')}"
  end

  # rake pins:check says whether needs.yml requires the right releases
  # (tasks/needs_check.rb).
  def test_the_gem_requires_what_needs_yml_lists
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_dirs", "needs.yml"))
    required = SPEC.runtime_dependencies.to_h { |dependency| [dependency.name, dependency.requirement] }

    assert_equal needs.transform_values { |requirement| Gem::Requirement.new(requirement) }, required.except("rb_sys")
  end

  def test_the_gem_takes_dirss_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
