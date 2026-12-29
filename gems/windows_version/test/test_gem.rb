# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the release of windows-version it binds where a tool reads it
# (metadata), where Cargo locks it (Cargo.lock), and where a user reads it
# (README), and the releases of the gems it runs on where RubyGems reads
# them (the gemspec) and where the build reads them (needs.yml). They must
# agree.
class TestGem < Minitest::Test
  ROOT = WindowsVersionSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-windows_version.gemspec"))

  # windows-version's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "windows-version"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_windows_version
    assert_equal "0.1.7", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("windows_version_version")
  end

  # The library asks for the release and features that
  # gems/windows_version/docs/contributors/design.md records.
  def test_the_library_builds_that_windows_version
    manifest = File.read(File.join(ROOT, "ext", "ferro_windows_version_dylib", "Cargo.toml"))

    assert_includes manifest, "windows-version = \"=0.1.7\"\n"
  end

  # The gem binds a release that isn't the crate's latest, so what a user
  # reads says so (#603).
  def test_the_readme_names_that_windows_version_and_says_it_is_not_the_latest
    readme = File.read(File.join(ROOT, "README.rdoc"))

    assert_includes readme, "windows-version #{LOCKED}"
    assert_includes readme, "isn't windows-version's latest"
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_windows_version", "needs.yml"))

    assert_equal(
      {
        "ferro-std" => Ferro::Std::VERSION,
        "ferro-rb_sys" => Ferro::RbSys::VERSION,
        "ferro-bytes" => Ferro::Bytes::VERSION,
        "ferro-magnus" => Ferro::Magnus::VERSION,
        "ferro-windows_link" => Ferro::WindowsLink::VERSION,
      },
      needs
    )
    needs.each do |name, version|
      assert_equal Gem::Requirement.new("= #{version}"), SPEC.dependencies.find { |dependency| dependency.name == name }.requirement
    end
  end

  def test_the_gem_takes_windows_version_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
