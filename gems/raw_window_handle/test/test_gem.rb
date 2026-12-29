# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "test_helper"
require "yaml"

# The gem names the raw-window-handle it binds in one place a user reads
# (README), one a tool reads (metadata), and two Cargo reads (manifest,
# lockfile), and the releases of the gems it runs on where RubyGems reads
# them (the gemspec) and where the build reads them (needs.yml). They must
# agree.
class TestGem < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-raw_window_handle.gemspec"))

  private def locked(name)
    File.read(File.join(ROOT, "Cargo.lock"))[/^name = "#{name}"\nversion = "([^"]+)"$/, 1]
  end

  def test_the_metadata_names_the_locked_raw_window_handle
    assert_equal locked("raw-window-handle"), SPEC.metadata.fetch("raw_window_handle_version")
  end

  # The library is built with std, which turns on alloc, the features Ferro's
  # programs ask for (gems/raw_window_handle/docs/contributors/design.md,
  # "raw-window-handle's features").
  def test_the_manifests_pin_that_raw_window_handle_with_std
    %w[ferro_raw_window_handle_dylib ferro_raw_window_handle_core].each do |crate|
      line = File.read(File.join(ROOT, "ext", crate, "Cargo.toml"))[/^raw-window-handle = .*$/]

      assert_equal %(raw-window-handle = { version = "=#{locked('raw-window-handle')}", features = ["std"] }), line, crate
    end
  end

  def test_the_readme_names_that_raw_window_handle
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "raw-window-handle #{locked('raw-window-handle')}"
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_raw_window_handle", "needs.yml"))

    assert_equal(
      {
        "ferro-std" => Ferro::Std::VERSION,
        "ferro-rb_sys" => Ferro::RbSys::VERSION,
        "ferro-bytes" => Ferro::Bytes::VERSION,
        "ferro-magnus" => Ferro::Magnus::VERSION,
        "ferro-objc2" => Ferro::Objc2::VERSION,
        "ferro-block2" => Ferro::Block2::VERSION,
        "ferro-libc" => Ferro::Libc::VERSION,
        "ferro-bitflags" => Ferro::Bitflags::VERSION,
        "ferro-dispatch2" => Ferro::Dispatch2::VERSION,
      },
      needs
    )
    needs.each do |name, version|
      assert_equal Gem::Requirement.new("= #{version}"), SPEC.dependencies.find { |dependency| dependency.name == name }.requirement
    end
  end

  def test_the_gem_takes_raw_window_handles_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT Zlib], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
