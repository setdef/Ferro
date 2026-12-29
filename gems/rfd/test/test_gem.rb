# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The gem names the rfd it binds in one place a user reads (README), one a
# tool reads (metadata), and two Cargo reads (manifest, lockfile). They
# must agree.
class TestGem < Minitest::Test
  include RfdSuite

  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-rfd.gemspec"))

  private def locked_rfd
    File.read(File.join(ROOT, "Cargo.lock"))[/^name = "rfd"\nversion = "([^"]+)"$/, 1]
  end

  def test_the_metadata_names_the_locked_rfd
    assert_equal locked_rfd, SPEC.metadata.fetch("rfd_version")
  end

  # A manifest's rfd line, and its table of features.
  private def manifest(crate)
    text = File.read(File.join(ROOT, "ext", crate, "Cargo.toml"))
    [text[/^rfd = .*$/], text[/^\[features\]\n(.*?)\n\n/m, 1].lines(chomp: true)]
  end

  # rfd's defaults are the gem's, and its backends are the gem's features,
  # each forwarding to the library's and the core's, and from there to rfd's,
  # so an installer chooses one with Cargo's flags; file-handle-inner is built
  # in, on the core's dependency line, where --no-default-features cannot
  # remove it (gems/rfd/docs/contributors/design.md, "Backends and Cargo
  # features").
  def test_the_manifests_pin_that_rfd_and_forward_its_backends
    {
      "ferro_rfd" => ['"xdg-portal", "wayland"', %w[ferro_rfd_core ferro_rfd_dylib], []],
      "ferro_rfd_dylib" => ["", %w[ferro_rfd_core], %w[dep:embed-resource]],
      "ferro_rfd_core" => ['"xdg-portal", "wayland"', %w[rfd], %w[dep:embed-resource]],
    }.each do |crate, (default, forwarded, manifest_compiler)|
      rfd, table = manifest(crate)
      forward = -> (feature, also = []) { "#{feature} = #{[*forwarded.map { |to| "#{to}/#{feature}" }, *also].inspect}" }

      assert_includes rfd, %(version = "=#{locked_rfd}", default-features = false), crate
      assert_equal [
        "default = [#{default}]",
        *%w[xdg-portal wayland gtk3 gtk4].map(&forward),
        forward.call("common-controls-v6", manifest_compiler),
      ], table, crate
    end
    assert_includes manifest("ferro_rfd_core").first, %(features = ["file-handle-inner"])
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
      assert_includes SPEC.files, "ext/ferro_rfd_dylib/#{file}"
    end
  end

  # A gem that uses rfd's library builds it with the features recorded beside
  # it (gems/std/docs/contributors/design.md, "The features a library was
  # built with").
  def test_the_build_records_its_features_beside_the_library
    assert_equal Ferro::Rfd::FEATURES, Ferro::Std.const_get(:LibraryFeatures).installed("ferro-rfd", ROOT).names
  end

  def test_features_are_frozen_strings
    assert_predicate Ferro::Rfd::FEATURES, :frozen?
    assert(Ferro::Rfd::FEATURES.all? { |name| name.is_a?(String) && name.frozen? })
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_rfd", "needs.yml"))

    needs.each do |name, version|
      assert_equal File.read(File.join(RfdSuite.lib_of(name.sub("-", "/")), "ferro", name.delete_prefix("ferro-"), "version.rb"))[/VERSION = "(.+)"/, 1], version, name
      assert_equal Gem::Requirement.new("= #{version}"), SPEC.dependencies.find { |dependency| dependency.name == name }.requirement
    end
    assert_equal needs.keys, SPEC.dependencies.map(&:name).grep(/\Aferro-/)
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
