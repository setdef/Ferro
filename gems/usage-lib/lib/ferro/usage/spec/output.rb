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
    # SPDX-SnippetComment: SpecOutput, Framing, Selector, and the effective outputs, usage-lib 7.4.1 src/spec/output.rs:79-660
    #++

    # One thing a command can write, as +output+ declares it: its name, media
    # type, framing, and the flag that selects it. Mirrors usage's
    # +SpecOutput+ (<tt>src/spec/output.rs:145-177</tt>).
    class SpecOutput
      include Model::Owned
      private_class_method :allocate

      ##
      # :singleton-method: default
      # usage's +Default+ for +SpecOutput+, a value of the caller's own
      # (plan 026, decision 3).

      ##
      # :singleton-method: new
      # :call-seq: new(name)
      #
      # usage's <tt>SpecOutput::new</tt> (<tt>src/spec/output.rs:184-189</tt>), a value
      # of the caller's own (plan 026, decision 3).

      ##
      # :method: default_output
      # Makes this the output a command writes when nothing selects
      # another, and answers it. Mirrors usage's builder method
      # <tt>SpecOutput::default_output</tt> (<tt>src/spec/output.rs:211-214</tt>),
      # which takes +self+ and answers it changed; a frozen output raises
      # +FrozenError+.

      ##
      # :attr_accessor: name
      # The token a user types for it, e.g. Its Rust field
      # <tt>SpecOutput::name</tt> (<tt>src/spec/output.rs:149</tt>), a String.

      ##
      # :attr_writer: media_type
      # The media type of the bytes, independent of their stream framing. Its
      # Rust field <tt>SpecOutput::media_type</tt>
      # (<tt>src/spec/output.rs:152</tt>), a String, or +nil+.

      ##
      # :method: media_type
      # :call-seq:
      #   media_type -> value
      #   media_type(media_type) -> self
      #
      # With no argument, the field +media_type+, as the writer above has it.
      # With one, usage's builder method <tt>SpecOutput::media_type</tt>
      # (<tt>src/spec/output.rs:196-199</tt>), which sets the field and answers
      # this object, changed. Rust tells the two apart by syntax; Ruby has
      # one name for both, so the number of arguments does (plan 026,
      # decision 5).

      ##
      # :attr_writer: framing
      # The wire format, which is what a consumer keys off. Its Rust field
      # <tt>SpecOutput::framing</tt> (<tt>src/spec/output.rs:155</tt>), a
      # #Framing.

      ##
      # :method: framing
      # :call-seq:
      #   framing -> value
      #   framing(framing) -> self
      #
      # With no argument, the field +framing+, as the writer above has it.
      # With one, usage's builder method <tt>SpecOutput::framing</tt>
      # (<tt>src/spec/output.rs:191-194</tt>), which sets the field and answers
      # this object, changed. Rust tells the two apart by syntax; Ruby has
      # one name for both, so the number of arguments does (plan 026,
      # decision 5).

      ##
      # :attr_writer: help
      # Its Rust field <tt>SpecOutput::help</tt>
      # (<tt>src/spec/output.rs:157</tt>), a String, or +nil+.

      ##
      # :method: help
      # :call-seq:
      #   help -> value
      #   help(help) -> self
      #
      # With no argument, the field +help+, as the writer above has it.
      # With one, usage's builder method <tt>SpecOutput::help</tt>
      # (<tt>src/spec/output.rs:201-204</tt>), which sets the field and answers
      # this object, changed. Rust tells the two apart by syntax; Ruby has
      # one name for both, so the number of arguments does (plan 026,
      # decision 5).

      ##
      # :attr_writer: schema
      # A JSON Schema for what is written, carried verbatim. Its Rust field
      # <tt>SpecOutput::schema</tt> (<tt>src/spec/output.rs:165</tt>), a
      # String, or +nil+.

      ##
      # :method: schema
      # :call-seq:
      #   schema -> value
      #   schema(schema) -> self
      #
      # With no argument, the field +schema+, as the writer above has it.
      # With one, usage's builder method <tt>SpecOutput::schema</tt>
      # (<tt>src/spec/output.rs:206-209</tt>), which sets the field and answers
      # this object, changed. Rust tells the two apart by syntax; Ruby has
      # one name for both, so the number of arguments does (plan 026,
      # decision 5).

      ##
      # :attr_accessor: default
      # What the command writes when nothing selects otherwise. Its Rust field
      # <tt>SpecOutput::default</tt> (<tt>src/spec/output.rs:168</tt>), +true+
      # or +false+.

      ##
      # :attr_accessor: hide
      # Declared in order to be taken away: a command that inherits a CLI-wide
      # output it cannot produce redeclares the name with +hide=#true+. Its
      # Rust field <tt>SpecOutput::hide</tt>
      # (<tt>src/spec/output.rs:173</tt>), +true+ or +false+.

      ##
      # :attr_accessor: select
      # A boolean flag whose presence picks this output, for the +--json+
      # spelling. Its Rust field <tt>SpecOutput::select</tt>
      # (<tt>src/spec/output.rs:176</tt>), a String, or +nil+.

      ##
      # :method: debug
      # usage's derived +Debug+ text, formatted by Rust. +inspect+ stays
      # Ruby's.

      # The words that pick this output on +cmd+'s command line, as a
      # Selector::Value or Selector::Present, or +nil+ when no flag selects
      # it. Mirrors <tt>SpecOutput::select_argv</tt> (<tt>src/spec/output.rs:220-224</tt>).
      #
      # [cmd] SpecCommand.
      def select_argv(cmd)
        Native.output_select_argv(self, cmd)
      end
    end

    # How an output's records are framed: Text, the default, Json, or Jsonl.
    # Mirrors usage's +Framing+ (<tt>src/spec/output.rs:79-116</tt>).
    class Framing
      extend Model::FieldlessEnum
      include Model::Variant
      include Model::Ordered

      variants :Text, :Json, :Jsonl

      # The default, Text. Mirrors the derived +Default+.
      def self.default
        _ = native_default
      end

      # The variant whose word is +text+, or Error::EnumParseError. Mirrors its
      # +FromStr+.
      #
      # [text] String.
      def self.from_str(text)
        _ = native_from_str(text)
      end

      # The variant's word. Mirrors its +Display+.
      def to_s
        native(:to_s)
      end

      # The variant's word. Mirrors <tt>Framing::as_str</tt>.
      def as_str
        native(:as_str)
      end

      # Whether records stream one at a time, as Jsonl's do. Mirrors
      # <tt>Framing::is_streaming</tt> (<tt>src/spec/output.rs:107-112</tt>).
      def is_streaming
        native_bool(:is_streaming)
      end
    end

    # The words that select an output: a flag and a value, or a flag alone.
    # Mirrors usage's +Selector+ (<tt>src/spec/output.rs:118-143</tt>), whose
    # two struct variants are these two classes.
    module Selector
      # A flag and the value that picks the output: <tt>--format json</tt>.
      # Its +flag+ is what Rust's <tt>Selector::flag</tt> answers.
      class Value < Data.define(:flag, :value)
        include Selector
      end

      # A flag whose presence picks the output. Its +flag+ is what Rust's
      # <tt>Selector::flag</tt> answers.
      class Present < Data.define(:flag)
        include Selector
      end

      # The words to append to a command line, as an Array of Strings.
      # Mirrors <tt>Selector::argv</tt>.
      def argv
        Native.selector_argv(native_parts)
      end

      # usage's derived +Debug+ text, formatted by Rust.
      def debug
        Native.selector_debug(native_parts)
      end

      # The members, for the native layer.
      private def native_parts
        (_ = self).deconstruct.map { |part| Arguments.string(part) }
      end
    end

    # The outputs in force for the command +path+ ends at, under +spec+.
    # Mirrors <tt>usage::effective_outputs</tt> (<tt>src/spec/output.rs:360-393</tt>).
    #
    # [spec] Spec.
    # [path] Array of SpecCommand.
    def self.effective_outputs(spec, path)
      Native.effective(:outputs, spec, Array(path))
    end

    # The flag that selects an output for the command +path+ ends at, or
    # +nil+. Mirrors <tt>usage::effective_select</tt> (<tt>src/spec/output.rs:395-410</tt>).
    #
    # [spec] Spec.
    # [path] Array of SpecCommand.
    def self.effective_select(spec, path)
      Native.effective(:select, spec, Array(path))
    end

    class Spec
      # Rust's module <tt>usage::spec::output</tt>.
      module Output
        # The same class as Ferro::Usage::SpecOutput.
        SpecOutput = Usage::SpecOutput

        # The same class as Ferro::Usage::Framing.
        Framing = Usage::Framing

        # The same class as Ferro::Usage::Selector.
        Selector = Usage::Selector

        # Whether +spec+ or any command of +path+ declares an output. Mirrors
        # <tt>usage::spec::output::has_outputs</tt> (<tt>src/spec/output.rs:656-660</tt>).
        #
        # [spec] Spec.
        # [path] Array of SpecCommand.
        def self.has_outputs(spec, path)
          Native.effective(:has_outputs, spec, Array(path))
        end

        # The same as Ferro::Usage.effective_outputs.
        def self.effective_outputs(spec, path)
          Usage.effective_outputs(spec, path)
        end

        # The same as Ferro::Usage.effective_outputs, as Rust's
        # <tt>effective_outputs_ref</tt>.
        def self.effective_outputs_ref(spec, path)
          Usage.effective_outputs(spec, path)
        end

        # The same as Ferro::Usage.effective_select.
        def self.effective_select(spec, path)
          Usage.effective_select(spec, path)
        end

        # The same as Ferro::Usage.effective_select, as Rust's
        # <tt>effective_select_ref</tt>.
        def self.effective_select_ref(spec, path)
          Usage.effective_select(spec, path)
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
