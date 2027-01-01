# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the release of windows-sys it binds where a tool reads it
# (metadata), where Cargo locks it (Cargo.lock), and where a user reads it
# (README), and the releases of the gems it runs on where RubyGems reads
# them (the gemspec) and where the build reads them (needs.yml). They must
# agree.
class TestGem < Minitest::Test
  ROOT = WindowsSysSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-windows_sys.gemspec"))

  # windows-sys's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "windows-sys"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_windows_sys
    assert_equal "0.61.2", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("windows_sys_version")
  end

  # The library asks for the release and features that
  # gems/windows_sys/docs/contributors/design.md records.
  def test_the_library_builds_that_windows_sys
    manifest = File.read(File.join(ROOT, "ext", "ferro_windows_sys_dylib", "Cargo.toml"))

    assert_includes manifest, "windows-sys = { version = \"=0.61.2\", features = [\n"
    assert_equal %w[Win32 Win32_Foundation Win32_Graphics Win32_Graphics_Gdi Win32_Storage Win32_Storage_FileSystem Win32_System Win32_System_Com Win32_System_DataExchange Win32_System_Memory Win32_System_Ole Win32_UI Win32_UI_Controls Win32_UI_Shell Win32_UI_Shell_Common Win32_UI_WindowsAndMessaging],
      manifest[/features = \[\n(.*?)\]/m, 1].scan(/"(\w+)"/).flatten
  end

  # The gem binds a release that isn't the crate's latest, so what a user
  # reads says so (#603).
  def test_the_readme_names_that_windows_sys_and_says_it_is_not_the_latest
    readme = File.read(File.join(ROOT, "README.rdoc"))

    assert_includes readme, "windows-sys #{LOCKED}"
    assert_includes readme, "isn't windows-sys's latest"
  end

  # rake pins:check says whether needs.yml requires the right releases
  # (tasks/needs_check.rb).
  def test_the_gem_requires_what_needs_yml_lists
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_windows_sys", "needs.yml"))
    required = SPEC.runtime_dependencies.to_h { |dependency| [dependency.name, dependency.requirement] }

    assert_equal needs.transform_values { |requirement| Gem::Requirement.new(requirement) }, required.except("rb_sys")
  end

  def test_the_gem_takes_windows_sys_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
