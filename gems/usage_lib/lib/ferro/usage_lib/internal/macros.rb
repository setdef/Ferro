# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module UsageLib
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: usage-lib 7.4.1's macros, src/macros.rs:23-376,
    #   their doc comments
    #++

    module Macros # :nodoc:
      FLAG_KEYS = %i[help help_long var var_min var_max required global hide count env].freeze

      ARG_KEYS = %i[help help_long var var_min var_max required hide env].freeze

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

      def self.apply(builder, attributes, keys)
        unknown = attributes.keys - keys
        unless unknown.empty?
          raise ArgumentError, "unknown keyword#{'s' if unknown.size > 1}: #{unknown.map(&:inspect).join(', ')}"
        end

        attributes.reduce(builder) { |built, (key, value)| built.public_send(key, value) }
      end

      def self.check_spellings(spellings)
        return if spellings.size.between?(1, 2)

        raise ArgumentError, "wrong number of arguments (given #{spellings.size}, expected 1..2)"
      end
    end

    private_constant :Macros

    def self.spec_flag(*spellings, arg: nil, **attributes)
      Macros.check_spellings(spellings)
      builder = SpecFlagBuilder.new
      builder = builder.short(Native.macro_short(Arguments.string(spellings.fetch(0)))) if spellings.size == 2
      builder = builder.long(Native.macro_long(Arguments.string(spellings.fetch(-1))))
      builder = builder.arg(SpecArg.from_str(arg)) if arg
      Macros.apply(builder, attributes, Macros::FLAG_KEYS).build
    end

    def self.spec_arg(name, **attributes)
      Macros.apply(SpecArgBuilder.new.name(name), attributes, Macros::ARG_KEYS).build
    end

    def self.spec_cmd(name, **attributes)
      Macros.apply(SpecCommandBuilder.new.name(name), attributes, Macros::COMMAND_KEYS).build
    end

    def self.defaults(*values)
      values.map { |value| Arguments.string(value.to_s) }
    end

    def self.shorts(*chars)
      chars.map { |char| Arguments.char(char) }
    end

    def self.longs(*names)
      names.map { |name| Arguments.string(name) }
    end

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

    def self.bail_parse(context, span, message)
      source_span = Miette::SourceSpan.from([span.offset, span.len])

      raise context.build_err(Arguments.string(message), source_span)
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
