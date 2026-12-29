# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the release of log it binds where a tool
# reads it (metadata), where Cargo locks it (Cargo.lock), and where a user
# reads it (README), and the releases of the gems it runs on where
# RubyGems reads them (the gemspec) and where the build reads them
# (needs.yml). They must agree.
class TestGem < Minitest::Test
  ROOT = LogSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-log.gemspec"))

  # log's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "log"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_log
    assert_equal "0.4.35", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("log_version")
  end

  # No program of Ferro's gems asks log for a feature
  # (gems/log/docs/contributors/design.md, "log's features").
  def test_the_library_builds_log_with_no_feature
    manifest = File.read(File.join(ROOT, "ext", "ferro_log_dylib", "Cargo.toml"))

    assert_includes manifest, %(\nlog = "=0.4.35"\n)
  end

  def test_the_readme_names_that_log
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "log #{LOCKED}"
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_log", "needs.yml"))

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

  def test_the_gem_takes_log_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
