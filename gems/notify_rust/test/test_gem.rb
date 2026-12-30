# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The gem names the notify-rust it binds in one place a user reads
# (README), one a tool reads (metadata), and two Cargo reads (manifest,
# lockfile). They must agree.
class TestGem < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-notify_rust.gemspec"))
  LIBRARY_FEATURES = Ferro::Std.const_get(:LibraryFeatures)

  private def locked_notify_rust
    File.read(File.join(ROOT, "Cargo.lock"))[/^name = "notify-rust"\nversion = "([^"]+)"$/, 1]
  end

  def test_the_metadata_names_the_locked_notify_rust
    assert_equal locked_notify_rust, SPEC.metadata.fetch("notify_rust_version")
  end

  # Every gem binds its crate's latest release
  # (docs/contributors/design/repository.md, "Versions and releases"), which
  # for notify-rust is 4.19.0.
  def test_it_binds_notify_rusts_latest_release
    assert_equal "4.19.0", locked_notify_rust
  end

  # notify-rust with images_no_default_features and chrono built in, by the
  # core, which the library links, and its default z kept by the extension's
  # own default, which hands it to the library and from there to the core, so
  # --no-default-features leaves it out;
  # gems/notify_rust/docs/contributors/design.md, "Cargo features and
  # dependencies", sorts the other features.
  def test_the_manifests_pin_that_notify_rust_and_forward_its_features
    extension, library, core = %w[ferro_notify_rust ferro_notify_rust_dylib ferro_notify_rust_core].map { |crate| File.read(File.join(ROOT, "ext", crate, "Cargo.toml")) }

    [library, core].each do |manifest|
      assert_includes manifest[/^notify-rust = .*$/], %(version = "=#{locked_notify_rust}", default-features = false)
    end
    assert_includes core[/^notify-rust = .*$/], %(features = ["images_no_default_features", "chrono"])
    assert_includes extension, %(\ndefault = ["z"]\n)
    refute_match(/^default = /, library)
    %w[z preview-macos-un d d_vendored].each do |feature|
      assert_includes extension, %(\n#{feature} = ["ferro_notify_rust_dylib/#{feature}"]\n)
      assert_includes library[/^#{feature} = \[[^\]]*\]/], %("ferro_notify_rust_core/#{feature}")
      assert_includes core[/^#{feature} = \[[^\]]*\]/], %("notify-rust/#{feature}")
    end
  end

  # A gem that uses notify-rust's library builds it with the features recorded
  # beside it (gems/std/docs/contributors/design.md, "The features a library
  # was built with").
  def test_the_build_records_its_features_beside_the_library
    assert_equal Ferro::NotifyRust::FEATURES, LIBRARY_FEATURES.installed("ferro-notify_rust", ROOT).names
  end

  # On macOS the library is built on time's, so the build records that one's
  # features too, and elsewhere it records none.
  def test_the_build_records_the_features_of_times_library_where_it_uses_it
    if RbConfig::CONFIG["host_os"].include?("darwin")
      assert_equal Ferro::Time::FEATURES, LIBRARY_FEATURES.read("ferro-time", NotifySuite::NATIVE).names
    else
      refute_path_exists File.join(NotifySuite::NATIVE, LIBRARY_FEATURES.new("ferro-time", []).record)
    end
  end

  # Each needed gem at the version needs.yml lists, which is the version of
  # the gem beside this one in the repository.
  def test_the_gem_requires_each_gem_of_needs_yml_at_its_exact_version
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_notify_rust", "needs.yml"))
    required = SPEC.runtime_dependencies.to_h { |dependency| [dependency.name, dependency.requirement.to_s] }

    assert_equal needs.transform_values { |version| "= #{version}" }, required.slice(*needs.keys)
    needs.each do |name, version|
      constant = name.delete_prefix("ferro-").split("_").map(&:capitalize).join
      assert_equal version, Ferro.const_get(constant).const_get(:VERSION), name
    end
  end

  def test_the_readme_names_that_notify_rust
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "notify-rust #{locked_notify_rust}"
  end

  def test_the_gem_takes_notify_rusts_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
