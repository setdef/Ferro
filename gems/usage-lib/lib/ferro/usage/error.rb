# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require_relative "error_variant"

module Ferro
  module Usage
    # A panic inside usage, and the namespace of usage's +error+ module.
    #
    # usage reports what goes wrong with its own errors: UsageErr for a
    # spec or a command line, EnumParseError for a word an enum does not
    # name, and Miette::Error from a parse. None of them is a subclass of
    # this class, so rescue them by name.
    #
    # A panic inside usage would otherwise end the Ruby process, since a
    # Rust panic reaches Ruby as its uncatchable +fatal+. The gem catches
    # every one and raises this class instead, with the message
    # <tt>usage panicked: ...</tt>. Two inputs are known to panic, and each
    # raises this class:
    #
    # * A +mount+ whose +run+ is not valid shell words, reached with a
    #   global flag before the mounted command, panics in usage's
    #   <tt>shell_words::split(..).expect(..)</tt>
    #   (<tt>src/spec/cmd.rs:1168-1169</tt> in usage-lib 7.4.1).
    #   Parser#parse and Parser#explain raise this class. Issue #6 in the
    #   Ferro repository tracks it.
    # * A custom Markdown template that passes a value other than a String
    #   to usage's +escape_md+, +escape_md_indented+, or +repeat+ filter
    #   panics in <tt>as_str().unwrap()</tt>
    #   (<tt>src/docs/markdown/renderer.rs:319</tt> and <tt>:330</tt>,
    #   <tt>src/docs/markdown/tera.rs:21</tt>). The Docs::Markdown::MarkdownRenderer
    #   method that renders the page raises this class. Issue #8 tracks it.
    #
    # Rust's module <tt>usage::error</tt> and this class have one Ruby
    # name, so the class holds the module's items: Error::UsageErr and
    # Error::EnumParseError, as Rust's <tt>usage::error::UsageErr</tt>.
    #
    # === Example
    #
    #   begin
    #     Ferro::Usage::Spec.from_str(text)
    #   rescue Ferro::Usage::Error::UsageErr => e
    #     warn e.message
    #   end
    class Error < StandardError
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: MIT
      # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
      # SPDX-SnippetComment: EnumParseError, UsageErr, and their Display texts,
      #   from usage-lib 7.4.1 src/error.rs:6-169
      #++

      # A word that names none of an enum's variants, such as
      # <tt>"maybe"</tt> for SpecCommandEffect.from_str. Its message is
      # usage's: <tt>invalid enum value `maybe`</tt>.
      #
      # Rust's <tt>EnumParseError(pub String)</tt> holds the word by
      # position, so #deconstruct and #to_a give it back. Build one with the
      # word, as Rust does.
      #
      # Mirrors usage's +EnumParseError+ (<tt>src/error.rs:6-8</tt>).
      #
      # === Example
      #
      #   Ferro::Usage::Error::EnumParseError.new("maybe").message # => "invalid enum value `maybe`"
      class EnumParseError < StandardError
        extend ErrorVariant
        include ErrorVariant::Methods

        tuple_fields :text

        # Creates the error from its fields, as Rust builds the variant, with
        # usage's message for them.
        def initialize(text)
          build({ field0: text })
        end
      end

      # Everything that can go wrong reading a spec or a command line
      # against one.
      #
      # Each variant of usage's enum is a subclass, whose message is
      # usage's +Display+ text and whose #debug is its +Debug+ text. A
      # struct variant, such as InvalidFlag, has a reader for each field
      # and takes them as keywords; a tuple variant, such as MissingFlag,
      # gives its fields back by position, with #deconstruct and #to_a, and
      # takes them in order. Rust's enum is <tt>#[non_exhaustive]</tt>: a
      # variant a later usage adds raises this class itself; building one
      # raises +TypeError+, since no Rust value stands for it.
      #
      # Spec readers raise these. A parse raises Miette::Error instead,
      # which holds one of these only when the parse stopped at it;
      # Parser#explain lists every one in ParseOutput#errors.
      #
      # Mirrors usage's +UsageErr+ (<tt>src/error.rs:10-169</tt>).
      #
      # === Example
      #
      #   case error
      #   in Ferro::Usage::Error::UsageErr::MissingFlag[name] then warn "give --#{name}"
      #   in Ferro::Usage::Error::UsageErr::InvalidFlag then warn "no flag #{error.token}"
      #   else raise error
      #   end
      class UsageErr < StandardError
        extend ErrorVariant
        include ErrorVariant::Methods

        # A word that looks like a flag and names none, or a flag given
        # where it cannot be. The message is <tt>Invalid flag `TOKEN`:
        # REASON</tt>.
        #
        # === Example
        #
        #   error.token  # => "--jsn"
        #   error.reason # => "unknown flag"
        class InvalidFlag < UsageErr
          struct_fields token: :text, reason: :text, span: :span, input: :text

          ##
          # :attr_reader: token
          # The word, as it was typed.

          ##
          # :attr_reader: reason
          # Why it was refused.

          ##
          # :attr_reader: span
          # Where the word is in #input, a Miette::SourceSpan.

          ##
          # :attr_reader: input
          # The command line the span points into.

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(token:, reason:, span:, input:)
            build({ token:, reason:, span:, input: })
          end
        end

        # A required flag was not given. Its field is the flag's name; the
        # message is <tt>Missing required flag: --NAME <NAME></tt>.
        class MissingFlag < UsageErr
          tuple_fields :text

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(text)
            build({ field0: text })
          end
        end

        # A flag that cannot repeat was given twice. Its field is the
        # flag's name; the message is <tt>Flag --NAME cannot be used
        # multiple times</tt>.
        class DuplicateFlag < UsageErr
          tuple_fields :text

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(text)
            build({ field0: text })
          end
        end

        # A required group had none of its members given. The message is
        # <tt>Missing one of the required flags in group GROUP:
        # MEMBERS</tt>.
        class MissingGroup < UsageErr
          struct_fields group: :text, members: :text

          ##
          # :attr_reader: group
          # The group's name.

          ##
          # :attr_reader: members
          # Its members, as usage lists them in one String.

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(group:, members:)
            build({ group:, members: })
          end
        end

        # The spec is wrong at a place in its text. Its fields are the
        # message, a Miette::SourceSpan, and the Miette::NamedSource it
        # points into; the error's own message is <tt>Invalid usage
        # config</tt>.
        class InvalidInput < UsageErr
          tuple_fields :text, :span, :named

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(text, span, source)
            build({ field0: text, field1: span, field2: source })
          end
        end

        # The spec is wrong. Its field says how; the message is
        # <tt>Invalid usage spec: ...</tt>.
        class InvalidSpec < UsageErr
          tuple_fields :text

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(text)
            build({ field0: text })
          end
        end

        # A required argument was not given. Its field is the argument's
        # name; the message is <tt>Missing required arg: <NAME></tt>.
        class MissingArg < UsageErr
          tuple_fields :text

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(text)
            build({ field0: text })
          end
        end

        # One instance of a repeatable clause lacks a required argument.
        class MissingClauseArg < UsageErr
          struct_fields clause: :text, instance: :int, arg: :text

          ##
          # :attr_reader: clause
          # The clause's name.

          ##
          # :attr_reader: instance
          # Which instance, an Integer.

          ##
          # :attr_reader: arg
          # The argument's name.

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(clause:, instance:, arg:)
            build({ clause:, instance:, arg: })
          end
        end

        # A command that declares +subcommand_required+ was given none.
        # Its fields are the command and the subcommands it offers, in one
        # String; the message is <tt>`COMMAND` needs a subcommand: one of
        # ...</tt>.
        class MissingSubcommand < UsageErr
          tuple_fields :text, :text

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(text, text2)
            build({ field0: text, field1: text2 })
          end
        end

        # An argument that only follows <tt>--</tt> was given before it.
        # Its field is the argument's name.
        class ArgRequiresDoubleDash < UsageErr
          tuple_fields :text

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(text)
            build({ field0: text })
          end
        end

        # A help flag was given. Its field, and the message, is the help
        # page.
        class Help < UsageErr
          tuple_fields :text

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(text)
            build({ field0: text })
          end
        end

        # A version flag was given. Its field, and the message, is the
        # version text.
        class Version < UsageErr
          tuple_fields :text

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(text)
            build({ field0: text })
          end
        end

        # usage's own diagnostic layer failed. Its field is the
        # Miette::MietteError; the message is <tt>Invalid usage config:
        # ...</tt>.
        class Miette < UsageErr
          tuple_fields :miette

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(error)
            build({ field0: error })
          end
        end

        # Reading or running something failed. Its field is the +io::Error+:
        # on Unix the +SystemCallError+ of its code, otherwise an +IOError+
        # with Rust's text. The message is the +io::Error+'s.
        class IO < UsageErr
          tuple_fields :io

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(io_error)
            build({ field0: io_error })
          end
        end

        # A word named no variant of an enum. Its field is the
        # Error::EnumParseError, whose message this error has.
        class Strum < UsageErr
          tuple_fields :enum_parse

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(error)
            build({ field0: error })
          end
        end

        # Output that should be UTF-8 was not. Its field is the bytes, a
        # binary String, as Rust's +FromUtf8Error+ holds them.
        class FromUtf8Error < UsageErr
          tuple_fields :bytes

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(bytes)
            build({ field0: bytes })
          end
        end

        # A help template failed. Its field is tera's error, which has no
        # Ruby value, so it reads as +nil+; the message is tera's. Only
        # usage makes one: building one raises +TypeError+.
        class TeraError < UsageErr
          tuple_fields :none

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(error)
            build({ field0: error })
          end
        end

        # The spec is not valid KDL. Its field is the KDL error of usage's
        # hidden +kdl+ module, which has no Ruby value, so it reads as
        # +nil+; the message is <tt>Failed to parse KDL document: ...</tt>,
        # with the first problem found. Only usage makes one: building one
        # raises +TypeError+.
        class KdlError < UsageErr
          tuple_fields :none

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(error)
            build({ field0: error })
          end
        end

        # A file could not be read. Its fields are the +io::Error+, as for
        # IO, and the path, a String; the message is the error's text and
        # <tt>File: PATH</tt> on a second line.
        class FileError < UsageErr
          tuple_fields :io, :text

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(io_error, text)
            build({ field0: io_error, field1: text })
          end
        end

        # A <tt>run=</tt> script could not be run, exited with a failure,
        # or wrote what usage could not read. Its field, and the message,
        # names the shell and the script.
        class ShellError < UsageErr
          tuple_fields :text

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(text)
            build({ field0: text })
          end
        end

        # A variadic argument got fewer values than its +var_min+.
        class VarArgTooFew < UsageErr
          struct_fields name: :text, min: :int, got: :int

          ##
          # :attr_reader: name
          # The argument's name.

          ##
          # :attr_reader: min
          # The fewest values it takes.

          ##
          # :attr_reader: got
          # How many it got.

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(name:, min:, got:)
            build({ name:, min:, got: })
          end
        end

        # A variadic argument got more values than its +var_max+.
        class VarArgTooMany < UsageErr
          struct_fields name: :text, max: :int, got: :int

          ##
          # :attr_reader: name
          # The argument's name.

          ##
          # :attr_reader: max
          # The most values it takes.

          ##
          # :attr_reader: got
          # How many it got.

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(name:, max:, got:)
            build({ name:, max:, got: })
          end
        end

        # A variadic flag got fewer values than its +var_min+.
        class VarFlagTooFew < UsageErr
          struct_fields name: :text, min: :int, got: :int

          ##
          # :attr_reader: name
          # The flag's name.

          ##
          # :attr_reader: min
          # The fewest values it takes.

          ##
          # :attr_reader: got
          # How many it got.

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(name:, min:, got:)
            build({ name:, min:, got: })
          end
        end

        # A variadic flag got more values than its +var_max+.
        class VarFlagTooMany < UsageErr
          struct_fields name: :text, max: :int, got: :int

          ##
          # :attr_reader: name
          # The flag's name.

          ##
          # :attr_reader: max
          # The most values it takes.

          ##
          # :attr_reader: got
          # How many it got.

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(name:, max:, got:)
            build({ name:, max:, got: })
          end
        end

        # A path was not a file name usage could read. Its field is the
        # path.
        class InvalidPath < UsageErr
          tuple_fields :text

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(text)
            build({ field0: text })
          end
        end

        # A view the spec does not declare, or declares wrongly. Its field
        # says how.
        class InvalidView < UsageErr
          tuple_fields :text

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(text)
            build({ field0: text })
          end
        end

        # A command's +output+ and +select+ declarations disagree. Its field
        # says how.
        class InvalidOutput < UsageErr
          tuple_fields :text

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(text)
            build({ field0: text })
          end
        end

        # A value its declaration refuses. The message is <tt>Invalid value
        # for NAME: VALUE: REASON</tt>.
        class InvalidValue < UsageErr
          struct_fields name: :text, value: :text, reason: :text

          ##
          # :attr_reader: name
          # The flag's or argument's name.

          ##
          # :attr_reader: value
          # The value given.

          ##
          # :attr_reader: reason
          # Why it was refused.

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(name:, value:, reason:)
            build({ name:, value:, reason: })
          end
        end

        # A shell usage cannot write completions for. Its field is the
        # shell's name.
        class UnsupportedShell < UsageErr
          tuple_fields :text

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(text)
            build({ field0: text })
          end
        end

        # A mount whose command Parser#with_mount_outputs gave no output
        # for. Its field is the command.
        class MissingMountOutput < UsageErr
          tuple_fields :text

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(text)
            build({ field0: text })
          end
        end

        # Variables under the spec's +unknown_env+ prefix that nothing
        # declares, all at once.
        class UnknownEnv < UsageErr
          struct_fields prefix: :text, names: :names

          ##
          # :attr_reader: prefix
          # The prefix.

          ##
          # :attr_reader: names
          # The variables, an Array of Strings.

          # Creates the error from its fields, as Rust builds the variant, with
          # usage's message for them.
          def initialize(prefix:, names:)
            build({ prefix:, names: })
          end
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
