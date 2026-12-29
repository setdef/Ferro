# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"
require "yaml"

# The gem names the global-hotkey it binds in one place a user reads
# (README), one a tool reads (metadata), and two Cargo reads (manifest,
# lockfile), and the releases of the gems it runs on where RubyGems reads
# them (the gemspec) and where the build reads them (needs.yml). They must
# agree.
class TestGem < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-global_hotkey.gemspec"))

  private def locked(name)
    File.read(File.join(ROOT, "Cargo.lock"))[/^name = "#{name}"\nversion = "([^"]+)"$/, 1]
  end

  def test_the_metadata_names_the_locked_global_hotkey
    assert_equal locked("global-hotkey"), SPEC.metadata.fetch("global_hotkey_version")
  end

  # Neither of global-hotkey's features, serde and tracing, is built
  # (docs/contributors/design/cargo-features.md;
  # gems/global_hotkey/docs/contributors/design.md, "What the gem does not bind").
  def test_the_manifests_pin_that_global_hotkey_with_no_feature
    %w[ferro_global_hotkey_dylib ferro_global_hotkey_core].each do |crate|
      global_hotkey = File.read(File.join(ROOT, "ext", crate, "Cargo.toml"))[/^global-hotkey = .*$/]

      assert_equal %(global-hotkey = "=#{locked('global-hotkey')}"), global_hotkey, crate
    end
  end

  def test_the_readme_names_that_global_hotkey_and_keyboard_types
    readme = File.read(File.join(ROOT, "README.rdoc"))

    assert_includes readme, "global-hotkey #{locked('global-hotkey')}"
    assert_includes File.read(File.join(ROOT, "lib/ferro/global_hotkey/hotkey/code.rb")),
      "keyboard-types #{locked('keyboard-types')}"
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_global_hotkey", "needs.yml"))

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

  def test_the_gem_takes_global_hotkeys_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
