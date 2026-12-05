# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The gem names the rfd it binds in one place a user reads (README), one a
# tool reads (metadata), and two Cargo reads (manifest, lockfile). They
# must agree.
class TestGem < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-rfd.gemspec"))

  private def locked_rfd
    File.read(File.join(ROOT, "Cargo.lock"))[/^name = "rfd"\nversion = "([^"]+)"$/, 1]
  end

  def test_the_metadata_names_the_locked_rfd
    assert_equal locked_rfd, SPEC.metadata.fetch("rfd_version")
  end

  # rfd's defaults are the gem's, and its backends are the gem's features,
  # each forwarding to rfd's, so an installer chooses one with Cargo's
  # flags; file-handle-inner is built in, on the dependency line, where
  # --no-default-features cannot remove it
  # (gems/rfd/docs/contributors/design.md, "Backends and Cargo features").
  def test_the_manifest_pins_that_rfd_and_forwards_its_backends
    manifest = File.read(File.join(ROOT, "ext/ferro_rfd/Cargo.toml"))
    rfd = manifest[/^rfd = .*$/]
    table = manifest[/^\[features\]\n(.*?)\n\n/m, 1].lines(chomp: true)

    assert_includes rfd, %(version = "=#{locked_rfd}")
    assert_includes rfd, %(default-features = false, features = ["file-handle-inner"])
    assert_equal [
      'default = ["xdg-portal", "wayland"]',
      'xdg-portal = ["rfd/xdg-portal"]',
      'wayland = ["rfd/wayland"]',
      'gtk3 = ["rfd/gtk3"]',
      'gtk4 = ["rfd/gtk4"]',
      'common-controls-v6 = ["rfd/common-controls-v6", "dep:embed-resource"]',
    ], table
  end

  # The build reports what the repository's compile chose: rfd's defaults
  # (the portal, and Wayland for it) unless FERRO_OPTIONS names one of the
  # gem's option sets (tasks/ferro_gems.rb), so a build fails here when
  # its options leak into the default, or never reach Cargo.
  def test_the_build_reports_the_features_it_was_compiled_with
    set = ENV.fetch("FERRO_OPTIONS", "").split(",").map(&:strip).find { |each| each.start_with?("rfd:") }
    expected = {
      nil => %w[xdg-portal wayland],
      "rfd:gtk3" => %w[gtk3],
      "rfd:gtk4" => %w[gtk4],
      "rfd:xdg-portal" => %w[xdg-portal],
      "rfd:common-controls-v6" => %w[xdg-portal wayland common-controls-v6],
    }.fetch(set)

    assert_equal expected, Ferro::Rfd::FEATURES
  end

  # An installed gem compiles from its packaged files, and with
  # common-controls-v6 on Windows build.rs links this manifest in
  # (gems/rfd/docs/contributors/design.md, "common-controls-v6").
  def test_the_gem_ships_the_manifest_its_build_script_links
    %w[build.rs common-controls-v6.rc common-controls-v6.manifest].each do |file|
      assert_includes SPEC.files, "ext/ferro_rfd/#{file}"
    end
  end

  def test_features_are_frozen_strings
    assert_predicate Ferro::Rfd::FEATURES, :frozen?
    assert(Ferro::Rfd::FEATURES.all? { |name| name.is_a?(String) && name.frozen? })
  end

  def test_the_readme_names_that_rfd
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "rfd #{locked_rfd}"
  end

  def test_the_gem_takes_rfds_license_and_ruby_4
    assert_equal %w[MIT], SPEC.licenses
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
