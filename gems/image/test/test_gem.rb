# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the release of image it binds where a tool reads it
# (metadata), where Cargo locks it (Cargo.lock), and where a user reads it
# (README), and the releases of the gems it runs on where RubyGems reads
# them (the gemspec) and where the build reads them (needs.yml). They must
# agree.
class TestGem < Minitest::Test
  ROOT = ImageSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-image.gemspec"))

  # image's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "image"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_image
    assert_equal "0.25.10", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("image_version")
  end

  # The union of the features that the crates in Ferro's gems ask of image
  # on Linux, macOS, and Windows is image's default set
  # (gems/image/docs/contributors/design.md, "image's features").
  def test_the_library_builds_image_with_its_default_features
    manifest = File.read(File.join(ROOT, "ext", "ferro_image_dylib", "Cargo.toml"))

    assert_includes manifest.lines, %(image = "=#{LOCKED}"\n)
  end

  def test_the_readme_names_that_image
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "image #{LOCKED}"
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_image", "needs.yml"))
    beside = needs.keys.to_h do |name|
      short = name.delete_prefix("ferro-")
      [name, File.read(File.join(ROOT, "..", short, "lib", "ferro", short, "version.rb"))[/VERSION = "([^"]+)"/, 1]]
    end

    assert_equal 15, needs.size
    assert_equal beside, needs
    needs.each do |name, version|
      assert_equal Gem::Requirement.new("= #{version}"), SPEC.dependencies.find { |dependency| dependency.name == name }.requirement
    end
  end

  def test_the_gem_takes_image_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
