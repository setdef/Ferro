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

    # What the macros of usage-lib 7.4.1 share (plan 026, decision 10).
    # Private to the gem.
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

      # +builder+ with each of +attributes+ set by the builder method of its
      # name, in the order given, as the macros' <tt>__spec_*_attr!</tt>
      # helpers do. Raises +ArgumentError+, in Ruby's words, for a key the
      # macro has no arm for, which Rust refuses at compile time.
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

    # A flag built as usage's <tt>spec_flag!</tt> builds one, answering the
    # SpecFlag its builder calls build. Mirrors the macro
    # (<tt>src/macros.rs:23-125</tt>): a Rust macro takes its flags as
    # literals, so Ruby takes them as Strings, and the macro's <tt>=>
    # "<arg>"</tt> is the +arg+ keyword.
    #
    # Give the long flag, <tt>"--verbose"</tt>, or the short flag and then
    # the long, <tt>"-v", "--verbose"</tt>. The macro keeps the second
    # character of the short spelling, and drops the first two bytes of the
    # long one, whatever they are. A short spelling of one character, a long
    # one shorter than two bytes, and a long one cut inside a character
    # panic in usage, and raise Error as any panic inside usage does.
    #
    # +arg+ is the text of the argument the flag takes, as
    # SpecArg.from_str reads it, which the macro reads with +parse+ and
    # +expect+: Rust panics on a text that does not parse, and Ruby raises
    # the Error::UsageErr that parse returns, as a +Result+ does. The other
    # keywords are the macro's own, each set by the builder method of its
    # name, SpecFlagBuilder#help and the rest: +help+, +help_long+, +var+,
    # +var_min+, +var_max+, +required+, +global+, +hide+, +count+, and
    # +env+. Any other keyword raises +ArgumentError+, as the macro refuses
    # it at compile time.
    #
    # === Example
    #
    #   Ferro::Usage.spec_flag("-v", "--verbose")
    #   Ferro::Usage.spec_flag("-f", "--force", help: "Force operation")
    #   Ferro::Usage.spec_flag("--output", arg: "<file>", help: "Output file")
    #
    # [spellings] One or two Strings: the long flag, or the short and the long.
    # [arg] String or +nil+.
    def self.spec_flag(*spellings, arg: nil, **attributes)
      Macros.check_spellings(spellings)
      builder = SpecFlagBuilder.new
      builder = builder.short(Native.macro_short(Arguments.string(spellings.fetch(0)))) if spellings.size == 2
      builder = builder.long(Native.macro_long(Arguments.string(spellings.fetch(-1))))
      builder = builder.arg(SpecArg.from_str(arg)) if arg
      Macros.apply(builder, attributes, Macros::FLAG_KEYS).build
    end

    # An argument built as usage's <tt>spec_arg!</tt> builds one, answering
    # the SpecArg its builder calls build. Mirrors the macro
    # (<tt>src/macros.rs:163-203</tt>). The keywords are the macro's, each
    # set by the builder method of its name, SpecArgBuilder#help and the
    # rest: +help+, +help_long+, +var+, +var_min+, +var_max+, +required+,
    # +hide+, and +env+. Any other keyword raises +ArgumentError+, as the
    # macro refuses it at compile time.
    #
    # === Example
    #
    #   Ferro::Usage.spec_arg("file", required: true)
    #   Ferro::Usage.spec_arg("files", var: true, var_min: 1, help: "Input files")
    #
    # [name] String.
    def self.spec_arg(name, **attributes)
      Macros.apply(SpecArgBuilder.new.name(name), attributes, Macros::ARG_KEYS).build
    end

    # A command built as usage's <tt>spec_cmd!</tt> builds one, answering
    # the SpecCommand its builder calls build. Mirrors the macro
    # (<tt>src/macros.rs:235-275</tt>). The keywords are the macro's, each
    # set by the builder method of its name, SpecCommandBuilder#help and
    # the rest: +help+, +help_long+, +hide+, +subcommand_required+,
    # +subcommand_help_heading+, +subcommand_value_name+,
    # +external_subcommand+, +aliases+, and +hidden_aliases+. Any other
    # keyword raises +ArgumentError+, as the macro refuses it at compile
    # time.
    #
    # === Example
    #
    #   Ferro::Usage.spec_cmd("install", help: "Install packages", aliases: %w[i add])
    #
    # [name] String.
    def self.spec_cmd(name, **attributes)
      Macros.apply(SpecCommandBuilder.new.name(name), attributes, Macros::COMMAND_KEYS).build
    end

    # The Strings of +values+, as usage's <tt>defaults!</tt> makes a
    # <tt>Vec<String></tt> from expressions with +to_string+ (Rust's
    # +Display+, which Ruby spells +to_s+). Mirrors the macro
    # (<tt>src/macros.rs:310-325</tt>).
    #
    # === Example
    #
    #   Ferro::Usage.defaults("a", 1) # => ["a", "1"]
    def self.defaults(*values)
      values.map { |value| Arguments.string(value.to_s) }
    end

    # The characters of +chars+, as usage's <tt>shorts!</tt> makes a
    # <tt>Vec<char></tt> for short flags. A +char+ is a String of one
    # character, so any other String raises +TypeError+, as usage's
    # builders refuse it. Mirrors the macro (<tt>src/macros.rs:327-342</tt>).
    #
    # === Example
    #
    #   Ferro::Usage.shorts("v", "V", "d") # => ["v", "V", "d"]
    def self.shorts(*chars)
      chars.map { |char| Arguments.char(char) }
    end

    # The names of +names+, as usage's <tt>longs!</tt> makes a
    # <tt>Vec<String></tt> for long flags, from string literals: each
    # must be a String. Mirrors the macro (<tt>src/macros.rs:344-359</tt>).
    #
    # === Example
    #
    #   Ferro::Usage.longs("verbose", "debug") # => ["verbose", "debug"]
    def self.longs(*names)
      names.map { |name| Arguments.string(name) }
    end

    # The names of +names+, as usage's <tt>aliases!</tt> makes a
    # <tt>Vec<String></tt> for command aliases, from string literals: each
    # must be a String. Mirrors the macro (<tt>src/macros.rs:361-376</tt>).
    #
    # === Example
    #
    #   Ferro::Usage.aliases("i", "inst", "add") # => ["i", "inst", "add"]
    def self.aliases(*names)
      names.map { |name| Arguments.string(name) }
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
