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
      # A spec's reference, in Markdown: Rust's module
      # <tt>usage::docs::markdown</tt>, which the usage CLI's
      # <tt>usage generate markdown</tt> runs.
      #
      # === Example
      #
      #   spec = Ferro::Usage::Spec.parse_file("mycli.usage.kdl")
      #   renderer = Ferro::Usage::Docs::Markdown::MarkdownRenderer.new(spec).with_multi(true)
      #   File.write("index.md", renderer.render_index)
      #   spec.cmd.subcommands.each_value { |cmd| File.write("#{cmd.name}.md", renderer.render_cmd(cmd)) }
      module Markdown
        # One of the templates a MarkdownRenderer renders with: Spec, a
        # single-file document of the root and every subcommand; Index, the
        # landing page of multi-file mode; Command, a command and its
        # arguments, flags, outputs, exits, and examples; Argument and
        # Flag, the details beneath one argument or flag; and Config, the
        # configuration reference. MarkdownRenderer#with_template replaces
        # one. Mirrors usage's +MarkdownTemplate+
        # (<tt>src/docs/markdown/renderer.rs:8-28</tt>).
        class MarkdownTemplate
          extend Model::FieldlessEnum
          include Model::Variant

          variants :Spec, :Index, :Command, :Argument, :Flag, :Config

          # usage's derived +Debug+ text for the variant: its name.
          def debug
            Native.markdown_template_debug(name)
          end
        end

        # The built-in presentation of a MarkdownRenderer's pages: Compact,
        # the default, dense grouped lists for scanning a large reference,
        # or Detailed, which gives every argument and flag its own heading.
        # Mirrors usage's +MarkdownTheme+ (<tt>src/docs/markdown/renderer.rs:30-38</tt>).
        class MarkdownTheme
          extend Model::FieldlessEnum
          include Model::Variant

          variants :Compact, :Detailed

          # The default theme, Compact. Mirrors the derived +Default+.
          def self.default
            _ = const_get(Native.markdown_theme_default, false)
          end

          # usage's derived +Debug+ text for the variant: its name.
          def debug
            Native.markdown_theme_debug(name)
          end
        end

        # Renders a spec's reference in Markdown, as one page or a page
        # per command.
        #
        # Build one with MarkdownRenderer.new, set its options with the
        # +with_+ methods, and render: the whole spec with #render_spec, or
        # in multi-file mode (#with_multi) the landing page with
        # #render_index and each command's page with #render_cmd. Each
        # +with_+ method changes the renderer and answers it, as Rust's
        # takes the renderer and answers the changed one, so a chain reads
        # as Rust's; an option set after a render applies to the next one.
        # Rendering does not use the renderer up. A frozen renderer renders
        # and refuses the +with_+ methods with +FrozenError+.
        #
        # The renderer holds a copy of the spec it was given, as Rust's
        # takes the spec by value: a later change to that spec does not
        # reach its pages. +dup+ and +clone+ copy it, as usage's +Clone+
        # does.
        #
        # Templates are Tera templates. A template a caller gives through
        # #with_template that passes something other than a String to
        # usage's +escape_md+, +escape_md_indented+, or +repeat+ filter, such
        # as <tt>{{ spec.cmd | escape_md }}</tt>, makes usage panic, which
        # raises Ferro::Usage::Error, as every caught panic does (usage-lib
        # 7.4.1, <tt>src/docs/markdown/renderer.rs:319</tt> and <tt>:330</tt>,
        # <tt>src/docs/markdown/tera.rs:21</tt>).
        #
        # A spec's own +source_code_link_template+ is a Tera template too,
        # which usage renders with the pages, so a spec that asks for more
        # than memory holds, as <tt>repeat(count=1000000000000)</tt> does,
        # ends the process, as Rust's allocation failure does, and one that
        # loops for long keeps the global VM lock until it is done. Render
        # the pages of a spec only from a source you trust.
        #
        # Mirrors usage's +MarkdownRenderer+ (<tt>src/docs/markdown/renderer.rs:114-403</tt>).
        #
        # === Example
        #
        #   page = Ferro::Usage::Docs::Markdown::MarkdownRenderer.new(spec)
        #     .with_theme(Ferro::Usage::Docs::Markdown::MarkdownTheme::Detailed)
        #     .render_spec
        class MarkdownRenderer
          include Model::Owned
          private_class_method :allocate

          # A renderer of +spec+, at header level 1, single-file, with no
          # URL prefix, links ending in <tt>.md</tt>, HTML encoding on,
          # indented blocks left indented, the Compact theme, and the
          # built-in templates. Mirrors <tt>MarkdownRenderer::new</tt>
          # (<tt>src/docs/markdown/renderer.rs:143-156</tt>).
          #
          # [spec] Spec.
          def self.new(spec)
            Native.markdown_new(spec)
          end

          # usage's derived +Debug+ text, formatted by Rust. +inspect+
          # stays Ruby's.
          def debug
            Native.markdown_debug(self)
          end

          # Starts headings at level +header_level+, 1 by default. usage
          # writes a heading as that many +#+ characters, so a level too
          # large for the memory there is ends the process when the page is
          # rendered: Rust aborts where Ruby would raise +NoMemoryError+.
          # Mirrors <tt>MarkdownRenderer::with_header_level</tt>.
          #
          # [header_level] Integer, not below zero.
          def with_header_level(header_level)
            change { Native.markdown_with_header_level(self, header_level) }
          end

          # Renders for multi-file mode, a page per command linked from an
          # index, when +index+ is +true+. Mirrors
          # <tt>MarkdownRenderer::with_multi</tt>.
          #
          # [index] +true+ or +false+.
          def with_multi(index)
            change { Native.markdown_with_multi(self, MarkdownRenderer.__send__(:boolean, index)) }
          end

          # Puts +url_prefix+ before every page link. Mirrors
          # <tt>MarkdownRenderer::with_url_prefix</tt>.
          #
          # [url_prefix] String.
          def with_url_prefix(url_prefix)
            change { Native.markdown_with_url_prefix(self, Arguments.string(url_prefix)) }
          end

          # Whether help text has its <tt><</tt> written as <tt>&lt;</tt>
          # outside code, +true+ by default. Mirrors
          # <tt>MarkdownRenderer::with_html_encode</tt>.
          #
          # [html_encode] +true+ or +false+.
          def with_html_encode(html_encode)
            change { Native.markdown_with_html_encode(self, MarkdownRenderer.__send__(:boolean, html_encode)) }
          end

          # Ends page links with +extension+, the dot included:
          # <tt>.md</tt> by default, <tt>.html</tt> for a rendered site, or
          # <tt>""</tt> for links with none. The names of the pages a caller
          # writes are the caller's. Mirrors
          # <tt>MarkdownRenderer::with_link_extension</tt>
          # (<tt>src/docs/markdown/renderer.rs:230-235</tt>).
          #
          # [extension] String.
          def with_link_extension(extension)
            change { Native.markdown_with_link_extension(self, Arguments.string(extension)) }
          end

          # Turns four-space indented blocks in help text into fenced code
          # blocks when +true+. Mirrors
          # <tt>MarkdownRenderer::with_indented_blocks_to_code_fences</tt>
          # (<tt>src/docs/markdown/renderer.rs:237-240</tt>).
          #
          # [indented_blocks_to_code_fences] +true+ or +false+.
          def with_indented_blocks_to_code_fences(indented_blocks_to_code_fences)
            fences = MarkdownRenderer.__send__(:boolean, indented_blocks_to_code_fences)
            change { Native.markdown_with_indented_blocks_to_code_fences(self, fences) }
          end

          # The former name of #with_indented_blocks_to_code_fences, which
          # usage keeps public so existing callers keep working; prefer
          # that one. Mirrors
          # <tt>MarkdownRenderer::with_replace_pre_with_code_fences</tt>
          # (<tt>src/docs/markdown/renderer.rs:242-250</tt>).
          #
          # [indented_blocks_to_code_fences] +true+ or +false+.
          def with_replace_pre_with_code_fences(indented_blocks_to_code_fences)
            fences = MarkdownRenderer.__send__(:boolean, indented_blocks_to_code_fences)
            change { Native.markdown_with_replace_pre_with_code_fences(self, fences) }
          end

          # Renders with +theme+. Mirrors <tt>MarkdownRenderer::with_theme</tt>.
          #
          # [theme] MarkdownTheme.
          def with_theme(theme)
            raise TypeError, "wrong argument type #{theme.class} (expected #{MarkdownTheme})" unless theme.is_a?(MarkdownTheme)

            change { Native.markdown_with_theme(self, theme.name) }
          end

          # Replaces the built-in +template+ with +source+, a Tera
          # template; the others stay, and +source+ may include them, as
          # <tt>{% include "cmd_template.md.tera" %}</tt>. Replacing one
          # again keeps the last +source+. A template that does not parse
          # raises its Error::UsageErr::TeraError when the renderer
          # renders. Mirrors <tt>MarkdownRenderer::with_template</tt>
          # (<tt>src/docs/markdown/renderer.rs:257-276</tt>).
          #
          # [template] MarkdownTemplate.
          # [source] String.
          def with_template(template, source)
            raise TypeError, "wrong argument type #{template.class} (expected #{MarkdownTemplate})" unless
              template.is_a?(MarkdownTemplate)

            change { Native.markdown_with_template(self, template.name, Arguments.string(source)) }
          end

          # The file name multi-file mode gives the configuration page,
          # always <tt>configuration.md</tt>. Mirrors
          # <tt>MarkdownRenderer::config_page</tt>
          # (<tt>src/docs/markdown/renderer.rs:184-198</tt>).
          def config_page
            Native.markdown_config_page(self)
          end

          # The name of a visible top-level command whose own page would be
          # written to #config_page, or +nil+. Mirrors
          # <tt>MarkdownRenderer::config_page_collision</tt>
          # (<tt>src/docs/markdown/renderer.rs:200-212</tt>).
          def config_page_collision
            Native.markdown_config_page_collision(self)
          end

          # The whole spec, one page: the root command, each visible
          # subcommand, and the configuration. Raises
          # Error::UsageErr::TeraError for a template that fails. Mirrors
          # <tt>MarkdownRenderer::render_spec</tt> (<tt>src/docs/markdown/spec.rs:13-22</tt>).
          def render_spec
            Arguments.settle(Native.markdown_render_spec(self))
          end

          # Multi-file mode's landing page, linking each command's page and
          # the configuration page. Mirrors
          # <tt>MarkdownRenderer::render_index</tt> (<tt>src/docs/markdown/spec.rs:24-41</tt>).
          def render_index
            Arguments.settle(Native.markdown_render_index(self))
          end

          # The page of +cmd+, a command of the spec. Mirrors
          # <tt>MarkdownRenderer::render_cmd</tt> (<tt>src/docs/markdown/cmd.rs:6-28</tt>).
          #
          # [cmd] SpecCommand.
          def render_cmd(cmd)
            Arguments.settle(Native.markdown_render_cmd(self, cmd))
          end

          # The entry of +arg+, an argument. Mirrors
          # <tt>MarkdownRenderer::render_arg</tt> (<tt>src/docs/markdown/arg.rs:6-10</tt>).
          #
          # [arg] SpecArg.
          def render_arg(arg)
            Arguments.settle(Native.markdown_render_arg(self, arg))
          end

          # The entry of +flag+, a flag. Mirrors
          # <tt>MarkdownRenderer::render_flag</tt> (<tt>src/docs/markdown/flag.rs:6-10</tt>).
          #
          # [flag] SpecFlag.
          def render_flag(flag)
            Arguments.settle(Native.markdown_render_flag(self, flag))
          end

          # The configuration reference, or <tt>""</tt> for a spec with no
          # +config+. Mirrors <tt>MarkdownRenderer::render_config</tt>
          # (<tt>src/docs/markdown/config.rs:4-18</tt>).
          def render_config
            Arguments.settle(Native.markdown_render_config(self))
          end

          # Runs +block+, which changes the renderer, unless it is frozen,
          # and answers the renderer.
          private def change
            raise FrozenError.new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?

            yield
            self
          end

          # +value+, which must be +true+ or +false+.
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
