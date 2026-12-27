# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "json"

# On Windows the shared library exports rb-sys's C fallbacks by the names
# ext/ferro_rb_sys_dylib/fallbacks.txt lists, since LLD's MinGW driver
# takes no pattern, so the list has to be every function rb-sys's
# compiled.c defines, at the release Cargo.lock locks
# (gems/rb_sys/docs/contributors/design.md, "rb-sys's C fallbacks").
class TestFallbacks < Minitest::Test
  include RbSysSuite

  # The functions rb-sys's compiled.c defines: each name that starts a
  # line, or follows the return type on it, before its parameters.
  def self.defined_in_compiled_c
    version, errors, status = Open3.capture3("rustc", "-vV", chdir: ROOT)
    raise "rustc -vV: #{errors}" unless status.success?

    # Cargo downloads only the crates a build compiles, so offline, its
    # metadata fails on a crate only another platform builds, unless it is
    # narrowed to this one.
    output, errors, status = Open3.capture3("cargo", "metadata", "--format-version", "1", "--offline", "--locked",
      "--filter-platform", version[/^host: (\S+)$/, 1], chdir: ROOT)
    raise "cargo metadata: #{errors}" unless status.success?

    manifest = JSON.parse(output).fetch("packages").find { |package| package.fetch("name") == "rb-sys" }.fetch("manifest_path")
    source = File.read(File.join(File.dirname(manifest), "src", "stable_api", "compiled.c"))
    source.scan(/^(?:[\w ]+[ *])?(impl_\w+)\(/).flatten
  end

  def test_the_list_is_every_fallback_rb_sys_compiles
    listed = File.readlines(File.join(ROOT, "ext", "ferro_rb_sys_dylib", "fallbacks.txt"), chomp: true)
      .map(&:strip).reject { |line| line.empty? || line.start_with?("#") }

    assert_equal TestFallbacks.defined_in_compiled_c.sort, listed.sort
  end
end
