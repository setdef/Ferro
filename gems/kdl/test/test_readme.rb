# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# The README's examples say what the gem does.
class TestReadme < Minitest::Test
  include KdlSuite

  README = File.read(File.join(KdlSuite::ROOT, "README.rdoc"))

  def test_the_first_example_prints_the_document_back_and_reports_the_fault
    text = README[/^  text = <<~KDL\n(.*?)^  KDL\n/m, 1].gsub(/^ {4}/, "")

    assert_equal text, KdlDocument.parse(text).to_s
    assert_includes README, "document.to_s == text # => true"

    error = assert_raises(Kdl::KdlError) { KdlDocument.parse("foo 1.") }
    diagnostic = error.diagnostics.first

    assert_equal "Failed to parse KDL document", error.message
    assert_equal "Non-digit character found after the '.' of a float", diagnostic.message
    assert_equal "not float", diagnostic.label
    assert_equal 4...6, diagnostic.span
    assert_equal "1.", error.input.byteslice(diagnostic.span)
    [
      "# => \"Non-digit character found after the '.' of a float\"",
      "# => \"not float\"",
      "# => 4...6",
      "# => \"1.\"",
].each { |line| assert_includes README, line }
  end

  def test_the_print_example
    text = %(// build settings\nname "shop"  /* the site */ version=2\n)

    assert_equal text, KdlDocument.parse(text).to_s
    assert_includes README, %(text = %(// build settings\\nname "shop"  /* the site */ version=2\\n))
  end

  def test_the_problems_example
    problems = lambda do |text|
      KdlDocument.parse(text)
      []
    rescue Kdl::KdlError => error
      error.diagnostics.map { |diagnostic| "#{error.input.byteslice(diagnostic.span)}: #{diagnostic}" }
    end

    assert_equal ["1asdf: Expected integer"], problems.call("Best\u{1F38A}est 1asdf 2")
    assert_empty problems.call(%(name "shop"))
    assert_includes README, %(# => ["1asdf: Expected integer"])
  end
end
