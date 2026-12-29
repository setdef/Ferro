# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the release of parking_lot it binds where a tool reads it
# (metadata), where Cargo locks it (Cargo.lock), and where a user reads it
# (README), and the releases of the gems it runs on where RubyGems reads
# them (the gemspec) and where the build reads them (needs.yml). They must
# agree.
class TestGem < Minitest::Test
  ROOT = ParkingLotSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-parking_lot.gemspec"))

  # parking_lot's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "parking_lot"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_parking_lot
    assert_equal "0.12.5", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("parking_lot_version")
  end

  # The library asks for the release and features that
  # gems/parking_lot/docs/contributors/design.md records.
  def test_the_library_builds_that_parking_lot
    manifest = File.read(File.join(ROOT, "ext", "ferro_parking_lot_dylib", "Cargo.toml"))

    assert_includes manifest, "parking_lot = \"=0.12.5\"\n"
  end

  # The crates that use parking_lot build with 0.12, so the gem binds an
  # earlier release than the latest, and what a user reads says so (#603).
  def test_the_readme_names_that_parking_lot_and_says_it_is_not_the_latest
    readme = File.read(File.join(ROOT, "README.rdoc"))

    assert_includes readme, "parking_lot #{LOCKED}"
    assert_match(/isn't\s+the\s+latest/, readme)
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_parking_lot", "needs.yml"))

    assert_equal(
      {
        "ferro-std" => Ferro::Std::VERSION,
        "ferro-rb_sys" => Ferro::RbSys::VERSION,
        "ferro-bytes" => Ferro::Bytes::VERSION,
        "ferro-magnus" => Ferro::Magnus::VERSION,
        "ferro-cfg_if" => Ferro::CfgIf::VERSION,
        "ferro-smallvec" => Ferro::Smallvec::VERSION,
        "ferro-libc" => Ferro::Libc::VERSION,
        "ferro-windows_link" => Ferro::WindowsLink::VERSION,
      },
      needs
    )
    needs.each do |name, version|
      assert_equal Gem::Requirement.new("= #{version}"), SPEC.dependencies.find { |dependency| dependency.name == name }.requirement
    end
  end

  def test_the_gem_takes_parking_lot_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
