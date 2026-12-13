# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "fiddle"

# rb-sys compiles C fallbacks for Ruby's inline functions where it has no
# Rust implementation for the Ruby it builds against, and every crate that
# inlines one of rb-sys's wrappers calls the fallback by name. rustc keeps
# them local to the shared library, so build.rs exports them, and a gem that
# links the library finds them there (gems/runtime/docs/contributors/design.md,
# "rb-sys's C fallbacks").
class TestFallbacks < Minitest::Test
  include RuntimeSuite

  # The names build.rs exports, from fallbacks.txt.
  NAMES = File.readlines(File.join(ROOT, "ext/ferro_runtime_core/fallbacks.txt"), chomp: true)
    .map(&:strip).reject { |line| line.empty? || line.start_with?("#") }.freeze

  # The newest Ruby rb-sys has a Rust implementation of its stable API for,
  # which build.rs names in NEWEST_RUST_STABLE_API.
  NEWEST_RUST_IMPLEMENTATION = File.read(File.join(ROOT, "ext/ferro_runtime_core/build.rs"))[/"DEP_RB_VERSION_GT_(\d+_\d+)"/, 1]

  private def library
    Fiddle::Handle.new(File.join(NATIVE, RuntimeSuite.core_library))
  end

  private def exported?(name)
    library[name]
    true
  rescue Fiddle::DLError
    false
  end

  private def fallbacks_compiled?(ruby_version = RUBY_VERSION)
    Gem::Version.new(ruby_version) >= Gem::Version.new("#{NEWEST_RUST_IMPLEMENTATION.tr('_', '.')}.99")
  end

  def test_the_names_are_rb_syss_fallbacks_at_the_locked_version
    compiled = File.read(File.join(RuntimeSuite.rb_sys_dir, "src/stable_api/compiled.c"))

    assert_equal compiled.scan(/\bimpl_[a-z0-9_]+/).uniq, NAMES
  end

  def test_rb_sys_has_no_rust_implementation_newer_than_build_rs_names
    versions = Dir.children(File.join(RuntimeSuite.rb_sys_dir, "src/stable_api")).filter_map { |name| name[/\Aruby_(\d+_\d+)\.rs\z/, 1] }

    assert_equal NEWEST_RUST_IMPLEMENTATION, versions.max_by { |version| Gem::Version.new(version.tr("_", ".")) }
  end

  def test_rb_sys_compiles_fallbacks_only_past_its_newest_rust_implementation
    refute fallbacks_compiled?("4.0.10")
    assert fallbacks_compiled?("4.1.0")
  end

  def test_the_library_exports_each_fallback_this_ruby_builds_it_with
    expected = fallbacks_compiled? ? NAMES : []

    assert_equal expected, NAMES.select { |name| exported?(name) }
  end
end
