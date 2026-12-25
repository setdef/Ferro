# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the release of rb-sys it binds where a tool reads it
# (metadata), where Cargo locks it (Cargo.lock), and where a user reads it
# (README), and the release of ferro-std it runs on where RubyGems reads it
# (the gemspec) and where the build reads it (needs.yml). They must agree.
class TestGem < Minitest::Test
  ROOT = RbSysSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-rb_sys.gemspec"))

  # rb-sys's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "rb-sys"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_rb_sys
    assert_equal "0.9.130", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("rb_sys_version")
  end

  def test_the_readme_names_that_rb_sys
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "rb-sys #{LOCKED}"
  end

  # ferro-std's own version, in the repository beside the gem.
  def test_the_gem_requires_the_ferro_std_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_rb_sys", "needs.yml"))

    assert_equal({ "ferro-std" => Ferro::Std::VERSION }, needs)
    assert_equal Gem::Requirement.new("= #{Ferro::Std::VERSION}"), SPEC.dependencies.find { |dependency| dependency.name == "ferro-std" }.requirement
  end

  def test_the_gem_takes_rb_sys_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
