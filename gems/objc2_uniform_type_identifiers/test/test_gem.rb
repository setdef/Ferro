# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Zlib OR Apache-2.0 OR MIT
#++

require "test_helper"
require "yaml"

# The gem names the release of objc2-uniform-type-identifiers it binds where a
# tool reads it (metadata), where Cargo locks it (Cargo.lock), and where a
# user reads it (README), and the releases of the gems it runs on where
# RubyGems reads them (the gemspec) and where the build reads them
# (needs.yml). They must agree.
class TestGem < Minitest::Test
  ROOT = Objc2UniformTypeIdentifiersSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-objc2_uniform_type_identifiers.gemspec"))

  # objc2-uniform-type-identifiers's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "objc2-uniform-type-identifiers"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_objc2_uniform_type_identifiers
    assert_equal "0.3.2", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("objc2_uniform_type_identifiers_version")
  end

  def test_the_readme_names_that_objc2_uniform_type_identifiers
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "objc2-uniform-type-identifiers #{LOCKED}"
  end

  # Each needed gem's own version, in the repository beside the gem.
  def test_the_gem_requires_the_gems_beside_it_exactly
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_objc2_uniform_type_identifiers", "needs.yml"))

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
        "ferro-objc2_core_foundation" => Ferro::Objc2CoreFoundation::VERSION,
        "ferro-objc2_foundation" => Ferro::Objc2Foundation::VERSION,
      },
      needs
    )
    needs.each do |name, version|
      assert_equal Gem::Requirement.new("= #{version}"), SPEC.dependencies.find { |dependency| dependency.name == name }.requirement
    end
  end

  def test_the_gem_takes_objc2_uniform_type_identifiers_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT Zlib], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
