# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The gem names the url it binds in one place a user reads (README), one a
# tool reads (metadata), and two Cargo reads (manifest, lockfile). They
# must agree.
class TestGem < Minitest::Test
  ROOT = UrlSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-url.gemspec"))

  private def locked(name)
    File.read(File.join(ROOT, "Cargo.lock"))[/^name = "#{name}"\nversion = "([^"]+)"$/, 1]
  end

  def test_the_metadata_names_the_locked_url
    assert_equal locked("url"), SPEC.metadata.fetch("url_version")
  end

  def test_the_metadata_names_the_locked_form_urlencoded
    assert_equal locked("form_urlencoded"), SPEC.metadata.fetch("form_urlencoded_version")
  end

  # serde reaches only Rust (docs/contributors/design/cargo-features.md), and
  # expose_internals adds only items to url's hidden quirks module, which is
  # outside url's public API, so both are off.
  def test_the_manifests_pin_that_url_and_form_urlencoded
    %w[ferro_url_dylib ferro_url_core].each do |crate|
      url = File.read(File.join(ROOT, "ext", crate, "Cargo.toml"))[/^url = .*$/]

      assert_equal %(url = "=#{locked('url')}"), url, crate
    end
    assert_includes File.read(File.join(ROOT, "ext/ferro_url_core/Cargo.toml")), %(form_urlencoded = "=#{locked('form_urlencoded')}")
  end

  def test_the_readme_names_that_url
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "url #{locked('url')}"
  end

  # Bundler resolves a git source's gems only from that source, so the
  # README's git block lists every gem ferro-url requires, which needs.yml
  # lists, beside ferro-url.
  def test_the_readme_installs_every_gem_the_gem_runs_on_from_its_release_tag
    tag, globbed, listed = File.read(File.join(ROOT, "README.rdoc"))
      .match(%r!^  git "[^"]+", tag: "([^"]+)",\n    glob: "gems/\{([^}]+)\}/\*\.gemspec", submodules: true do\n(.*?)^  end$!m)
      &.captures
    gems = [*YAML.safe_load_file(File.join(ROOT, "ext", "ferro_url", "needs.yml")).keys, "ferro-url"].sort

    assert_equal "ferro-url/v#{Ferro::Url::VERSION}", tag
    assert_equal gems, listed.scan(/gem "([^"]+)"/).flatten.sort
    assert_equal gems, globbed.split(",").map { |name| "ferro-#{name}" }.sort
  end

  def test_the_gem_takes_urls_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
