# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require_relative "../ext/ferro_std/std_notices"

# Rust's notices for its standard library, which an install from source takes
# from the toolchain (gems/std/docs/contributors/design.md, "License notices").
class TestStdNotices < Minitest::Test
  include StdSuite

  def setup
    @dir = Dir.mktmpdir("ferro-std-rust")
    @doc = File.join(@dir, "doc")
    @folder = File.join(@dir, "licenses")
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  private def write(*files)
    files.each do |file|
      FileUtils.mkdir_p(File.dirname(File.join(@doc, file)))
      File.write(File.join(@doc, file), file)
    end
    FerroStdStdNotices.new(@doc).write(@folder)
  end

  def test_the_toolchains_notices_and_license_texts_are_copied_beside_the_list
    written = write("COPYRIGHT-library.html", "licenses/Unicode-3.0.txt", "licenses/LLVM-exception.txt")

    assert_equal %w[LICENSE-DEPENDENCIES.md LICENSE-RUST-STANDARD-LIBRARY.html Unicode-3.0.txt LLVM-exception.txt],
      written.map { |path| File.basename(path) }
    assert_equal "COPYRIGHT-library.html", File.read(written[1])
    assert_includes File.read(written.first), "LICENSE-RUST-STANDARD-LIBRARY.html,\nbeside this file"
  end

  def test_a_toolchain_without_them_leaves_a_list_that_says_where_they_are
    written = write("COPYRIGHT-library.html")

    assert_equal [File.join(@folder, "LICENSE-DEPENDENCIES.md")], written
    assert_includes File.read(written.first), "has no notices for the library in #{@doc}."
  end

  def test_a_second_build_leaves_nothing_of_the_first
    FileUtils.mkdir_p(@folder)
    File.write(File.join(@folder, "old.txt"), "")
    write

    assert_equal %w[LICENSE-DEPENDENCIES.md], Dir.children(@folder)
  end

  def test_the_build_installed_them_beside_the_extension
    folder = File.join(NATIVE, "licenses")

    assert_includes File.read(File.join(folder, "LICENSE-DEPENDENCIES.md")), "## Rust's standard library"
    assert_includes File.read(File.join(folder, "LICENSE-RUST-STANDARD-LIBRARY.html"), encoding: "UTF-8"), "The Rust Standard Library"
  end
end
