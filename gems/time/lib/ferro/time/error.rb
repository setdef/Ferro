# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: Jacob Pratt et al.
    # SPDX-SnippetComment: time 0.3.55's error types, their variants, and
    #   their Display texts and docs (src/error/*.rs)
    #++

    class Error < StandardError
      TYPES = %w[
        ComponentRange
        ConversionRange
        DifferentVariant
        Format
        IndeterminateOffset
        InvalidFormatDescription
        InvalidVariant
        Parse
        ParseFromDescription
        TryFromParsed
].freeze
      private_constant :TYPES

      def initialize(message = nil)
        super
      end

      def self.refuse_unless_enum(owner, name)
        return if equal?(owner)

        raise NoMethodError.new("undefined method '#{name}' for class '#{self}'", name, receiver: self) # steep:ignore ArgumentTypeMismatch
      end
      private_class_method :refuse_unless_enum

      def self.as_receiver(error, *fields)
        error.is_a?(self) ? error : __send__(:new, *fields)
      end
      private_class_method :as_receiver

      def self.from(error)
        refuse_unless_enum(Error, :from)
        case error
        when Parse::TryFromParsed, Parse::ParseFromDescription then error.source || error
        when Error then error
        else raise TypeError, "no implicit conversion of #{error.class} into Ferro::Time::Error"
        end
      end

      def source
        nil
      end

      def description
        warn("#{self.class}#description is deprecated: use the Display impl or to_string()", uplevel: 1, category: :deprecated)
        Native.error_description(Error.__send__(:std_type, self.class))
      end

      def self.std_type(klass)
        path = Error.__send__(:debug_path, klass).split("::")
        TYPES.include?(path[1]) ? path.fetch(1) : "Error"
      end
      private_class_method :std_type

      def debug
        Native.error_debug(Error.__send__(:debug_path, self.class), debug_fields)
      end

      def self.debug_path(klass)
        ours = klass.ancestors.find { |ancestor| ancestor.is_a?(Class) && ancestor.name.to_s.start_with?("Ferro::Time::Error") }
        ours.to_s.delete_prefix("Ferro::Time::")
      end
      private_class_method :debug_path

      private def debug_fields
        []
      end

      def ==(other)
        own = Error.__send__(:compared, self) && debug
        return super unless own

        other.is_a?(Error) && Error.__send__(:debug_path, other.class) == Error.__send__(:debug_path, self.class) &&
          other.debug == own
      end

      def self.compared(error)
        COMPARED.any? { |klass| error.is_a?(klass) }
      end
      private_class_method :compared

      class ConversionRange < Error
        def self.try_from(error)
          case error
          when ConversionRange then as_receiver(error, error.message)
          when Error then raise DifferentVariant
          else raise TypeError, "no implicit conversion of #{error.class} into Ferro::Time::Error"
          end
        end

        def initialize(message = nil)
          super(message || "Source value is out of range for the target type")
        end
      end

      class ComponentRange < Error
        def self.try_from(error)
          case error
          when ComponentRange then converted_range(error)
          when Format::ComponentRange, TryFromParsed::ComponentRange then converted_range(error.source)
          when Error then raise DifferentVariant
          else raise TypeError, "no implicit conversion of #{error.class} into Ferro::Time::Error"
          end
        end

        def self.converted_range(range)
          as_receiver(range, range.name, range.is_conditional)
        end
        private_class_method :converted_range

        attr_reader :name

        attr_reader :is_conditional

        def initialize(name, is_conditional)
          @name = Arguments.string(name)
          @is_conditional = Arguments.flag(is_conditional)
          super("#{name} was not in range")
        end

        def eql?(other)
          self == other
        end

        def hash
          [Error.__send__(:debug_path, self.class), debug].hash
        end

        private def debug_fields
          [@name, @is_conditional]
        end
      end

      class IndeterminateOffset < Error
        def self.try_from(error)
          case error
          when IndeterminateOffset then as_receiver(error, error.message)
          when Error then raise DifferentVariant
          else raise TypeError, "no implicit conversion of #{error.class} into Ferro::Time::Error"
          end
        end

        def initialize(message = nil)
          super(message || "The system's UTC offset could not be determined")
        end
      end

      class DifferentVariant < Error
        def self.try_from(error)
          case error
          when DifferentVariant then as_receiver(error, error.message)
          when Error then raise DifferentVariant
          else raise TypeError, "no implicit conversion of #{error.class} into Ferro::Time::Error"
          end
        end

        def initialize(message = nil)
          super(message || "value was of a different variant than required")
        end
      end

      class InvalidVariant < Error
        def self.try_from(error)
          case error
          when InvalidVariant then as_receiver(error, error.message)
          when Error then raise DifferentVariant
          else raise TypeError, "no implicit conversion of #{error.class} into Ferro::Time::Error"
          end
        end

        def initialize(message = nil)
          super(message || "value was not a valid variant")
        end
      end

      class Format < Error
        def self.try_from(error)
          refuse_unless_enum(Format, :try_from)
          case error
          when Format then error
          when Error then raise DifferentVariant
          else raise TypeError, "no implicit conversion of #{error.class} into Ferro::Time::Error"
          end
        end

        def self.from(error)
          refuse_unless_enum(Format, :from)
          case error
          when Error::ComponentRange then ComponentRange.new(error.name, error.is_conditional)
          when IOError, SystemCallError then StdIo.new(error)
          else raise TypeError, "no implicit conversion of #{error.class} into Ferro::Time::Error::ComponentRange"
          end
        end

        def self.io_error(format, expected)
          raise TypeError, "no implicit conversion of #{format.class} into Ferro::Time::Error::Format" unless format.is_a?(Format)
          raise DifferentVariant unless format.is_a?(StdIo)

          held = format.source
          raise TypeError, "no implicit conversion of #{held.class} into #{expected}" unless held.is_a?(expected)

          held
        end
        private_class_method :io_error

        class InsufficientTypeInformation < Format
          def initialize(message = nil)
            super(message ||
              "The type being formatted does not contain sufficient information to format a component.")
          end
        end

        class InvalidComponent < Format
          def initialize(component)
            @component = Arguments.string(component)
            super("The #{component} component cannot be formatted into the requested format.")
          end

          private def debug_fields
            [@component]
          end

          def deconstruct
            [@component]
          end

          def to_a
            deconstruct
          end
        end

        class ComponentRange < Format
          def initialize(name, is_conditional)
            @name = Arguments.string(name)
            @is_conditional = Arguments.flag(is_conditional)
            super("#{name} was not in range")
          end

          private def debug_fields
            [@name, @is_conditional]
          end

          def source
            Error::ComponentRange.new(@name, @is_conditional)
          end

          def deconstruct
            [source]
          end

          def to_a
            deconstruct
          end
        end

        class StdIo < Format
          def initialize(error = nil)
            error = IOError.new(error) if error.nil? || error.is_a?(String)
            unless error.is_a?(IOError) || error.is_a?(SystemCallError)
              raise TypeError, "no implicit conversion of #{error.class} into IOError or SystemCallError"
            end

            @error = error
            super(error.message)
          end

          def source
            @error
          end

          def deconstruct
            [@error]
          end

          def to_a
            deconstruct
          end
        end

        module IoErrorConversion
          refine IOError.singleton_class do
            def try_from(format)
              Ferro::Time::Error::Format.__send__(:io_error, format, self)
            end
          end

          refine SystemCallError.singleton_class do
            def try_from(format)
              Ferro::Time::Error::Format.__send__(:io_error, format, self)
            end
          end
        end
      end

      class ParseFromDescription < Error
        def self.try_from(error)
          refuse_unless_enum(ParseFromDescription, :try_from)
          case error
          when ParseFromDescription then error
          when Parse::ParseFromDescription::InvalidLiteral then InvalidLiteral.new
          when Parse::ParseFromDescription::InvalidComponent then error.source
          when Parse::ParseFromDescription::UnexpectedTrailingCharacters then UnexpectedTrailingCharacters.new
          when Parse::ParseFromDescription then ParseFromDescription.new(error.message)
          when Error then raise DifferentVariant
          else raise TypeError, "no implicit conversion of #{error.class} into Ferro::Time::Error"
          end
        end

        class InvalidLiteral < ParseFromDescription
          def initialize(message = nil)
            super(message || "a character literal was not valid")
          end
        end

        class InvalidComponent < ParseFromDescription
          def initialize(name)
            @name = Arguments.string(name)
            super("the '#{name}' component could not be parsed")
          end

          private def debug_fields
            [@name]
          end

          def deconstruct
            [@name]
          end

          def to_a
            deconstruct
          end
        end

        class UnexpectedTrailingCharacters < ParseFromDescription
          def initialize(message = nil)
            super(message || "unexpected trailing characters; the end of input was expected")
          end
        end
      end

      class TryFromParsed < Error
        def self.try_from(error)
          refuse_unless_enum(TryFromParsed, :try_from)
          case error
          when TryFromParsed then error
          when Parse::TryFromParsed::InsufficientInformation then InsufficientInformation.new
          when Parse::TryFromParsed::ComponentRange then error.source
          when Parse::TryFromParsed then TryFromParsed.new(error.message)
          when Error then raise DifferentVariant
          else raise TypeError, "no implicit conversion of #{error.class} into Ferro::Time::Error"
          end
        end

        def self.from(component_range)
          refuse_unless_enum(TryFromParsed, :from)
          unless component_range.is_a?(Error::ComponentRange)
            raise TypeError, "no implicit conversion of #{component_range.class} into Ferro::Time::Error::ComponentRange"
          end

          ComponentRange.new(component_range.name, component_range.is_conditional)
        end

        class InsufficientInformation < TryFromParsed
          def initialize(message = nil)
            super(message || "the `Parsed` struct did not include enough information to construct the type")
          end
        end

        class ComponentRange < TryFromParsed
          def initialize(name, is_conditional)
            @name = Arguments.string(name)
            @is_conditional = Arguments.flag(is_conditional)
            super("#{name} was not in range")
          end

          private def debug_fields
            [@name, @is_conditional]
          end

          def source
            Error::ComponentRange.new(@name, @is_conditional)
          end

          def deconstruct
            [source]
          end

          def to_a
            deconstruct
          end
        end
      end

      class Parse < Error
        def self.try_from(error)
          refuse_unless_enum(Parse, :try_from)
          case error
          when Parse then error
          when Error::TryFromParsed, Error::ParseFromDescription then from(error)
          when Error then raise DifferentVariant
          else raise TypeError, "no implicit conversion of #{error.class} into Ferro::Time::Error"
          end
        end

        def self.from(error)
          refuse_unless_enum(Parse, :from)
          return error if error.is_a?(Parse)

          case error
          when Error::TryFromParsed::InsufficientInformation then TryFromParsed::InsufficientInformation.new
          when Error::TryFromParsed::ComponentRange
            range = error.source
            TryFromParsed::ComponentRange.new(range.name, range.is_conditional)
          when Error::TryFromParsed then TryFromParsed.new(error.message)
          when Error::ParseFromDescription::InvalidLiteral then ParseFromDescription::InvalidLiteral.new
          when Error::ParseFromDescription::InvalidComponent then ParseFromDescription::InvalidComponent.new(error.deconstruct.first)
          when Error::ParseFromDescription::UnexpectedTrailingCharacters
            ParseFromDescription::UnexpectedTrailingCharacters.new
          when Error::ParseFromDescription then ParseFromDescription.new(error.message)
          else raise TypeError, "no implicit conversion of #{error.class} into Ferro::Time::Error::Parse"
          end
        end

        class TryFromParsed < Parse
          def source
            Error::TryFromParsed.try_from(self)
          end

          def deconstruct
            [source]
          end

          def to_a
            deconstruct
          end

          class InsufficientInformation < TryFromParsed
            def initialize(message = nil)
              super(message || "the `Parsed` struct did not include enough information to construct the type")
            end
          end

          class ComponentRange < TryFromParsed
            def initialize(name, is_conditional)
              @name = Arguments.string(name)
              @is_conditional = Arguments.flag(is_conditional)
              super("#{name} was not in range")
            end

            private def debug_fields
              [@name, @is_conditional]
            end

            def source
              Error::TryFromParsed::ComponentRange.new(@name, @is_conditional)
            end
          end
        end

        class ParseFromDescription < Parse
          def source
            Error::ParseFromDescription.try_from(self)
          end

          def deconstruct
            [source]
          end

          def to_a
            deconstruct
          end

          class InvalidLiteral < ParseFromDescription
            def initialize(message = nil)
              super(message || "a character literal was not valid")
            end
          end

          class InvalidComponent < ParseFromDescription
            def initialize(name)
              @name = Arguments.string(name)
              super("the '#{name}' component could not be parsed")
            end

            private def debug_fields
              [@name]
            end

            def source
              Error::ParseFromDescription::InvalidComponent.new(@name)
            end
          end

          class UnexpectedTrailingCharacters < ParseFromDescription
            def initialize(message = nil)
              super(message || "unexpected trailing characters; the end of input was expected")
            end
          end
        end
      end

      class InvalidFormatDescription < Error
        def self.try_from(error)
          refuse_unless_enum(InvalidFormatDescription, :try_from)
          case error
          when InvalidFormatDescription then error
          when Error then raise DifferentVariant
          else raise TypeError, "no implicit conversion of #{error.class} into Ferro::Time::Error"
          end
        end

        class UnclosedOpeningBracket < InvalidFormatDescription
          attr_reader :index

          def initialize(index)
            @index = Arguments.usize(index)
            super("unclosed opening bracket at byte index #{index}")
          end

          private def debug_fields
            [@index]
          end

          def deconstruct_keys(_keys)
            { index: @index }
          end
        end

        class InvalidComponentName < InvalidFormatDescription
          attr_reader :name

          attr_reader :index

          def initialize(name, index)
            @name = Arguments.string(name)
            @index = Arguments.usize(index)
            super("invalid component name `#{name}` at byte index #{index}")
          end

          private def debug_fields
            [@name, @index]
          end

          def deconstruct_keys(_keys)
            { name: @name, index: @index }
          end
        end

        class InvalidModifier < InvalidFormatDescription
          attr_reader :value

          attr_reader :index

          def initialize(value, index)
            @value = Arguments.string(value)
            @index = Arguments.usize(index)
            super("invalid modifier `#{value}` at byte index #{index}")
          end

          private def debug_fields
            [@value, @index]
          end

          def deconstruct_keys(_keys)
            { value: @value, index: @index }
          end
        end

        class MissingComponentName < InvalidFormatDescription
          attr_reader :index

          def initialize(index)
            @index = Arguments.usize(index)
            super("missing component name at byte index #{index}")
          end

          private def debug_fields
            [@index]
          end

          def deconstruct_keys(_keys)
            { index: @index }
          end
        end

        class MissingRequiredModifier < InvalidFormatDescription
          attr_reader :name

          attr_reader :index

          def initialize(name, index)
            @name = Arguments.string(name)
            @index = Arguments.usize(index)
            super("missing required modifier `#{name}` for component at byte index #{index}")
          end

          private def debug_fields
            [@name, @index]
          end

          def deconstruct_keys(_keys)
            { name: @name, index: @index }
          end
        end

        class Expected < InvalidFormatDescription
          attr_reader :what

          attr_reader :index

          def initialize(what, index)
            @what = Arguments.string(what)
            @index = Arguments.usize(index)
            super("expected #{what} at byte index #{index}")
          end

          private def debug_fields
            [@what, @index]
          end

          def deconstruct_keys(_keys)
            { what: @what, index: @index }
          end
        end

        class NotSupported < InvalidFormatDescription
          attr_reader :what

          attr_reader :context

          attr_reader :index

          def initialize(what, context, index)
            @what = Arguments.string(what)
            @context = Arguments.string(context)
            @index = Arguments.usize(index)
            super(context.empty? ? "#{what} is not supported at byte index #{index}" :
              "#{what} is not supported in #{context} at byte index #{index}")
          end

          private def debug_fields
            [@what, @context, @index]
          end

          def deconstruct_keys(_keys)
            { what: @what, context: @context, index: @index }
          end
        end

        class DuplicateModifier < InvalidFormatDescription
          attr_reader :name

          attr_reader :index

          def initialize(name, index)
            @name = Arguments.string(name)
            @index = Arguments.usize(index)
            super("duplicate modifier `#{name}` at byte index #{index}")
          end

          private def debug_fields
            [@name, @index]
          end

          def deconstruct_keys(_keys)
            { name: @name, index: @index }
          end
        end

        class InvalidModifierCombination < InvalidFormatDescription
          attr_reader :modifier

          attr_reader :context

          attr_reader :index

          def initialize(modifier, context, index)
            @modifier = Arguments.string(modifier)
            @context = Arguments.string(context)
            @index = Arguments.usize(index)
            super("the `#{modifier}` modifier is not valid at byte index #{index} #{context}")
          end

          private def debug_fields
            [@modifier, @context, @index]
          end

          def deconstruct_keys(_keys)
            { modifier: @modifier, context: @context, index: @index }
          end
        end
      end

      COMPARED = [
        ConversionRange,
        ComponentRange,
        DifferentVariant,
        InvalidVariant,
        IndeterminateOffset,
        ParseFromDescription,
        TryFromParsed,
        Parse,
        InvalidFormatDescription,
      ].freeze
      private_constant :COMPARED

      class UnexpectedTrailingCharacters < Error
        class << self
          undef_method :new, :exception, :allocate
        end
      end

      deprecate_constant :UnexpectedTrailingCharacters

      class Parse
        class UnexpectedTrailingCharacters < Parse
          class << self
            undef_method :new, :exception, :allocate
          end
        end

        deprecate_constant :UnexpectedTrailingCharacters
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
