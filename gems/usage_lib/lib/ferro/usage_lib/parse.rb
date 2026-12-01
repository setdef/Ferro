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
    # SPDX-SnippetComment: the parse module of usage-lib 7.4.1, src/parse.rs:217-1317
    #   and :5663-5817
    #++

    module Parse
      class ParseOutput
        def errors
          Native.output_errors(self).map { |failure| _ = Arguments.failure(_ = failure.drop(1)) }.freeze
        end

        def is_mounted_flag(flag)
          Native.output_is_mounted_flag(self, flag)
        end
      end

      class TokenBinding
        include Model::Owned
        private_class_method :new, :allocate
      end

      module TokenRole
        include Model::ByIdentity

        def debug
          Native.token_role_debug(TokenRole.__send__(:parts, self))
        end

        def self.parts(role)
          name = (role.class == Unit) ? (_ = role).name : String(role.class.name).split("::").last
          [name, *(role.is_a?(Data) ? (_ = role).deconstruct : [])]
        end
        private_class_method :parts

        class Unit # :nodoc:
          include Model::Frozen
          include TokenRole

          attr_reader :name

          private_class_method :new

          def initialize(name)
            @name = name
            freeze
          end
        end
        private_constant :Unit

        Program = Unit.__send__(:new, "Program")
        Separator = Unit.__send__(:new, "Separator")
        Restart = Unit.__send__(:new, "Restart")
        External = Unit.__send__(:new, "External")
        Unread = Unit.__send__(:new, "Unread")

        class Command < Data.define(:name)
          include TokenRole
        end

        class Flag < Data.define(:flag, :spelling, :negated)
          include TokenRole
        end

        class Value < Data.define(:flag, :values, :attached)
          include TokenRole
        end

        class Arg < Data.define(:arg, :values)
          include TokenRole
        end

        class Builtin < Data.define(:spelling)
          include TokenRole
        end

        class ValueTerminator < Data.define(:ends)
          include TokenRole
        end

        class UnknownFlag < Data.define(:bound_as)
          include TokenRole
        end

        class Refused < Data.define(:reason)
          include TokenRole
        end

        class Sigil < Data.define(:arg, :sigil, :values)
          include TokenRole
        end

        class ClauseSeparator < Data.define(:name)
          include TokenRole
        end
      end

      module ValueOrigin
        def debug
          Native.value_origin_debug(ValueOrigin.__send__(:parts, self))
        end

        def self.parts(origin)
          case origin
          when Env then ["Env", *(_ = origin).deconstruct]
          when DefaultIf then ["DefaultIf", (_ = origin).selector, (_ = origin).when]
          else [(_ = origin).name]
          end
        end
        private_class_method :parts

        class Unit # :nodoc:
          include Model::Frozen
          include ValueOrigin

          attr_reader :name

          private_class_method :new

          def initialize(name)
            @name = name
            freeze
          end
        end
        private_constant :Unit

        DefaultMissing = Unit.__send__(:new, "DefaultMissing")
        Default = Unit.__send__(:new, "Default")

        class Env
          include ValueOrigin

          def initialize(name)
            @name = Arguments.string(name).freeze
            freeze
          end

          def deconstruct
            [@name]
          end

          def to_a
            deconstruct
          end

          def ==(other)
            other.is_a?(Env) && other.deconstruct == deconstruct
          end
        end

        class DefaultIf < Data.define(:selector, :when)
          include ValueOrigin
          include Model::HashByIdentity
        end
      end

      module ParseValue
        def deconstruct
          [@value]
        end

        def to_a
          deconstruct
        end

        def try_as_bool
          @value if is_a?(Bool)
        end
        alias try_as_bool_ref try_as_bool

        def try_as_string
          @value if is_a?(ParseValue::String)
        end
        alias try_as_string_ref try_as_string

        def try_as_multi_bool
          @value if is_a?(MultiBool)
        end
        alias try_as_multi_bool_ref try_as_multi_bool

        def try_as_multi_string
          @value if is_a?(MultiString)
        end
        alias try_as_multi_string_ref try_as_multi_string

        def to_s
          Kernel.String(Native.parse_value_text(variant_name, @value, false))
        end

        def debug
          Kernel.String(Native.parse_value_text(variant_name, @value, true))
        end

        private def variant_name
          Kernel.String(self.class.name).split("::").last
        end

        private def hold(value)
          @value = value
          freeze
        end

        class Bool
          include ParseValue

          def initialize(value)
            hold(Arguments.boolean(value))
          end
        end

        class String
          include ParseValue

          def initialize(value)
            hold(Arguments.string(value).freeze)
          end
        end

        class MultiBool
          include ParseValue

          def initialize(values)
            values = Array(values)
            raise TypeError, "wrong element type (expected true or false)" unless values.all? { |each| [true, false].include?(each) }

            hold(values.freeze)
          end
        end

        class MultiString
          include ParseValue

          def initialize(values)
            hold(Arguments.strings(values).map(&:freeze).freeze)
          end
        end
      end

      class Refused < StandardError
        attr_reader :tokens

        def initialize(tokens)
          @tokens = Array(tokens).freeze
          super("usage refused the command line at the binding phase")
        end
      end

      class Parser
        def initialize(spec)
          raise TypeError, "wrong argument type #{spec.class} (expected Ferro::UsageLib::Spec)" unless spec.is_a?(Spec)

          @spec = spec.frozen? ? spec : spec.dup.freeze
          @env = nil
          @mount_outputs = nil
          @run_commands = true
          @consumed_by = nil
          @no_clone = Native.no_clone
        end

        def with_env(env)
          changeable!
          @env = Arguments.env(env).freeze
          self
        end

        def with_mount_outputs(outputs)
          changeable!
          @mount_outputs = Arguments.env(outputs).freeze
          self
        end

        def without_running_commands
          changeable!
          @run_commands = false
          self
        end

        def parse(input)
          run(input, :parse, "Parser#parse")
        end

        def explain(input)
          run(input, :explain, "Parser#explain")
        end

        def explain_refused(input)
          run(input, :explain_refused, "Parser#explain_refused")
        end

        def freeze
          # A frozen parser drops the marker that stops Ruby 4.1 from copying
          # one, so another Ractor can share it, and Ractor.make_shareable
          # calls this method before it reads the parser's instance variables
          # (doc/contributors/design/gems/usage_lib.md, "Ractors").
          @no_clone = nil unless frozen?
          super
        end

        private def initialize_copy(_original)
          raise TypeError, "can't copy #{self.class}"
        end

        private def usable!
          raise IOError, "#{self.class} consumed by #{@consumed_by}" if @consumed_by
        end

        private def changeable!
          usable!
          raise FrozenError.new("can't modify frozen #{self.class}", receiver: self) if frozen?
        end

        private def run(input, mode, name)
          usable!
          words = Arguments.strings(input)
          @consumed_by = name unless frozen?
          answer = Native.parse(@spec, @env, @mount_outputs, @run_commands, words, mode)
          raise Refused, answer[1] if answer[0] == :refused

          Arguments.settle(_ = answer)
        end
      end

      def self.parse(spec, input)
        Parser.new(spec).parse(input)
      end

      def self.parse_partial(spec, input)
        Parse.__send__(:partial, spec, input, :parse_partial)
      end

      def self.parse_partial_for_completion(spec, input)
        Parse.__send__(:partial, spec, input, :parse_partial_for_completion)
      end

      private_class_method def self.partial(spec, input, mode)
        raise TypeError, "wrong argument type #{spec.class} (expected Ferro::UsageLib::Spec)" unless spec.is_a?(Spec)

        Arguments.settle(_ = Native.parse(spec, nil, nil, true, Arguments.strings(input), mode))
      end

      def self.multicall_basename(argv0)
        Native.multicall_basename(Arguments.string(argv0))
      end

      def self.multicall_applet(argv0, name, bin)
        Native.multicall_applet(Arguments.string(argv0), Arguments.string(name), bin && Arguments.string(bin))
      end

      def self.available_flags(chain)
        Native.available_flags(Array(chain))
      end
    end

    Parser = Parse::Parser

    def self.parse(spec, input)
      Parse.parse(spec, input)
    end

    def self.available_flags(chain)
      Parse.available_flags(chain)
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
