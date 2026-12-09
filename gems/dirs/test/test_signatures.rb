# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "rdoc"

# What RDoc makes of the doc comments on the signatures, which a user reads
# as HTML and in ri.
class TestSignatures < Minitest::Test
  include DirsSuite

  SIGNATURES = File.join(ROOT, "sig/ferro/dirs.rbs")

  # RDoc 8.1 reads a backslash in a Markdown table cell as an escape and
  # drops it, so a Windows path there reads C:UsersAlice, unless the cell
  # holds it as code.
  def test_each_windows_path_in_a_table_keeps_its_backslashes
    tables = File.read(SIGNATURES).scan(/^ *# \|.*(?:\n *# \|.*)*/)

    refute_empty tables
    tables.each do |table|
      html = RDoc::Markdown.parse(table.gsub(/^ *# ?/, "")).accept(RDoc::Markup::ToHtml.new)

      refute_match(/C:[A-Za-z]/, html)
      assert_includes html, "<code>C:\\Users\\" if table.include?("C:\\Users")
    end
  end
end
