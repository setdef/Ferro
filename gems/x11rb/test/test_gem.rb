# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the release of x11rb it binds where a tool reads it
# (metadata), where Cargo locks it (Cargo.lock), and where a user reads it
# (README), and the releases of the gems it runs on where RubyGems reads
# them (the gemspec) and where the build reads them (needs.yml). They must
# agree.
class TestGem < Minitest::Test
  ROOT = X11rbSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-x11rb.gemspec"))

  # x11rb's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "x11rb"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_x11rb
    assert_equal "0.13.2", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("x11rb_version")
  end

  # The union of the features that the crates in Ferro's gems ask for
  # (gems/x11rb/docs/contributors/design.md, "x11rb's features").
  def test_the_library_builds_x11rb_with_the_features_ferro_s_programs_ask_for
    manifest = File.read(File.join(ROOT, "ext", "ferro_x11rb_dylib", "Cargo.toml"))

    assert_includes manifest, "x11rb = { version = \"=0.13.2\", features = [\"xkb\"] }\n"
  end

  def test_the_readme_names_that_x11rb
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "x11rb #{LOCKED}"
  end

  # The crates that use x11rb build with 0.13, so the gem binds an earlier
  # release than the latest and says so
  # (gems/x11rb/docs/contributors/design.md, "The release it binds").
  def test_the_readme_says_that_release_isn_t_the_latest
    assert_match(/isn't\s+the\s+latest/, File.read(File.join(ROOT, "README.rdoc")))
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_x11rb", "needs.yml"))

    assert_equal(
      {
        "ferro-std" => Ferro::Std::VERSION,
        "ferro-rb_sys" => Ferro::RbSys::VERSION,
        "ferro-bytes" => Ferro::Bytes::VERSION,
        "ferro-magnus" => Ferro::Magnus::VERSION,
        "ferro-bitflags" => Ferro::Bitflags::VERSION,
        "ferro-rustix" => Ferro::Rustix::VERSION,
      },
      needs
    )
    needs.each do |name, version|
      assert_equal Gem::Requirement.new("= #{version}"), SPEC.dependencies.find { |dependency| dependency.name == name }.requirement
    end
  end

  def test_the_gem_takes_x11rb_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
