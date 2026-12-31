# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "bounded_child"
require "rbconfig"
require "tmpdir"

# The gem names the arboard it binds in one place a user reads (README),
# one a tool reads (metadata), and two Cargo reads (manifest, lockfile).
# They must agree.
class TestGem < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-arboard.gemspec"))

  private def locked_arboard
    File.read(File.join(ROOT, "Cargo.lock"))[/^name = "arboard"\nversion = "([^"]+)"$/, 1]
  end

  def test_the_metadata_names_the_locked_arboard
    assert_equal locked_arboard, SPEC.metadata.fetch("arboard_version")
  end

  # A manifest's arboard line, and its wayland-data-control feature.
  private def manifest(crate)
    text = File.read(File.join(ROOT, "ext", crate, "Cargo.toml"))
    [text[/^arboard = .*$/], text[/^wayland-data-control = \[([^\]]*)\]/m, 1].to_s.scan(/"([^"]+)"/).flatten, text]
  end

  # arboard's default, image-data, is built in, on the dependency line, where
  # --no-default-features cannot remove it. wayland-data-control is the
  # gem's feature, forwarding to the library's and from there to arboard's,
  # off unless an installer asks (gems/arboard/docs/contributors/design.md,
  # "Dependencies and Cargo features").
  def test_the_manifests_pin_that_arboard_and_forward_wayland_data_control
    {
      "ferro_arboard" => %w[ferro_arboard_dylib/wayland-data-control],
      "ferro_arboard_dylib" => %w[arboard/wayland-data-control dep:ferro_memchr_dylib dep:ferro_thiserror_dylib],
      "ferro_arboard_core" => [],
    }.each do |crate, forwarded|
      arboard, feature, text = manifest(crate)

      assert_includes arboard, %(version = "=#{locked_arboard}"), crate
      assert_includes arboard, %(default-features = false, features = ["image-data"]), crate
      assert_equal forwarded, feature, crate
      refute_match(/^default = /, text, crate)
    end
  end

  # A gem that uses arboard's library builds it with the features recorded
  # beside it (gems/std/docs/contributors/design.md, "The features a library
  # was built with").
  def test_the_build_records_its_features_beside_the_library
    assert_equal Ferro::Arboard::FEATURES, Ferro::Std.const_get(:LibraryFeatures).installed("ferro-arboard", ROOT).names
  end

  # The build reports what the repository's compile chose: arboard's
  # defaults unless FERRO_OPTIONS names the gem's option set
  # (tasks/ferro_gems.rb), so a build fails here when the feature leaks
  # into the default, or never reaches Cargo.
  def test_the_build_reports_the_features_it_was_compiled_with
    set = ENV.fetch("FERRO_OPTIONS", "").split(",").map(&:strip).find { |each| each.start_with?("arboard:") }
    expected = {
      nil => [],
      "arboard:wayland-data-control" => %w[wayland-data-control],
    }.fetch(set)

    assert_equal expected, Ferro::Arboard::FEATURES
  end

  def test_features_are_frozen_strings
    assert_predicate Ferro::Arboard::FEATURES, :frozen?
    assert(Ferro::Arboard::FEATURES.all? { |name| name.is_a?(String) && name.frozen? })
  end

  # The default build reports no feature, so the test above has no name to
  # check there. This one loads the gem in a child Ruby whose native layer
  # reports one, as a build with the feature does: Rust hands Ruby a new
  # String for each name, and FEATURES must freeze it.
  def test_each_feature_name_the_native_layer_reports_is_frozen_in_every_build
    Dir.mktmpdir("ferro-features") do |dir|
      path = File.join(dir, "child.rb")
      File.write(path, <<~RUBY)
        module Ferro; module Arboard; module Native; end; end; end
        reporting = Module.new { def features = [String.new("wayland-data-control")] }
        Ferro::Arboard::Native.singleton_class.prepend(reporting)
        require "ferro/arboard"
        Ferro::Arboard::FEATURES.each { |name| puts "\#{name} \#{name.class} \#{name.frozen?}" }
      RUBY
      status, output = BoundedChild.run(ClipboardSuite::UNBUNDLED, RbConfig.ruby, *ClipboardSuite::INCLUDES, path, limit: 30)

      assert_predicate status, :success?, output
      assert_equal "wayland-data-control String true\n", output
    end
  end

  # Each needed gem at the version needs.yml lists, which is the version of
  # the gem beside this one in the repository.
  def test_the_gem_requires_each_gem_of_needs_yml_at_its_exact_version
    needs = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_arboard", "needs.yml"))
    required = SPEC.runtime_dependencies.to_h { |dependency| [dependency.name, dependency.requirement.to_s] }

    assert_equal needs.transform_values { |version| "= #{version}" }, required.slice(*needs.keys)
    needs.each do |name, version|
      constant = name.delete_prefix("ferro-").split("_").map(&:capitalize).join
      assert_equal version, Ferro.const_get(constant).const_get(:VERSION), name
    end
  end

  def test_the_readme_names_that_arboard
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "arboard #{locked_arboard}"
  end

  def test_the_gem_takes_arboards_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
