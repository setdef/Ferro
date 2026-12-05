# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require_relative "test_helper"

# A renderer's +new+ on a subclass answers an instance of the subclass
# (docs/contributors/design/translation.md, the rows for a class method on a
# subclass).
class TestSubclassRenderers < Minitest::Test
  include UsageSuite

  def test_markdown_renderer_new_answers_an_instance_of_its_receiver
    skip "no markdown feature" unless U.const_defined?(:Docs, false) && U::Docs.const_defined?(:Markdown, false)

    spec = spec(%(name "x"\nbin "x"\n))
    subclasses_of(U::Docs::Markdown::MarkdownRenderer).each do |sub|
      renderer = sub.new(spec)
      assert_instance_of sub, renderer
      assert_equal U::Docs::Markdown::MarkdownRenderer.new(spec).render_spec, renderer.render_spec
    end
  end

  def test_manpage_renderer_new_answers_an_instance_of_its_receiver
    skip "no manpage feature" unless U.const_defined?(:Docs, false) && U::Docs.const_defined?(:Manpage, false)

    spec = spec(%(name "x"\nbin "x"\n))
    subclasses_of(U::Docs::Manpage::ManpageRenderer).each do |sub|
      renderer = sub.new(spec)
      assert_instance_of sub, renderer
      assert_equal U::Docs::Manpage::ManpageRenderer.new(spec).render, renderer.render
    end
  end
end
