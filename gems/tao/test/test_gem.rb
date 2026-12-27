# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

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

  def test_the_version_is_semantic
    assert_match(/\A\d+\.\d+\.\d+\z/, Ferro::Tao::VERSION)
  end
end
