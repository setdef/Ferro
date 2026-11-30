# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The sections a help_template places (usage-lib 7.4.1 src/help_template.rs).
class TestHelpTemplate < Minitest::Test
  include UsageSuite

  H = Ferro::UsageLib::HelpTemplate

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: tests of usage-lib 7.4.1's help_template,
  #   src/help_template.rs:595-692

  def test_whitespace_alone_is_not_a_layout
    refute H.is_set("")
    refute H.is_set("  \n\t")
    assert H.is_set("{{usage}}")
    assert_nil H.check("")
  end

  def test_a_placeholder_naming_no_section_is_refused_by_name
    error = assert_raises(RuntimeError) { H.check("{{about}}{{options}}") }

    assert_includes error.message, '"options"'
    assert_includes error.message, "`{{flags}}`"
    assert_nil H.check("{{ about }} {{usage}}")
    assert_nil H.check("no placeholders at all")
    assert_raises(RuntimeError) { H.check("{{usage") }
  end

  def test_substitution_takes_only_the_names_it_is_given
    filled = H.substitute("[{{usage}}]{{ nope }}") { |name| "Usage: ex" if name == "usage" }

    assert_equal "[Usage: ex]{{ nope }}", filled
  end

  def test_colour_markup_is_checked_and_removed_from_plain_pages
    assert_nil H.check("{$heading}Usage:{/$} {{usage}}")
    assert_raises(RuntimeError) { H.check("{$orange}no{/$}") }
    assert_raises(RuntimeError) { H.check("{$red}unclosed") }
    assert_raises(RuntimeError) { H.check("orphan{/$}") }

    assert_equal "Custom\nLiteral {$red} prose", H.substitute("{$heading}Custom{/$}\n{{about}}") { "Literal {$red} prose" }
    assert_nil H.check("{$$heading}literal{/$$}")
    assert_equal "{$heading}literal{/$}", H.substitute("{$$heading}literal{/$$}") { nil }
    assert_equal "before {$red and Usage: ex", H.substitute("before {$red and {{usage}}") { "Usage: ex" }
    assert_includes assert_raises(RuntimeError) { H.check("{$}") }.message, "empty style tag"
  end

  def test_a_section_that_came_out_empty_leaves_no_gap_behind
    template = "{{usage}}\n\n{{args}}\n\n{{flags}}"
    full = H.substitute(template) do |name|
      case name
      when "usage" then "Usage: ex"
      when "args" then "Arguments:\n  <file>"
      else "Flags:\n  --force"
      end
    end

    assert_equal "Usage: ex\n\nArguments:\n  <file>\n\nFlags:\n  --force", full

    no_args = H.substitute(template) do |name|
      case name
      when "usage" then "Usage: ex"
      when "args" then ""
      else "Flags:\n  --force"
      end
    end

    assert_equal "Usage: ex\n\nFlags:\n  --force", no_args
  end

  def test_a_sections_own_indentation_survives_the_collapsing
    page = H.substitute("  {{flags}}") { "Flags:\n      --force  Do it anyway" }

    assert_equal "  Flags:\n      --force  Do it anyway", page
  end

  # SPDX-SnippetEnd

  def test_sections_and_styles_are_the_crates
    assert_equal %w[about usage commands args flags grouped_args ungrouped_args grouped_flags ungrouped_flags after_help],
      H::SECTIONS
    assert_equal 24, H::STYLES.size
    assert_equal %w[heading option metavar command], H::STYLES.first(4)
    assert_equal "underline", H::STYLES.last
    assert_predicate H::SECTIONS, :frozen?
    assert(H::STYLES.all?(&:frozen?))
    assert Ractor.shareable?(H::SECTIONS)
  end

  def test_check_style
    assert_nil H.check_style("cyan+bold")
    assert_equal "has an empty style", assert_raises(RuntimeError) { H.check_style("") }.message
    assert_includes assert_raises(RuntimeError) { H.check_style("cyan+orange") }.message, 'names no style "orange"'
  end

  def test_substitute_takes_a_callable_or_a_block
    sections = { "usage" => "Usage: ex" }

    assert_equal "Usage: ex", H.substitute("{{usage}}", sections.method(:[]))
    assert_raises(ArgumentError) { H.substitute("{{usage}}", sections.method(:[])) { "x" } }
    assert_raises(ArgumentError) { H.substitute("{{usage}}") }
    assert_raises(TypeError) { H.substitute("{{usage}}", "not callable") }
  end

  def test_the_section_must_answer_a_string_or_nil
    assert_raises(TypeError) { H.substitute("{{usage}}") { 7 } }
  end

  def test_an_exception_in_the_section_stops_the_substitution
    asked = []
    error = assert_raises(KeyError) do
      H.substitute("{{usage}}{{args}}") do |name|
        asked << name
        raise KeyError, "no #{name}"
      end
    end

    assert_equal "no usage", error.message
    assert_equal ["usage"], asked
  end
end
