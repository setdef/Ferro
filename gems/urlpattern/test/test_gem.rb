# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "yaml"

# The gem names the urlpattern and url it binds in one place a user reads
# (README), one a tool reads (metadata), and two Cargo reads (manifest,
# lockfile). They must agree, and the url the gem locks must be the one
# ferro-url locks, since the gem takes and answers ferro-url's values.
class TestGem < Minitest::Test
  ROOT = UrlpatternSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-urlpattern.gemspec"))

  private def locked(name, root = ROOT)
    File.read(File.join(root, "Cargo.lock"))[/^name = "#{name}"\nversion = "([^"]+)"$/, 1]
  end

  def test_the_metadata_names_the_locked_urlpattern
    assert_equal locked("urlpattern"), SPEC.metadata.fetch("urlpattern_version")
  end

  def test_the_manifest_pins_that_urlpattern
    manifest = File.read(File.join(ROOT, "ext/ferro_urlpattern_dylib/Cargo.toml"))

    assert_includes manifest, %(urlpattern = "=#{locked('urlpattern')}")
  end

  def test_the_readme_names_that_urlpattern
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "urlpattern #{locked('urlpattern')}"
  end

  # Cutter writes a release's tag into the lines of the README that hold
  # the gem's own tag (.config/cutter.yml). A ferro-url tag of its own
  # would stay where it was as ferro-url releases, so the README names
  # ferro-url from the gem's own tag, whose tree holds the ferro-url this
  # release was made with and tested against.
  def test_the_readme_installs_the_needed_gems_from_the_gems_own_release_tag
    tag, globbed, listed = File.read(File.join(ROOT, "README.rdoc"))
      .match(%r!^  git "[^"]+", tag: "([^"]+)",\n    glob: "gems/\{([^}]+)\}/\*\.gemspec", submodules: true do\n(.*?)^  end$!m)
      &.captures
    needed = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_urlpattern", "needs.yml")).keys
    gems = [*needed, "ferro-urlpattern"].sort

    assert_match %r{\Aferro-urlpattern/v\d}, tag
    assert_equal gems, listed.scan(/gem "([^"]+)"/).flatten.sort
    assert_equal gems, globbed.split(",").map { |name| "ferro-#{name}" }.sort
  end

  def test_the_gem_takes_urlpatterns_license_and_ruby_4
    assert_equal %w[MIT], SPEC.licenses
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end

  def test_the_gem_requires_each_gem_of_needs_yml_at_its_exact_version
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_urlpattern", "needs.yml"))
    required = SPEC.runtime_dependencies.to_h { |dependency| [dependency.name, dependency.requirement.to_s] }

    assert_equal needs.transform_values { |version| "= #{version}" }, required.slice(*needs.keys)
    assert_includes needs.keys, "ferro-url"
    assert_includes needs.keys, "ferro-regex"
  end

  # A Url that crosses as its text and is parsed back there is the same
  # Url only if both sides run one version of url.
  def test_the_url_the_gem_locks_is_the_one_ferro_url_locks
    url_root = File.join(File.dirname(ROOT), "url")

    assert_equal locked("url", url_root), locked("url")
  end
end
