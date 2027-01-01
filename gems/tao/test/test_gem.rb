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

  private def manifest(crate)
    File.read(File.join(ROOT, "ext", crate, "Cargo.toml"))
  end

  def test_the_metadata_names_the_locked_tao
    assert_equal locked("tao"), SPEC.metadata.fetch("tao_version")
  end

  def test_the_manifest_pins_that_tao
    pinned = %(tao = { version = "=#{locked('tao')}", default-features = false)
    %w[ferro_tao ferro_tao_core ferro_tao_dylib].each do |crate|
      assert_includes manifest(crate), pinned, crate
    end
  end

  # The library is built with the features the design sorts as built in, and
  # with tao's defaults among those it is still to offer, so that the gem's
  # tao is what a Rust program that depends on tao gets
  # (gems/tao/docs/contributors/design.md, "tao's features").
  def test_the_library_builds_taos_default_features
    assert_includes manifest("ferro_tao_core"), %(features = ["rwh_06", "x11", "dbus"])
  end

  def test_the_readme_names_that_tao
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "tao #{locked('tao')}"
  end

  def test_the_gem_takes_taos_license_and_ruby_4
    assert_equal %w[Apache-2.0], SPEC.licenses
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end

  # rake pins:check says whether needs.yml requires the right releases
  # (tasks/needs_check.rb).
  def test_the_gem_requires_what_needs_yml_lists
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_tao", "needs.yml"))
    required = SPEC.runtime_dependencies.to_h { |dependency| [dependency.name, dependency.requirement] }

    assert_equal needs.transform_values { |requirement| Gem::Requirement.new(requirement) }, required.except("rb_sys")
    assert_includes needs.keys, "ferro-dpi"
    assert_includes needs.keys, "ferro-raw_window_handle"
    assert_includes needs.keys, "ferro-url"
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
