# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require_relative "../ext/ferro_std/notices"

# The list of the crates in a compiled extension with what each asks to travel
# with a binary (gems/std/docs/contributors/design.md, "License notices").
class TestNotices < Minitest::Test
  include StdSuite

  def setup
    @dir = Dir.mktmpdir("ferro-std-notices")
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  # A crate under +license+ whose package has +files+, as cargo metadata gives
  # it.
  private def crate(name, license, *files, **fields)
    dir = File.join(@dir, name)
    files.each_slice(2) do |path, text|
      FileUtils.mkdir_p(File.dirname(File.join(dir, path)))
      File.binwrite(File.join(dir, path), text)
    end
    FileUtils.mkdir_p(dir)
    { "name" => name, "version" => "1.0.0", "license" => license, "manifest_path" => File.join(dir, "Cargo.toml") }
      .merge(fields.transform_keys(&:to_s))
  end

  private def notices(*crates, shipped: [])
    FerroStdNotices.new(crates, shipped)
  end

  def test_a_crate_is_listed_with_its_license_authors_and_repository
    text = notices(crate("kdl", "Apache-2.0", authors: ["Kat", "Ada"], repository: "https://example.com/kdl")).to_s

    assert_includes text, "links the 1 crates below"
    assert_includes text, "## kdl 1.0.0\n\nLicense: Apache-2.0\nAuthors: Kat, Ada\nRepository: https://example.com/kdl\n"
  end

  def test_the_crates_are_in_the_order_of_their_names
    headings = notices(crate("winnow", "MIT"), crate("bytes", "MIT")).to_s.scan(/^## (\S+)/).flatten

    assert_equal %w[bytes winnow], headings
  end

  def test_the_copyright_lines_are_quoted_from_the_license_files
    text = notices(crate("bytes", "MIT", "LICENSE", "MIT License\r\n\r\n  Copyright (c) 2018 Carl Lerche\r\n")).to_s

    assert_includes text, "Copyright notices, from LICENSE:\n\n- Copyright (c) 2018 Carl Lerche\n"
  end

  def test_a_licenses_own_talk_of_copyright_is_no_notice
    license = "Copyright [yyyy] [name of copyright owner]\nCopyright notice and license\nCopyright (c) <year> <copyright holders>\n"

    assert_includes notices(crate("log", "MIT", "LICENSE", license)).to_s, "No copyright notice is in the package's license files."
  end

  def test_notice_files_and_the_licenses_of_code_a_crate_vendors_are_quoted_whole
    text = notices(crate("usage-lib", "MIT", "NOTICE", "Takes code from kdl.\n", "third-party/LICENSE", "```\nApache\n```\n",
      "tests/LICENSE", "a test's", "src/licenses.rs", "code")).to_s

    assert_includes text, "NOTICE:\n\n```text\nTakes code from kdl.\n```"
    assert_includes text, "third-party/LICENSE:\n\n````text\n```\nApache\n```\n````"
    refute_includes text, "a test's"
    refute_includes text, "licenses.rs"
  end

  def test_a_file_that_a_notice_names_is_quoted
    text = notices(crate("usage-lib", "MIT", "NOTICE", "See docs/kdl for its terms.", "docs/kdl", "kdl's terms")).to_s

    assert_includes text, "kdl's terms"
  end

  def test_the_gem_needs_the_text_of_each_license_it_does_not_have
    either = crate("log", "MIT OR Apache-2.0")
    old = crate("dlopen2", "MIT/Apache-2.0")
    both = crate("unicode-ident", "(MIT OR Apache-2.0) AND Unicode-3.0")

    assert_equal({ "Unicode-3.0" => [both] }, notices(either, old, both, shipped: %w[Apache-2.0]).missing_licenses)
  end

  def test_a_license_text_comes_from_the_first_crate_that_has_it
    bare = crate("objc2", "MIT")
    held = crate("bytes", "MIT", "LICENSE-MIT", "MIT, by bytes")
    found = notices(bare, held)

    assert_equal [held, "MIT, by bytes"], found.license_source("MIT", [bare, held])
  end

  def test_a_license_text_is_taken_from_the_file_named_for_it
    { "LICENSE-Zlib" => "Zlib", "LICENSE-APACHE" => "Apache-2.0", "UNLICENSE" => "Unlicense", "COPYING.MIT" => "MIT" }.each do |file, license|
      package = crate("crate-#{file}", license, file, "the text", license_file: (file if license == "MIT"))

      assert_equal "the text", notices(package).license_source(license, [package]).last
    end
  end

  def test_a_license_whose_text_no_crate_has_is_reported_with_the_crates
    crates = [crate("objc2", "MIT"), crate("block2", "MIT")]
    error = assert_raises(FerroStdNotices::Missing) { notices(*crates).license_source("MIT", crates) }

    assert_equal "no license file for MIT is in the package of objc2 1.0.0, block2 1.0.0", error.message
  end
end
