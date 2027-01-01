# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"

# The gem names the release of futures-io it binds where a tool reads it
# (metadata), where Cargo locks it (Cargo.lock), and where a user reads it
# (README), and the releases of the gems it runs on where RubyGems reads
# them (the gemspec) and where the build reads them (needs.yml). They must
# agree.
class TestGem < Minitest::Test
  ROOT = FuturesIoSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-futures_io.gemspec"))

  # futures-io's release, as Cargo.lock locks it.
  LOCKED = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "futures-io"\nversion = "([^"]+)"$/, 1]

  def test_the_metadata_names_the_locked_futures_io
    assert_equal "0.3.34", LOCKED
    assert_equal LOCKED, SPEC.metadata.fetch("futures_io_version")
  end

  # The union of the features that the crates in Ferro's gems ask for
  # (gems/futures_io/docs/contributors/design.md, "futures-io's features").
  def test_the_library_builds_futures_io_with_the_features_ferro_s_programs_ask_for
    manifest = File.read(File.join(ROOT, "ext", "ferro_futures_io_dylib", "Cargo.toml"))

    assert_includes manifest, "futures-io = \"=0.3.34\"\n"
  end

  def test_the_readme_names_that_futures_io
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "futures-io #{LOCKED}"
  end

  # rake pins:check says whether needs.yml requires the right releases
  # (tasks/needs_check.rb).
  def test_the_gem_requires_what_needs_yml_lists
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_futures_io", "needs.yml"))
    required = SPEC.runtime_dependencies.to_h { |dependency| [dependency.name, dependency.requirement] }

    assert_equal needs.transform_values { |requirement| Gem::Requirement.new(requirement) }, required.except("rb_sys")
  end

  def test_the_gem_takes_futures_io_s_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
