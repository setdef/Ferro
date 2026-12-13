# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# What the extension tells a Ferro gem about the libraries it loaded.
class TestRuntime < Minitest::Test
  include RuntimeSuite

  def test_rustc_is_what_rustc_prints_for_the_compiler_that_built_the_libraries
    printed, status = Open3.capture2("rustc", "-V")

    assert_predicate status, :success?
    assert_equal printed.strip, Ferro::Runtime::RUSTC
  end

  def test_rustc_is_frozen_so_any_ractor_reads_it
    experimental = Warning[:experimental]
    Warning[:experimental] = false

    assert_predicate Ferro::Runtime::RUSTC, :frozen?
    assert_equal Ferro::Runtime::RUSTC, Ractor.new { Ferro::Runtime::RUSTC }.value
  ensure
    Warning[:experimental] = experimental
  end

  def test_the_version_is_the_gems
    assert_equal Gem::Specification.load(File.join(ROOT, "ferro-runtime.gemspec")).version.to_s, Ferro::Runtime::VERSION
  end
end
