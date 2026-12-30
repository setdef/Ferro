# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "fileutils"
require "tmpdir"

# The record of the Cargo features a gem's shared library was built with,
# which another gem builds with and compares as it is required
# (gems/std/docs/contributors/design.md, "The features a library was built
# with"). The gems here are made up: ferro-time's and ferro-kdl's tests
# build and load real ones.
class TestLibraryFeatures < Minitest::Test
  include StdSuite

  LibraryFeatures = Ferro::Std.const_get(:LibraryFeatures)

  # An installed gem's specification, as far as the class reads it.
  Spec = Data.define(:name, :full_gem_path, :extension_dir)

  # Yields a folder that a gem's record goes in, below +path+ of a new
  # folder, and that new folder.
  private def in_folder(*path)
    Dir.mktmpdir("ferro-library-features") do |dir|
      folder = File.join(dir, *path)
      FileUtils.mkdir_p(folder)
      yield folder, dir
    end
  end

  private def features(*names)
    LibraryFeatures.new("ferro-ink_well", names)
  end

  def test_a_record_reads_back_as_it_was_written
    [[], %w[v1 v1-fallback]].each do |names|
      in_folder do |folder|
        features(*names).write(folder)

        assert_equal ["ferro_ink_well_features"], Dir.children(folder)
        assert_equal names, LibraryFeatures.read("ferro-ink_well", folder).names
      end
    end
  end

  def test_the_features_go_to_cargo_as_the_library_crate_s
    assert_equal %w[ferro_ink_well_dylib/v1 ferro_ink_well_dylib/v1-fallback], features("v1", "v1-fallback").cargo_features
  end

  def test_make_install_puts_the_record_beside_the_extension
    rules = features("v1").makefile_rules

    assert_includes rules, "install: install-ferro_ink_well_features\n"
    assert_includes rules, "\n\t$(INSTALL_DATA) ferro_ink_well_features $(RUBYARCHDIR)\n"
  end

  # A gem's build records the features of its own library and those of one it
  # is built on, as ferro-notify_rust's does with ferro-time's. Make keeps one
  # recipe for a target, so with one name for both, it would install one record.
  def test_two_records_in_one_makefile_are_two_targets
    targets = %w[ferro-ink_well ferro-paper].map { |name| LibraryFeatures.new(name, []).makefile_rules[/^install-\S+(?=: install-so$)/] }

    assert_equal %w[install-ferro_ink_well_features install-ferro_paper_features], targets
  end

  def test_a_checkout_s_record_is_in_its_lib
    in_folder("lib", "ferro", "ink_well") do |folder, dir|
      features("v1").write(folder)

      assert_equal %w[v1], LibraryFeatures.installed("ferro-ink_well", dir, specs: []).names
    end
  end

  # RubyGems installs an extension in a folder outside the gem's.
  def test_an_installed_gem_s_record_is_where_rubygems_puts_its_extension
    in_folder("extensions", "ferro", "ink_well") do |folder, dir|
      gem_dir = File.join(dir, "gem")
      features("v1").write(folder)
      other = Spec.new(name: "ferro-ink_well", full_gem_path: "elsewhere", extension_dir: "elsewhere")
      installed = Spec.new(name: "ferro-ink_well", full_gem_path: gem_dir, extension_dir: File.join(dir, "extensions"))

      assert_equal %w[v1], LibraryFeatures.installed("ferro-ink_well", gem_dir, specs: [other, installed]).names
    end
  end

  # A precompiled gem holds an extension for each Ruby ABI, with the record
  # of its build beside it (tasks/platform_gem.rb in the repository).
  def test_a_precompiled_gem_s_record_is_beside_the_extension_for_the_ruby_s_abi
    in_folder("lib", "ferro", "ink_well", "4.0.0") do |folder, dir|
      features("v1").write(folder)

      assert_equal %w[v1], LibraryFeatures.installed("ferro-ink_well", dir, specs: [], abi: "4.0.0").names
      assert_raises(LibraryFeatures::Missing) { LibraryFeatures.installed("ferro-ink_well", dir, specs: [], abi: "4.1.0") }
    end
  end

  def test_a_gem_with_no_record_is_to_be_installed_again
    in_folder do |folder|
      error = assert_raises(LibraryFeatures::Missing) { LibraryFeatures.installed("ferro-ink_well", folder, specs: []) }

      assert_equal "ferro-ink_well in #{folder} records no features: install ferro-ink_well again", error.message
    end
  end

  def test_the_same_features_in_any_order_pass
    assert_nil features("v1", "v1-fallback").check!("ferro-quill", %w[v1-fallback v1])
  end

  def test_other_features_raise_load_error_and_say_what_to_install
    error = assert_raises(LoadError) { features.check!("ferro-quill", %w[v1 v1-fallback]) }

    assert_equal "ferro-ink_well is installed with v1, v1-fallback, and ferro-quill was built without features: " \
      "install ferro-quill again, from source", error.message
  end
end
