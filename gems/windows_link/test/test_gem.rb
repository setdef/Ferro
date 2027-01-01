# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the release of windows-link it binds where a tool reads it
# (metadata), where Cargo locks it (Cargo.lock), and where a user reads it
# (README), and the releases of the gems it runs on where RubyGems reads
# them (the gemspec) and where the build reads them (needs.yml). They must
# agree.
class TestGem < Minitest::Test
  ROOT = WindowsLinkSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-windows_link.gemspec"))

  # windows-link's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "windows-link"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_windows_link
    assert_equal "0.2.1", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("windows_link_version")
  end

  # windows-link has no Cargo features, so the library asks for the release
  # alone (gems/windows_link/docs/contributors/design.md, "windows-link's
  # features").
  def test_the_library_builds_that_windows_link
    manifest = File.read(File.join(ROOT, "ext", "ferro_windows_link_dylib", "Cargo.toml"))

    assert_includes manifest, "windows-link = \"=0.2.1\"\n"
  end

  # The gem binds a release that isn't the crate's latest, so what a user
  # reads says so (#603).
  def test_the_readme_names_that_windows_link_and_says_it_is_not_the_latest
    readme = File.read(File.join(ROOT, "README.rdoc"))

    assert_includes readme, "windows-link #{LOCKED}"
    assert_includes readme, "isn't windows-link's latest"
  end

  # rake pins:check says whether needs.yml requires the right releases
  # (tasks/needs_check.rb).
  def test_the_gem_requires_what_needs_yml_lists
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_windows_link", "needs.yml"))
    required = SPEC.runtime_dependencies.to_h { |dependency| [dependency.name, dependency.requirement] }

    assert_equal needs.transform_values { |requirement| Gem::Requirement.new(requirement) }, required.except("rb_sys")
  end

  def test_the_gem_takes_windows_link_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
