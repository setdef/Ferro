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
    # SPDX-SnippetComment: usage-lib 7.4.1's macros, src/macros.rs:23-376,
    #   their doc comments
    #++

    # What the macros of usage-lib 7.4.1 share. Private to the gem.
    module Macros # :nodoc:
      # The keys <tt>spec_flag!</tt> accepts after its <tt>;</tt>
      # (<tt>src/macros.rs:130-161</tt>).
      FLAG_KEYS = %i[help help_long var var_min var_max required global hide count env].freeze

      # The keys <tt>spec_arg!</tt> accepts (<tt>src/macros.rs:208-233</tt>).
      ARG_KEYS = %i[help help_long var var_min var_max required hide env].freeze

      # The keys <tt>spec_cmd!</tt> accepts (<tt>src/macros.rs:280-308</tt>).
      COMMAND_KEYS = %i[
        help
        help_long
        hide
        subcommand_required
        subcommand_help_heading
        subcommand_value_name
        external_subcommand
        aliases
        hidden_aliases
      ].freeze

      # +builder+ with each of +attributes+ set by the builder method that
      # has its key's name, in the order given, as the macros'
      # <tt>__spec_*_attr!</tt> helpers do. Raises +ArgumentError+, in
      # Ruby's words, for a key the macro has no arm for, which rustc
      # rejects at compile time.
      def self.apply(builder, attributes, keys)
        unknown = attributes.keys - keys
        unless unknown.empty?
          raise ArgumentError, "unknown keyword#{'s' if unknown.size > 1}: #{unknown.map(&:inspect).join(', ')}"
        end

        attributes.reduce(builder) { |built, (key, value)| built.public_send(key, value) }
      end

      # Raises +ArgumentError+, in Ruby's words, unless +spellings+ holds one
      # or two, as a macro takes literals of either shape.
      def self.check_spellings(spellings)
        return if spellings.size.between?(1, 2)

        raise ArgumentError, "wrong number of arguments (given #{spellings.size}, expected 1..2)"
      end
    end

    private_constant :Macros

    # Builds a SpecFlag as usage's <tt>spec_flag!</tt> does, and answers it.
    # Mirrors the macro (<tt>src/macros.rs:23-125</tt>), which takes its
    # flags as string literals and its settings as <tt>key = value</tt>
    # pairs. Ruby takes the flags as Strings and the settings as keywords.
    #
    # Give the long flag, or the short flag and then the long flag. The
    # short flag's second character becomes the flag's short name, and the
    # long flag without its first two bytes becomes its long name, whatever
    # the two bytes are: <tt>"-v"</tt> gives +v+, <tt>"-xyz"</tt> gives
    # +x+, <tt>"--verbose"</tt> gives +verbose+, and <tt>"---verbose"</tt>
    # gives <tt>-verbose</tt>. A short flag of one character, a long flag
    # shorter than two bytes, and a long flag whose second byte is inside a
    # character (<tt>"-é"</tt>) make the macro panic, so the call raises
    # +ArgumentError+ with the text of the panic, before the expression runs:
    # <tt>short flag must be -X format</tt> for the short flag <tt>"-"</tt>, <tt>start byte
    # index 2 is out of bounds for string of length 1</tt> for the long flag
    # <tt>"-"</tt>, and <tt>start byte index 2 is not a char boundary; it is
    # inside 'é' (bytes 1..3 of string)</tt> for <tt>"-é"</tt>.
    #
    # The macro's <tt>=> "<arg>"</tt> is the +arg+ keyword: the text of the
    # argument the flag takes, which SpecArg.from_str reads. Where Rust
    # panics on text that does not parse, Ruby raises the
    # Error::UsageErr that the parse returns, as the translation of a
    # +Result+ does. Without +arg+, or with +arg+ +nil+, the flag takes no
    # argument.
    #
    # The other keywords are the macro's. Each is set by the SpecFlagBuilder
    # method that has its name: +help+, +help_long+, +var+, +var_min+,
    # +var_max+, +required+, +global+, +hide+, +count+, and +env+. Any other
    # keyword raises +ArgumentError+ (<tt>unknown keyword: :aliases</tt>),
    # where Rust rejects it at compile time. A value of the wrong type
    # raises the +TypeError+ that the builder method raises.
    #
    # === A flag with a short and a long name
    #
    #   flag = Ferro::Usage.spec_flag("-f", "--force", help: "Force operation")
    #   flag.short # => ["f"]
    #   flag.long  # => ["force"]
    #
    # === A flag with only a long name
    #
    #   Ferro::Usage.spec_flag("--all").short # => []
    #
    # === A flag that takes an argument
    #
    #   flag = Ferro::Usage.spec_flag("--output", arg: "<file>", help: "Output file")
    #   flag.arg.name # => "file"
    #
    #   # Wrong: Ruby reads this as a keyword named "--output", so no flag is
    #   # given and the call raises ArgumentError.
    #   Ferro::Usage.spec_flag("--output" => "<file>")
    #
    # === A flag that repeats
    #
    #   flag = Ferro::Usage.spec_flag("--file", var: true, var_min: 1, var_max: 10)
    #   [flag.var, flag.var_min, flag.var_max] # => [true, 1, 10]
    #
    # [spellings] One or two Strings: the long flag, or the short flag and the long flag.
    # [arg] String or +nil+.
    # [attributes] Keywords: +help+, +help_long+, +var+, +var_min+, +var_max+, +required+, +global+, +hide+, +count+, +env+.
    def self.spec_flag(*spellings, arg: nil, **attributes)
      Macros.check_spellings(spellings)
      builder = SpecFlagBuilder.new
      builder = builder.short(Native.macro_short(Arguments.string(spellings.fetch(0)))) if spellings.size == 2
      builder = builder.long(Native.macro_long(Arguments.string(spellings.fetch(-1))))
      builder = builder.arg(SpecArg.from_str(arg)) if arg
      Macros.apply(builder, attributes, Macros::FLAG_KEYS).build
    end

    # Builds a SpecArg as usage's <tt>spec_arg!</tt> does, and answers it.
    # Mirrors the macro (<tt>src/macros.rs:163-203</tt>), which takes the
    # name as a string literal and the settings as <tt>key = value</tt>
    # pairs. Ruby takes the name as a String and the settings as keywords.
    #
    # Each keyword is set by the SpecArgBuilder method that has its name:
    # +help+, +help_long+, +var+, +var_min+, +var_max+, +required+, +hide+,
    # and +env+. Any other keyword raises +ArgumentError+ (<tt>unknown
    # keyword: :global</tt>), where Rust rejects it at compile time. A value
    # of the wrong type raises the +TypeError+ that the builder method
    # raises.
    #
    # === An argument that is required
    #
    #   arg = Ferro::Usage.spec_arg("file", required: true)
    #   [arg.name, arg.required] # => ["file", true]
    #
    # === An argument that takes several values
    #
    #   arg = Ferro::Usage.spec_arg("files", var: true, var_min: 1, help: "Input files")
    #   [arg.var, arg.var_min] # => [true, 1]
    #
    # [name] String.
    # [attributes] Keywords: +help+, +help_long+, +var+, +var_min+, +var_max+, +required+, +hide+, +env+.
    def self.spec_arg(name, **attributes)
      Macros.apply(SpecArgBuilder.new.name(name), attributes, Macros::ARG_KEYS).build
    end

    # Builds a SpecCommand as usage's <tt>spec_cmd!</tt> does, and answers
    # it. Mirrors the macro (<tt>src/macros.rs:235-275</tt>), which takes
    # the name as a string literal and the settings as <tt>key = value</tt>
    # pairs. Ruby takes the name as a String and the settings as keywords.
    #
    # Each keyword is set by the SpecCommandBuilder method that has its
    # name: +help+, +help_long+, +hide+, +subcommand_required+,
    # +subcommand_help_heading+, +subcommand_value_name+,
    # +external_subcommand+, +aliases+, and +hidden_aliases+. Any other
    # keyword raises +ArgumentError+ (<tt>unknown keyword: :var</tt>), where
    # Rust rejects it at compile time. A value of the wrong type raises the
    # +TypeError+ that the builder method raises, as <tt>aliases: "i"</tt>
    # does, since +aliases+ takes an Array.
    #
    # === A command with aliases
    #
    #   cmd = Ferro::Usage.spec_cmd("install", help: "Install packages", aliases: %w[i add])
    #   [cmd.name, cmd.aliases] # => ["install", ["i", "add"]]
    #
    # [name] String.
    # [attributes] Keywords: +help+, +help_long+, +hide+, +subcommand_required+, +subcommand_help_heading+, +subcommand_value_name+, +external_subcommand+, +aliases+, +hidden_aliases+.
    def self.spec_cmd(name, **attributes)
      Macros.apply(SpecCommandBuilder.new.name(name), attributes, Macros::COMMAND_KEYS).build
    end

    # Answers +values+ as an Array of Strings, as usage's <tt>defaults!</tt>
    # makes a <tt>Vec<String></tt> with +to_string+ on each expression.
    # Mirrors the macro (<tt>src/macros.rs:310-325</tt>). Rust's +to_string+
    # is Ruby's +to_s+, so a value that is not a String becomes its +to_s+:
    # +1+ becomes <tt>"1"</tt> and +nil+ becomes <tt>""</tt>. With no values
    # the Array is empty. The Array is new each time, and yours to change.
    #
    # === Default values for a flag
    #
    #   Ferro::Usage.defaults("a", 1) # => ["a", "1"]
    #   Ferro::Usage.defaults         # => []
    def self.defaults(*values)
      values.map { |value| Arguments.string(value.to_s) }
    end

    # Answers +chars+ as an Array of one-character Strings, as usage's
    # <tt>shorts!</tt> makes a <tt>Vec<char></tt> for short flags. Mirrors
    # the macro (<tt>src/macros.rs:327-342</tt>). A Rust +char+ is a single
    # character, so a String of any other length, the empty String included,
    # raises +TypeError+ (<tt>"ab" is not one character, as a char is</tt>).
    # With no characters the Array is empty. The Array is new each time, and
    # yours to change.
    #
    # === Short names for a flag
    #
    #   Ferro::Usage.shorts("v", "V", "d") # => ["v", "V", "d"]
    def self.shorts(*chars)
      chars.map { |char| Arguments.char(char) }
    end

    # Answers +names+ as an Array of Strings, as usage's <tt>longs!</tt>
    # makes a <tt>Vec<String></tt> for long flags from string literals.
    # Mirrors the macro (<tt>src/macros.rs:344-359</tt>). A value that is
    # not a String raises +TypeError+, since a literal is a String. With no
    # names the Array is empty. The Array is new each time, and yours to
    # change.
    #
    # === Long names for a flag
    #
    #   Ferro::Usage.longs("verbose", "debug") # => ["verbose", "debug"]
    def self.longs(*names)
      names.map { |name| Arguments.string(name) }
    end

    # Answers +names+ as an Array of Strings, as usage's <tt>aliases!</tt>
    # makes a <tt>Vec<String></tt> for command aliases from string
    # literals. Mirrors the macro (<tt>src/macros.rs:361-376</tt>). A value
    # that is not a String raises +TypeError+, since a literal is a String.
    # With no names the Array is empty. The Array is new each time, and
    # yours to change.
    #
    # === Aliases for a command
    #
    #   Ferro::Usage.aliases("i", "inst", "add") # => ["i", "inst", "add"]
    def self.aliases(*names)
      names.map { |name| Arguments.string(name) }
    end

    #--
    # SPDX-SnippetEnd
    #++

    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: usage-lib 7.4.1's bail_parse! macro,
    #   src/error.rs:248-262
    #++

    # Raises what +context+ builds for a parse error, as usage's
    # <tt>bail_parse!</tt> returns it as an +Err+. Mirrors the macro
    # (<tt>src/error.rs:248-262</tt>), which makes a SourceSpan from the
    # offset and length of +span+, formats its message, and returns
    # <tt>Err($ctx.build_err(msg, span))</tt>. Rust's early return is Ruby's
    # +raise+, as the translation of a +Result+ has it, and the macro's
    # format string and arguments are Ruby's own String, built by the
    # caller, as for Miette.bail.
    #
    # The macro takes any expression for +context+ that has a +build_err+
    # method of this shape, and any +span+ that has +offset+ and +len+
    # methods. Ruby takes any object that answers them, a
    # Miette::SourceSpan among them. +build_err+ is called with the
    # message and a Miette::SourceSpan, and the call raises what it
    # answers: an exception, such as Error::UsageErr::InvalidInput, as
    # usage's own parsing context builds one. Raising an answer that is not
    # an exception raises +TypeError+, as +raise+ does.
    #
    # === Example
    #
    #   class Context
    #     def build_err(message, span)
    #       Ferro::Usage::Error::UsageErr::InvalidInput.new(
    #         message, span, Ferro::Usage::Miette::NamedSource.new("my.kdl", "text")
    #       )
    #     end
    #   end
    #
    #   begin
    #     Ferro::Usage.bail_parse(Context.new, Ferro::Usage::Miette::SourceSpan.from([0, 4]), "bad")
    #   rescue Ferro::Usage::Error::UsageErr::InvalidInput => e
    #     e.to_a.first # => "bad"
    #   end
    #
    # [context] Object that answers +build_err+.
    # [span] Object that answers +offset+ and +len+, Integers.
    # [message] String.
    def self.bail_parse(context, span, message)
      source_span = Miette::SourceSpan.from([span.offset, span.len])

      raise context.build_err(Arguments.string(message), source_span)
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
