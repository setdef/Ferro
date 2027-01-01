# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "yaml"

# The gem names the release of magnus it binds where a tool reads it
# (metadata), where Cargo locks it (Cargo.lock), and where a user reads it
# (README), and the releases of the gems it runs on where RubyGems reads
# them (the gemspec) and where the build reads them (needs.yml). They must
# agree.
class TestGem < Minitest::Test
  ROOT = MagnusSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-magnus.gemspec"))

  # magnus's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "magnus"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_magnus
    assert_equal "0.10.0", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("magnus_version")
  end

  def test_the_readme_names_that_magnus
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "magnus #{LOCKED}"
  end

  # rake pins:check says whether needs.yml requires the right releases
  # (tasks/needs_check.rb).
  def test_the_gem_requires_what_needs_yml_lists
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_magnus", "needs.yml"))
    required = SPEC.runtime_dependencies.to_h { |dependency| [dependency.name, dependency.requirement] }

    assert_equal needs.transform_values { |requirement| Gem::Requirement.new(requirement) }, required.except("rb_sys")
  end

  # A gem that uses magnus's shared library copies the patched magnus from
  # the installed gem (gems/magnus/docs/contributors/design.md, "magnus's
  # path").
  def test_the_gem_ships_the_patched_magnus
    assert_includes SPEC.files, "vendor/magnus_magnus/Cargo.toml"
    assert_includes SPEC.files, "vendor/magnus_magnus/magnus-macros/Cargo.toml"
    refute(SPEC.files.any? { |file| file.start_with?("ext/ferro_rb_sys_dylib/", "ext/ferro_bytes_dylib/") })
  end

  def test_the_gem_takes_magnus_s_license_and_ruby_4
    assert_equal %w[MIT], SPEC.licenses
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
