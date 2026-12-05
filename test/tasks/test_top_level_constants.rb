# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"

# ferro-time defines Ferro::Time and Ferro::Time::Date, so inside module
# Ferro a bare Time or Date can name the binding, not Ruby's class
# (docs/contributors/design/translation.md). RuboCop's
# Lint/ConstantResolution refuses one in every other gem's lib; RuboCop does
# not read RBS, so this test refuses one in every other gem's signatures.
#
# ferro-kdl's KdlValue has variant classes named String, Integer, and Float,
# so inside module KdlValue those three names stand for the variants, and
# a bare one in ferro-kdl's signatures there may name the wrong class
# (docs/contributors/design/gems/kdl.md, "Values"). gems/kdl/.rubocop.yml
# lists them for the gem's Ruby, and this test checks its signatures.
class TestTopLevelConstants < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # A Time or Date with no namespace before it: not ::Time, not
  # Ferro::Time::Date, and not part of a longer name.
  BARE = /(?<![\w:])(?:Time|Date)(?!\w)/

  # A String, Integer, or Float with no namespace before it.
  SHADOWED = /(?<![\w:])(?:String|Integer|Float)(?!\w)/

  # The bare Time and Date references in +source+, an RBS file's text, as
  # "line: text", skipping the SPDX header's comment lines.
  private def bare_references(source)
    source.each_line.with_index(1).filter_map do |line, number|
      next if line.lstrip.start_with?("#")

      "#{number}: #{line.strip}" if line.match?(BARE)
    end
  end

  # The bare String, Integer, and Float references inside module KdlValue in
  # +source+, an RBS file's text, as "line: text", skipping comments and the
  # declarations of the variant classes themselves.
  private def shadowed_references(source)
    indent = nil
    source.each_line.with_index(1).filter_map do |line, number|
      width = line[/\A */].size
      if indent.nil?
        indent = width if line.match?(/\A\s*module KdlValue\b/)
        next
      end
      indent = nil if width == indent && line.strip == "end"
      next if line.lstrip.start_with?("#") || line.match?(/\A\s*class (?:String|Integer|Float)\b/)

      "#{number}: #{line.strip}" if line.match?(SHADOWED)
    end
  end

  def test_the_check_finds_a_bare_time_or_date_and_nothing_else
    assert_equal ["1: def at: (Time time) -> Date"], bare_references("def at: (Time time) -> Date\n")
    assert_empty bare_references("# Time\ndef at: (::Time time) -> ::Date\n")
    assert_empty bare_references("def at: (Ferro::Time::Date date, DateTime d, Times t) -> void\n")
  end

  def test_the_check_finds_a_bare_string_integer_or_float_inside_kdl_value_only
    source = "module KdlValue\n  class String\n    def a: (String s, ::Integer i) -> Float\n  end\nend\ndef b: (String s) -> void\n"

    assert_equal ["3: def a: (String s, ::Integer i) -> Float"], shadowed_references(source)
    assert_empty shadowed_references("module KdlValue\n  # a String\n  def a: (::String s) -> KdlValue::Float\nend\n")
  end

  def test_signatures_outside_ferro_time_name_ruby_s_time_and_date_from_the_top
    files = Dir.chdir(ROOT) { `git ls-files -- "gems/*/sig/*.rbs" "gems/*/sig/**/*.rbs"`.split("\n") }
    files = files.uniq.reject { |path| path.start_with?("gems/time/") }
    refute_empty files
    offenses = files.flat_map do |path|
      bare_references(File.read(File.join(ROOT, path))).map { |reference| "#{path}:#{reference}" }
    end
    assert_empty offenses, "write ::Time and ::Date (docs/contributors/design/translation.md)"
  end

  def test_signatures_in_ferro_kdl_name_the_variant_or_ruby_s_class_inside_kdl_value
    files = Dir.chdir(ROOT) { `git ls-files -- "gems/kdl/sig/*.rbs" "gems/kdl/sig/**/*.rbs"`.split("\n") }
    refute_empty files
    offenses = files.flat_map do |path|
      shadowed_references(File.read(File.join(ROOT, path))).map { |reference| "#{path}:#{reference}" }
    end
    assert_empty offenses, "write ::String, ::Integer, and ::Float inside KdlValue (gems/kdl/.rubocop.yml)"
  end
end
