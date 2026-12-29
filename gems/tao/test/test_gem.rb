# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the tao it binds in one place a user reads (README), one
# a tool reads (metadata), and two Cargo reads (manifest, lockfile). They
# must agree.
class TestGem < Minitest::Test
  ROOT = TaoSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-tao.gemspec"))

  private def locked(name)
    File.read(File.join(ROOT, "Cargo.lock"))[/^name = "#{name}"\nversion = "([^"]+)"$/, 1]
  end

  def test_the_metadata_names_the_locked_tao
    assert_equal locked("tao"), SPEC.metadata.fetch("tao_version")
  end

  def test_the_manifest_pins_that_tao
    %w[ferro_tao ferro_tao_core].each do |crate|
      manifest = File.read(File.join(ROOT, "ext", crate, "Cargo.toml"))

      assert_includes manifest, %(tao = "=#{locked('tao')}")
    end
  end

  def test_the_readme_names_that_tao
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "tao #{locked('tao')}"
  end

  def test_the_gem_takes_taos_license_and_ruby_4
    assert_equal %w[Apache-2.0], SPEC.licenses
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end

  def test_the_gem_requires_each_gem_of_needs_yml_at_its_exact_version
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_tao", "needs.yml"))
    required = SPEC.runtime_dependencies.to_h { |dependency| [dependency.name, dependency.requirement.to_s] }

    assert_equal needs.transform_values { |version| "= #{version}" }, required.slice(*needs.keys)
    assert_includes needs.keys, "ferro-dpi"
    assert_includes needs.keys, "ferro-raw_window_handle"
    assert_includes needs.keys, "ferro-url"
  end

  # The tree of the gem's own tag holds the gems this release was made with
  # and tested against, and the tree of another gem's tag may hold others.
  def test_the_readme_installs_the_needed_gems_from_the_gems_own_release_tag
    tag, globbed, listed = File.read(File.join(ROOT, "README.rdoc"))
      .match(%r!^  git "[^"]+", tag: "([^"]+)",\n    glob: "gems/\{([^}]+)\}/\*\.gemspec", submodules: true do\n(.*?)^  end$!m)
      &.captures
    needed = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_tao", "needs.yml")).keys
    gems = [*needed, "ferro-tao"].sort

    assert_match %r{\Aferro-tao/v\d}, tag
    assert_equal gems, listed.scan(/gem "([^"]+)"/).flatten.sort
    assert_equal gems, globbed.split(",").map { |name| "ferro-#{name}" }.sort
  end

  # A gem's lockfile may lag the crate's release that ferro-dpi binds, and
  # Ferro::Tao::Dpi would then stand for another dpi than tao's, and the
  # same for Ferro::Tao::Rwh06.
  def test_tao_locks_the_releases_that_the_modules_it_names_bind
    { "ferro-dpi" => "dpi", "ferro-raw_window_handle" => "raw-window-handle" }.each do |name, crate|
      gem = Gem.loaded_specs.fetch(name)

      assert_equal gem.metadata.fetch("#{crate.tr('-', '_')}_version"), locked(crate), crate
    end
  end

  def test_dpi_is_ferro_dpis_module
    assert_same Ferro::Dpi, Ferro::Tao::Dpi
  end

  def test_rwh_06_is_ferro_raw_window_handles_module
    assert_same Ferro::RawWindowHandle, Ferro::Tao::Rwh06
  end

  def test_the_version_is_semantic
    assert_match(/\A\d+\.\d+\.\d+\z/, Ferro::Tao::VERSION)
  end
end
