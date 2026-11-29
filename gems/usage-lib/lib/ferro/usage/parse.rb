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
    # SPDX-SnippetComment: the parse module of usage-lib 7.4.1, src/parse.rs:217-1317
    #   and :5663-5817
    #++

    # Reading a command line by a spec: Rust's module <tt>usage::parse</tt>.
    #
    # Parser reads one command line; ParseOutput says what it found: the
    # command the words chose, the values of its flags and arguments, what
    # each word became, and every mistake.
    module Parse
      # A command line read by a spec, as Parser#parse and Parser#explain
      # answer it.
      #
      # #cmd is the command the words chose, and #cmds the chain from the
      # root to it. #flags and #args map each flag and argument given, or
      # set by the environment or a default, to its ParseValue; their keys
      # compare by name, so <tt>output.flags[flag]</tt> finds a flag by any
      # flag of that name. #tokens says what each word became. #errors,
      # from Parser#explain, lists every mistake as an Error::UsageErr.
      #
      # An output is the caller's own, as Rust's is: each field has a
      # writer, such as +flags=+, and each reader answers a frozen copy of
      # what usage holds (plan 026, decision 1). The flags and arguments it
      # hands out are the parse's own, so #is_mounted_flag answers for them
      # as Rust's does (plan 025, decision 8). usage's +ParseOutput+ is not
      # +Clone+, so +dup+ and +clone+ raise +TypeError+, and another Ractor
      # takes one only frozen.
      #
      # Mirrors usage's +ParseOutput+ (<tt>src/parse.rs:389-523</tt>).
      #
      # === Example
      #
      #   output = Ferro::Usage::Parser.new(spec).parse(%w[proof run test --os linux])
      #   output.cmd.name # => "run"
      #   output.flags.to_h { |flag, value| [flag.name, value] }
      #   # => {"os" => #<Ferro::Usage::Parse::ParseValue::MultiString ["linux"]>}
      class ParseOutput
        ##
        # :attr_accessor: cmd
        # The command the words chose, a SpecCommand.

        ##
        # :attr_accessor: cmds
        # The commands from the root to #cmd, an Array of SpecCommand.

        ##
        # :attr_accessor: args
        # Each argument given or defaulted, and its ParseValue, as a Hash
        # in usage's order.

        ##
        # :attr_accessor: clauses
        # The arguments of each repeatable clause's instances, by clause
        # name: a Hash of Arrays of Hashes as #args is.

        ##
        # :attr_accessor: clause_flags
        # The flags of each repeatable clause's instances, by clause name.

        ##
        # :attr_accessor: flags
        # Each flag given or defaulted, and its ParseValue, as a Hash in
        # usage's order.

        ##
        # :attr_accessor: tokens
        # What each word became, an Array of TokenBinding in argv order,
        # one per word.

        ##
        # :attr_accessor: flag_origins
        # Where a flag's value came from when argv did not give it, as a
        # Hash of flags to Arrays of ValueOrigin.

        ##
        # :attr_accessor: arg_origins
        # Where an argument's value came from when argv did not give it.

        ##
        # :attr_accessor: overridden_flags
        # Flags a later one removed, by name, and the name of the one that
        # removed each.

        ##
        # :attr_accessor: available_flags
        # Every flag the parse recognized where it stopped, by each of its
        # spellings (<tt>--long</tt>, <tt>-s</tt>).

        ##
        # :attr_accessor: flag_awaiting_value
        # The flags still waiting for a value when the words ran out.

        ##
        # :attr_accessor: warnings
        # The deprecated declarations the line used, an Array of Warning.

        ##
        # :attr_accessor: next_arg
        # The argument the next word would have filled, a SpecArg, or
        # +nil+.

        ##
        # :attr_accessor: double_dash_seen
        # Whether a <tt>--</tt> was read as a separator.

        ##
        # :attr_accessor: external
        # The words handed to an external subcommand, its name first, or
        # +nil+.

        ##
        # :method: completion_flags
        # The flags a completion should offer where the parse stopped, by
        # spelling. Mirrors <tt>ParseOutput::completion_flags</tt>
        # (<tt>src/parse.rs:495-523</tt>).

        ##
        # :method: as_env
        # The flags and arguments as environment variables, as usage hands
        # them to a script: <tt>usage_NAME</tt>, and <tt>usage_cmd</tt> for
        # the subcommand path. Mirrors <tt>ParseOutput::as_env</tt>
        # (<tt>src/parse.rs:5663-5703</tt>).

        ##
        # :method: debug
        # usage's +Debug+ text for the output, formatted by Rust: the
        # commands, values, and tokens, one per line. +inspect+ stays
        # Ruby's.

        ##
        # :method: errors=
        # :call-seq: errors=(errors)
        #
        # Replaces the mistakes, an Array of Error::UsageErr exceptions,
        # each rebuilt as the Rust value it stands for. Writes the field
        # <tt>ParseOutput::errors</tt> (<tt>src/parse.rs:435</tt>).

        # Every mistake the parse found, each an Error::UsageErr, as an
        # Array. Empty after Parser#parse, which raises instead; Parser#explain
        # leaves them here.
        def errors
          Native.output_errors(self).map { |failure| _ = Arguments.failure(_ = failure.drop(1)) }.freeze
        end

        # Whether +flag+, one this output handed out, belongs to a mounted
        # program rather than to the one that mounted it. Compared by
        # identity, as Rust compares the <tt>Arc</tt>: an equal flag read
        # from a SpecCommand is never one. Mirrors
        # <tt>ParseOutput::is_mounted_flag</tt> (<tt>src/parse.rs:461-473</tt>).
        #
        # [flag] SpecFlag.
        def is_mounted_flag(flag)
          Native.output_is_mounted_flag(self, flag)
        end
      end

      # What one word of a command line became.
      #
      # Mirrors usage's +TokenBinding+ (<tt>src/parse.rs:375-388</tt>).
      #
      # === Example
      #
      #   output = Ferro::Usage::Parser.new(spec).explain(%w[proof status --json=1])
      #   output.tokens.last.roles
      #   # => [#<data Ferro::Usage::Parse::TokenRole::Flag ...>, #<data ...Refused ...>]
      class TokenBinding
        include Model::Owned
        private_class_method :new, :allocate

        ##
        # :attr_accessor: index
        # Its position in the input, <tt>argv[0]</tt> being 0.

        ##
        # :attr_accessor: word
        # The word as it was written.

        ##
        # :attr_accessor: synthesized
        # Whether the roles include those of words usage made from this
        # one, such as the rest of a short-flag bundle.

        ##
        # :attr_accessor: roles
        # What the word did, an Array of TokenRole: several for
        # <tt>-abc</tt>, which sets three flags.

        ##
        # :method: debug
        # usage's derived +Debug+ text, formatted by Rust.
      end

      # One thing a word did. Mirrors usage's +TokenRole+
      # (<tt>src/parse.rs:310-374</tt>): each unit variant is a frozen
      # constant, and each struct variant a +Data+ class with Rust's field
      # names.
      module TokenRole
        # usage's derived +Debug+ text for the role, formatted by Rust.
        def debug
          Native.token_role_debug(TokenRole.__send__(:parts, self))
        end

        # The variant's name and members, for the native layer.
        def self.parts(role)
          name = (role.class == Unit) ? (_ = role).name : String(role.class.name).split("::").last
          [name, *(role.is_a?(Data) ? (_ = role).deconstruct : [])]
        end
        private_class_method :parts

        # A unit variant: the class of the constants. Private to the gem.
        class Unit # :nodoc:
          include Model::Frozen
          include TokenRole

          # The variant's name.
          attr_reader :name

          private_class_method :new

          # Keeps +name+ and freezes the role.
          def initialize(name)
            @name = name
            freeze
          end
        end
        private_constant :Unit

        # The program's name, <tt>argv[0]</tt>.
        Program = Unit.__send__(:new, "Program")
        # An explicit <tt>--</tt>, read as a separator.
        Separator = Unit.__send__(:new, "Separator")
        # A +restart_token+: the arguments start over.
        Restart = Unit.__send__(:new, "Restart")
        # Handed to an external subcommand.
        External = Unit.__send__(:new, "External")
        # The parse stopped before this word.
        Unread = Unit.__send__(:new, "Unread")

        # Chose the subcommand +name+.
        class Command < Data.define(:name)
          include TokenRole
        end

        # Named +flag+, a SpecFlag, spelled +spelling+, +negated+ for its
        # +negate+ form.
        class Flag < Data.define(:flag, :spelling, :negated)
          include TokenRole
        end

        # Gave +flag+ its +values+, +attached+ when the value rode on the
        # flag's word (<tt>--env=prod</tt>, <tt>-j8</tt>).
        class Value < Data.define(:flag, :values, :attached)
          include TokenRole
        end

        # Filled +arg+, a SpecArg, with +values+.
        class Arg < Data.define(:arg, :values)
          include TokenRole
        end

        # A word usage answers itself, as <tt>--help</tt>, spelled +spelling+.
        class Builtin < Data.define(:spelling)
          include TokenRole
        end

        # A +value_terminator+ that ended the run of values +ends+ names.
        class ValueTerminator < Data.define(:ends)
          include TokenRole
        end

        # A flag-like word no declaration matched; +bound_as+ is the
        # argument that took it, or +nil+ when it was refused.
        class UnknownFlag < Data.define(:bound_as)
          include TokenRole
        end

        # The word reached a declaration that would not take it, and was
        # dropped, for +reason+: the role Proof looks for in
        # <tt>--json=1</tt>.
        class Refused < Data.define(:reason)
          include TokenRole
        end

        # Filled +arg+ after removing its +sigil+, with +values+.
        class Sigil < Data.define(:arg, :sigil, :values)
          include TokenRole
        end

        # Ended one instance of the repeatable clause +name+.
        class ClauseSeparator < Data.define(:name)
          include TokenRole
        end
      end

      # Where a value came from when argv did not give it. Mirrors usage's
      # +ValueOrigin+ (<tt>src/parse.rs:276-309</tt>).
      module ValueOrigin
        # usage's derived +Debug+ text, formatted by Rust.
        def debug
          Native.value_origin_debug(ValueOrigin.__send__(:parts, self))
        end

        # The variant's name and members, for the native layer.
        def self.parts(origin)
          case origin
          when Env then ["Env", *(_ = origin).deconstruct]
          when DefaultIf then ["DefaultIf", (_ = origin).selector, (_ = origin).when]
          else [(_ = origin).name]
          end
        end
        private_class_method :parts

        # A unit variant: the class of the constants. Private to the gem.
        class Unit # :nodoc:
          include Model::Frozen
          include ValueOrigin

          # The variant's name.
          attr_reader :name

          private_class_method :new

          # Keeps +name+ and freezes the origin.
          def initialize(name)
            @name = name
            freeze
          end
        end
        private_constant :Unit

        # A flag given without its value took +default_missing+.
        DefaultMissing = Unit.__send__(:new, "DefaultMissing")
        # A declared +default+.
        Default = Unit.__send__(:new, "Default")

        # The environment variable its one field names.
        class Env
          include ValueOrigin

          # The origin of a value read from the variable +name+.
          #
          # [name] String.
          def initialize(name)
            @name = Arguments.string(name).freeze
            freeze
          end

          # The variable's name, in an Array of one, for Ruby's array
          # patterns.
          def deconstruct
            [@name]
          end

          # As #deconstruct.
          def to_a
            deconstruct
          end

          # Whether +other+ names the same variable, as Rust's derived
          # +PartialEq+ compares.
          def ==(other)
            other.is_a?(Env) && other.deconstruct == deconstruct
          end
          alias eql? ==

          # A hash code that agrees with #eql?.
          def hash
            [Env, @name].hash
          end
        end

        # A +default_if+ whose condition matched: its +selector+ and
        # +when+ value.
        class DefaultIf < Data.define(:selector, :when)
          include ValueOrigin
        end
      end

      # A flag's or an argument's value. Mirrors usage's +ParseValue+
      # (<tt>src/parse.rs:524-616</tt>), whose four tuple variants are
      # these classes: each holds its value by position, which
      # #deconstruct and #to_a give back. Values are frozen, so a Rust
      # method that takes +self+, such as +try_as_bool+, leaves a value
      # usable.
      #
      # === Example
      #
      #   case output.flags[flag]
      #   in Ferro::Usage::Parse::ParseValue::MultiString[values] then values
      #   in Ferro::Usage::Parse::ParseValue::Bool[true] then ["yes"]
      #   end
      module ParseValue
        # The variant's value, in an Array of one.
        def deconstruct
          [@value]
        end

        # As #deconstruct.
        def to_a
          deconstruct
        end

        # Whether +other+ is the same variant with an equal value.
        def ==(other)
          other.instance_of?(self.class) && other.deconstruct == deconstruct
        end
        alias eql? ==

        # A hash code that agrees with #eql?.
        def hash
          [self.class, @value].hash
        end

        # The value of a Bool, else +nil+. Mirrors
        # <tt>ParseValue::try_as_bool</tt>, and +try_as_bool_ref+, the same
        # without Rust's borrow.
        #
        # +try_as_bool_mut+ (<tt>src/parse.rs:548</tt>) is impossible to bind: it
        # answers +&mut+ into the variant's payload, and Ruby holds every
        # variant as a value that does not change, so a mutable reference
        # has nothing to point at. Store a new variant instead.
        def try_as_bool
          @value if is_a?(Bool)
        end
        alias try_as_bool_ref try_as_bool

        # The value of a String, else +nil+. Mirrors +try_as_string+ and
        # +try_as_string_ref+.
        #
        # +try_as_string_mut+ (<tt>src/parse.rs:569</tt>) is impossible to bind: it
        # answers +&mut+ into the variant's payload, and Ruby holds every
        # variant as a value that does not change, so a mutable reference
        # has nothing to point at. Store a new variant instead.
        def try_as_string
          @value if is_a?(ParseValue::String)
        end
        alias try_as_string_ref try_as_string

        # The values of a MultiBool, else +nil+. Mirrors
        # +try_as_multi_bool+ and +try_as_multi_bool_ref+.
        #
        # +try_as_multi_bool_mut+ (<tt>src/parse.rs:590</tt>) is impossible to bind: it
        # answers +&mut+ into the variant's payload, and Ruby holds every
        # variant as a value that does not change, so a mutable reference
        # has nothing to point at. Store a new variant instead.
        def try_as_multi_bool
          @value if is_a?(MultiBool)
        end
        alias try_as_multi_bool_ref try_as_multi_bool

        # The values of a MultiString, else +nil+. Mirrors
        # +try_as_multi_string+ and +try_as_multi_string_ref+.
        #
        # +try_as_multi_string_mut+ (<tt>src/parse.rs:611</tt>) is impossible to bind: it
        # answers +&mut+ into the variant's payload, and Ruby holds every
        # variant as a value that does not change, so a mutable reference
        # has nothing to point at. Store a new variant instead.
        def try_as_multi_string
          @value if is_a?(MultiString)
        end
        alias try_as_multi_string_ref try_as_multi_string

        # The value as usage writes it: a boolean as <tt>true</tt> or
        # <tt>false</tt>, several as one line of shell words. Mirrors
        # <tt>impl Display for ParseValue</tt> (<tt>src/parse.rs:5705-5714</tt>).
        def to_s
          Kernel.String(Native.parse_value_text(variant_name, @value, false))
        end

        # usage's derived +Debug+ text, formatted by Rust.
        def debug
          Kernel.String(Native.parse_value_text(variant_name, @value, true))
        end

        # The variant's name, as Rust names it.
        private def variant_name
          Kernel.String(self.class.name).split("::").last
        end

        # Keeps +value+ and freezes the variant.
        private def hold(value)
          @value = value
          freeze
        end

        # A flag that takes no value: given or not.
        class Bool
          include ParseValue

          # The variant holding +value+.
          #
          # [value] +true+ or +false+.
          def initialize(value)
            raise TypeError, "wrong argument type #{value.class} (expected true or false)" unless [true, false].include?(value)

            hold(value)
          end
        end

        # One value.
        class String
          include ParseValue

          # The variant holding +value+.
          #
          # [value] String.
          def initialize(value)
            hold(Arguments.string(value).freeze)
          end
        end

        # A repeated flag that takes no value, one boolean per occurrence.
        class MultiBool
          include ParseValue

          # The variant holding +values+.
          #
          # [values] Array of +true+ and +false+.
          def initialize(values)
            values = Array(values)
            raise TypeError, "wrong element type (expected true or false)" unless values.all? { |each| [true, false].include?(each) }

            hold(values.freeze)
          end
        end

        # Several values: a +var+ flag or argument.
        class MultiString
          include ParseValue

          # The variant holding +values+.
          #
          # [values] Array of Strings.
          def initialize(values)
            hold(Arguments.strings(values).map(&:freeze).freeze)
          end
        end
      end

      # Raised by Parser#explain_refused when the binding phase itself
      # refused the line, holding the tokens it had bound by then, as Rust's
      # <tt>Err(Vec<TokenBinding>)</tt> holds them. The word that failed
      # carries a role saying so, and the words after it are
      # TokenRole::Unread. Ferro adds this class: Rust's +Err+ there holds
      # no error, and Ruby raises only exceptions (plan 025, decision 9).
      class Refused < StandardError
        # The tokens bound when the parse stopped, an Array of TokenBinding.
        attr_reader :tokens

        # An error holding +tokens+.
        #
        # [tokens] Array of TokenBinding.
        def initialize(tokens)
          @tokens = Array(tokens).freeze
          super("usage refused the command line at the binding phase")
        end
      end

      # Reads a command line by a spec, as the spec's rules say.
      #
      # Create one with the Spec, set its options, then read one line with
      # #parse, #explain, or #explain_refused. Rust's +Parser+ borrows its
      # spec and those methods take the parser, so a parser works once: any
      # call on a parser one of them used raises +IOError+, as a closed IO
      # does. A parser cannot be copied, as Rust's is not +Clone+:
      # +dup+ and +clone+ raise +TypeError+.
      #
      # A parse releases Ruby's global VM lock while usage reads, since it
      # may run a <tt>choices run=</tt> or a mount's command; other Ruby
      # threads run meanwhile. Without #with_env, usage reads the process
      # environment, which another thread changing +ENV+ meanwhile would
      # race with.
      #
      # Mirrors usage's +Parser+ (<tt>src/parse.rs:712-845</tt>).
      #
      # === Example
      #
      #   spec = Ferro::Usage::Spec.from_str(%(flag "--name <name>" env="NAME"))
      #   output = Ferro::Usage::Parser.new(spec).with_env({ "NAME" => "john" }).parse(["cmd"])
      #   output.flags.values.first.to_s # => "john"
      class Parser
        # A parser for +spec+. Mirrors <tt>Parser::new</tt>, which borrows
        # the spec, so Rust's cannot change before the parse: the parser
        # holds a frozen copy, and a later change to +spec+ leaves the parse
        # as it was (plan 026, decision 1).
        #
        # [spec] Spec.
        def initialize(spec)
          raise TypeError, "wrong argument type #{spec.class} (expected Ferro::Usage::Spec)" unless spec.is_a?(Spec)

          @spec = spec.frozen? ? spec : spec.dup.freeze
          @env = nil
          @mount_outputs = nil
          @run_commands = true
          @consumed_by = nil
        end

        # Reads +env+ for environment variables in place of the process
        # environment. Returns the parser. Mirrors <tt>Parser::with_env</tt>.
        #
        # [env] Hash of String to String.
        def with_env(env)
          usable!
          @env = Arguments.env(env).freeze
          self
        end

        # Takes each mount command's output from +outputs+, by its +run+
        # text, in place of running it. Returns the parser. Mirrors
        # <tt>Parser::with_mount_outputs</tt>.
        #
        # [outputs] Hash of String to String.
        def with_mount_outputs(outputs)
          usable!
          @mount_outputs = Arguments.env(outputs).freeze
          self
        end

        # Runs no <tt>choices run=</tt> command while parsing. Returns the
        # parser. Mirrors <tt>Parser::without_running_commands</tt>.
        def without_running_commands
          usable!
          @run_commands = false
          self
        end

        # Reads +input+, <tt>argv[0]</tt> first, and returns the
        # ParseOutput, with defaults and the environment applied. Raises
        # Miette::Error for any mistake: usage folds all but the one that
        # stopped the parse into its message, so use #explain to see each.
        # A help or version flag raises it too, its message the page.
        # Mirrors <tt>Parser::parse</tt> (<tt>src/parse.rs:781-797</tt>).
        #
        # [input] Array of Strings.
        def parse(input)
          run(input, :parse, "Parser#parse")
        end

        # Reads +input+ and returns everything the parse learned, its
        # mistakes in ParseOutput#errors. Raises Miette::Error only for a
        # failure that stops the parse, such as a word no declaration
        # takes. Mirrors <tt>Parser::explain</tt> (<tt>src/parse.rs:799-811</tt>).
        #
        # [input] Array of Strings.
        def explain(input)
          run(input, :explain, "Parser#explain")
        end

        # Reads +input+ and returns the binding phase's output, or raises
        # Refused with the tokens bound when the binding phase stopped.
        # Mirrors <tt>Parser::explain_refused</tt> (<tt>src/parse.rs:813-845</tt>).
        #
        # [input] Array of Strings.
        def explain_refused(input)
          run(input, :explain_refused, "Parser#explain_refused")
        end

        # Refuses a copy: Rust's +Parser+ is not +Clone+.
        private def initialize_copy(_original)
          raise TypeError, "can't copy #{self.class}"
        end

        # Raises +IOError+ for a parser a terminal method used, and
        # +FrozenError+ for a frozen one.
        private def usable!
          raise IOError, "#{self.class} consumed by #{@consumed_by}" if @consumed_by
          raise FrozenError.new("can't modify frozen #{self.class}", receiver: self) if frozen?
        end

        # Uses the parser up and runs the parse.
        private def run(input, mode, name)
          usable!
          words = Arguments.strings(input)
          @consumed_by = name
          answer = Native.parse(@spec, @env, @mount_outputs, @run_commands, words, mode)
          raise Refused, answer[1] if answer[0] == :refused

          Arguments.settle(_ = answer)
        end
      end

      # Parses +input+ by +spec+ with usage's defaults. Mirrors
      # <tt>usage::parse</tt> (<tt>src/parse.rs:1244-1254</tt>), which is
      # <tt>Parser::new(spec).parse(input)</tt>.
      #
      # [spec] Spec.
      # [input] Array of Strings.
      def self.parse(spec, input)
        Parser.new(spec).parse(input)
      end

      # Parses +input+ without applying defaults. Raises Miette::Error.
      # Mirrors <tt>usage::parse::parse_partial</tt> (<tt>src/parse.rs:1275-1281</tt>).
      #
      # [spec] Spec.
      # [input] Array of Strings.
      def self.parse_partial(spec, input)
        Parse.__send__(:partial, spec, input, :parse_partial)
      end

      # As Parse.parse_partial, without +default_subcommand_on_empty+, for
      # completing the word under the cursor. Mirrors
      # <tt>parse_partial_for_completion</tt> (<tt>src/parse.rs:1256-1273</tt>).
      #
      # [spec] Spec.
      # [input] Array of Strings.
      def self.parse_partial_for_completion(spec, input)
        Parse.__send__(:partial, spec, input, :parse_partial_for_completion)
      end

      # Runs a partial parse in +mode+.
      private_class_method def self.partial(spec, input, mode)
        raise TypeError, "wrong argument type #{spec.class} (expected Ferro::Usage::Spec)" unless spec.is_a?(Spec)

        Arguments.settle(_ = Native.parse(spec, nil, nil, true, Arguments.strings(input), mode))
      end

      # The last part of +argv0+'s path, without <tt>.exe</tt>. Mirrors
      # <tt>multicall_basename</tt> (<tt>src/parse.rs:1283-1291</tt>).
      #
      # [argv0] String.
      def self.multicall_basename(argv0)
        Native.multicall_basename(Arguments.string(argv0))
      end

      # The applet a multicall program was run as, or +nil+ when +argv0+
      # names the program itself, +name+ or +bin+. Mirrors
      # <tt>multicall_applet</tt> (<tt>src/parse.rs:1293-1317</tt>).
      #
      # [argv0] String.
      # [name] String.
      # [bin] String, or +nil+.
      def self.multicall_applet(argv0, name, bin)
        Native.multicall_applet(Arguments.string(argv0), Arguments.string(name), bin && Arguments.string(bin))
      end

      # The flags a command recognizes at the end of +chain+, the commands
      # from the root down: its own and the globals above it, merged as a
      # parse merges them. Mirrors <tt>available_flags</tt>
      # (<tt>src/parse.rs:217-264</tt>).
      #
      # [chain] Array of SpecCommand.
      def self.available_flags(chain)
        Native.available_flags(Array(chain))
      end
    end

    # The same class as Parse::Parser, as the crate root re-exports it.
    Parser = Parse::Parser

    # The same as Parse.parse, as the crate root re-exports it.
    def self.parse(spec, input)
      Parse.parse(spec, input)
    end

    # The same as Parse.available_flags, as the crate root re-exports it.
    def self.available_flags(chain)
      Parse.available_flags(chain)
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
