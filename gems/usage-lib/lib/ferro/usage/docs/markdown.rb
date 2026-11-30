# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Usage
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: usage-lib 7.4.1's docs::markdown, src/docs/markdown/renderer.rs:1-403
    #   and src/docs/markdown/{spec,cmd,arg,flag,config}.rs
    #++

    module Docs
      module Markdown
        class MarkdownTemplate
          extend Model::FieldlessEnum
          include Model::Variant

          variants :Spec, :Index, :Command, :Argument, :Flag, :Config

          def debug
            Native.markdown_template_debug(name)
          end
        end

        class MarkdownTheme
          extend Model::FieldlessEnum
          include Model::Variant

          variants :Compact, :Detailed

          def self.default
            _ = const_get(Native.markdown_theme_default, false)
          end

          def debug
            Native.markdown_theme_debug(name)
          end
        end

        class MarkdownRenderer
          include Model::Owned
          private_class_method :allocate

          def self.new(spec)
            Native.markdown_new(spec)
          end

          def debug
            Native.markdown_debug(self)
          end

          def with_header_level(header_level)
            change { Native.markdown_with_header_level(self, header_level) }
          end

          def with_multi(index)
            change { Native.markdown_with_multi(self, MarkdownRenderer.__send__(:boolean, index)) }
          end

          def with_url_prefix(url_prefix)
            change { Native.markdown_with_url_prefix(self, Arguments.string(url_prefix)) }
          end

          def with_html_encode(html_encode)
            change { Native.markdown_with_html_encode(self, MarkdownRenderer.__send__(:boolean, html_encode)) }
          end

          def with_link_extension(extension)
            change { Native.markdown_with_link_extension(self, Arguments.string(extension)) }
          end

          def with_indented_blocks_to_code_fences(indented_blocks_to_code_fences)
            fences = MarkdownRenderer.__send__(:boolean, indented_blocks_to_code_fences)
            change { Native.markdown_with_indented_blocks_to_code_fences(self, fences) }
          end

          def with_replace_pre_with_code_fences(indented_blocks_to_code_fences)
            fences = MarkdownRenderer.__send__(:boolean, indented_blocks_to_code_fences)
            change { Native.markdown_with_replace_pre_with_code_fences(self, fences) }
          end

          def with_theme(theme)
            raise TypeError, "wrong argument type #{theme.class} (expected #{MarkdownTheme})" unless theme.is_a?(MarkdownTheme)

            change { Native.markdown_with_theme(self, theme.name) }
          end

          def with_template(template, source)
            raise TypeError, "wrong argument type #{template.class} (expected #{MarkdownTemplate})" unless
              template.is_a?(MarkdownTemplate)

            change { Native.markdown_with_template(self, template.name, Arguments.string(source)) }
          end

          def config_page
            Native.markdown_config_page(self)
          end

          def config_page_collision
            Native.markdown_config_page_collision(self)
          end

          def render_spec
            Arguments.settle(Native.markdown_render_spec(self))
          end

          def render_index
            Arguments.settle(Native.markdown_render_index(self))
          end

          def render_cmd(cmd)
            Arguments.settle(Native.markdown_render_cmd(self, cmd))
          end

          def render_arg(arg)
            Arguments.settle(Native.markdown_render_arg(self, arg))
          end

          def render_flag(flag)
            Arguments.settle(Native.markdown_render_flag(self, flag))
          end

          def render_config
            Arguments.settle(Native.markdown_render_config(self))
          end

          private def change
            raise FrozenError.new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?

            yield
            self
          end

          private_class_method def self.boolean(value)
            raise TypeError, "wrong argument type #{value.class} (expected true or false)" unless [true, false].include?(value)

            value
          end
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
