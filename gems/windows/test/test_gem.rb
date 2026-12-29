# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the release of windows it binds where a tool reads it
# (metadata), where Cargo locks it (Cargo.lock), and where a user reads it
# (README), and the releases of the gems it runs on where RubyGems reads
# them (the gemspec) and where the build reads them (needs.yml). They must
# agree.
class TestGem < Minitest::Test
  ROOT = WindowsSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-windows.gemspec"))

  # windows's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "windows"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_windows
    assert_equal "0.62.2", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("windows_version")
  end

  # The library asks for the release and features that
  # gems/windows/docs/contributors/design.md records.
  def test_the_library_builds_that_windows
    manifest = File.read(File.join(ROOT, "ext", "ferro_windows_dylib", "Cargo.toml"))

    assert_includes manifest, "windows = { version = \"=0.62.2\", features = [\n"
    assert_equal %w[Data Data_Xml Data_Xml_Dom Foundation Foundation_Collections UI UI_Notifications Win32 Win32_Devices Win32_Devices_HumanInterfaceDevice Win32_Foundation Win32_Globalization Win32_Graphics Win32_Graphics_Dwm Win32_Graphics_Gdi Win32_System Win32_System_Com Win32_System_Com_StructuredStorage Win32_System_DataExchange Win32_System_Diagnostics Win32_System_Diagnostics_Debug Win32_System_LibraryLoader Win32_System_Memory Win32_System_Ole Win32_System_Registry Win32_System_SystemInformation Win32_System_SystemServices Win32_System_Threading Win32_System_WindowsProgramming Win32_UI Win32_UI_Accessibility Win32_UI_Controls Win32_UI_HiDpi Win32_UI_Input Win32_UI_Input_Ime Win32_UI_Input_KeyboardAndMouse Win32_UI_Input_Pointer Win32_UI_Input_Touch Win32_UI_Shell Win32_UI_TextServices Win32_UI_WindowsAndMessaging],
      manifest[/features = \[\n(.*?)\]/m, 1].scan(/"(\w+)"/).flatten
  end

  # The gem binds a release that isn't the crate's latest, so what a user
  # reads says so (#603).
  def test_the_readme_names_that_windows_and_says_it_is_not_the_latest
    readme = File.read(File.join(ROOT, "README.rdoc"))

    assert_includes readme, "windows #{LOCKED}"
    assert_includes readme, "isn't windows's latest"
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_windows", "needs.yml"))

    assert_equal(
      {
        "ferro-std" => Ferro::Std::VERSION,
        "ferro-rb_sys" => Ferro::RbSys::VERSION,
        "ferro-bytes" => Ferro::Bytes::VERSION,
        "ferro-magnus" => Ferro::Magnus::VERSION,
        "ferro-windows_link" => Ferro::WindowsLink::VERSION,
        "ferro-windows_core" => Ferro::WindowsCore::VERSION,
      },
      needs
    )
    needs.each do |name, version|
      assert_equal Gem::Requirement.new("= #{version}"), SPEC.dependencies.find { |dependency| dependency.name == name }.requirement
    end
  end

  def test_the_gem_takes_windows_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
