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

    # A unified error type for anything time raises.
    #
    # time reports each kind of failure with its own type: a component out
    # of range, a parse that went wrong, a format description that does not
    # parse. Its +Error+ enum holds any of them, for code that does not care
    # which.
    #
    # In Ruby each of those types is a class under this one, so
    # <tt>rescue Ferro::Time::Error</tt> catches everything time raises,
    # and <tt>rescue Ferro::Time::Error::Parse</tt> only failed parses. An
    # error type that is itself an enum has a subclass per variant, nested
    # as Rust nests them (plan 007, decision 14). Every message is time's
    # +Display+ text.
    #
    # A panic inside time that the gem did not foresee raises this class
    # itself, with <tt>time panicked: ...</tt>, which would otherwise end
    # the Ruby process. The inputs time is known to panic on raise
    # +RangeError+ with time's message before time runs.
    #
    # Because the classes nest as Rust's enums do, one failure can reach
    # Ruby as more than one class: a component out of range is
    # Error::ComponentRange from a constructor, but
    # Error::Parse::TryFromParsed::ComponentRange from a parse. time's
    # +From+ and +TryFrom+ conversions between its error types relate
    # them (ComponentRange.try_from, TryFromParsed.try_from,
    # ParseFromDescription.try_from, Parse.from, Format.from,
    # TryFromParsed.from), and #source names the error one holds.
    #
    # Mirrors time's +Error+ (<tt>src/error/mod.rs:40-132</tt>).
    #
    # === Examples
    #
    #   begin
    #     Ferro::Time::Date.from_ordinal_date(2019, 366)
    #   rescue Ferro::Time::Error => e
    #     e.message # => "ordinal was not in range"
    #   end
    class Error < StandardError
      # Creates the error with +message+.
      #
      # [message] String, or +nil+ for the class name.
      def initialize(message = nil)
        super
      end

      # Raises NoMethodError, worded as Ruby words a missing class method,
      # unless the receiver is +owner+. time's conversions exist on the
      # enum type only, never on a variant, so a variant class, which
      # inherits the method here, refuses it.
      def self.refuse_unless_enum(owner, name)
        return if equal?(owner)

        raise NoMethodError.new("undefined method '#{name}' for class '#{self}'", name, receiver: self) # steep:ignore ArgumentTypeMismatch
      end
      private_class_method :refuse_unless_enum

      # The error this one holds, as its own top-level class, or +nil+
      # when it holds none. Mirrors time's <tt>Error::source</tt>
      # (<tt>src/error/mod.rs:109-132</tt>, <tt>format.rs:82-91</tt>,
      # <tt>parse.rs:41-51</tt>, <tt>try_from_parsed.rs:50-58</tt>).
      #
      # Error::Format::ComponentRange and
      # Error::TryFromParsed::ComponentRange hold an Error::ComponentRange,
      # and each error under Error::Parse holds its twin under
      # Error::TryFromParsed or Error::ParseFromDescription; each answers a
      # new error each call. Every other error answers +nil+. A direct
      # variant of +Error+, such as Error::ComponentRange, is one class for
      # Rust's variant and the type it holds (plan 007, decision 14), so it
      # answers +nil+, the type's own source, where Rust's
      # <tt>Error::ComponentRange(e).source()</tt> would answer +e+.
      # Error::Format::StdIo answers the I/O error it holds.
      #
      # === Example
      #
      #   begin
      #     Ferro::Time::Date.parse("2019-02-30", Ferro::Time::FormatDescription::WellKnown::Iso8601::DATE)
      #   rescue Ferro::Time::Error::Parse => e
      #     e.source.class # => Ferro::Time::Error::TryFromParsed::ComponentRange
      #     e.source.source.class # => Ferro::Time::Error::ComponentRange
      #   end
      def source
        nil
      end

      # time's +Debug+ text for the error value this exception stands for,
      # formatted by Rust, or +nil+ when no time value stands behind it.
      #
      # Logging +inspect+ shows Ruby's view of an exception; a bug report
      # against time, or a comparison with what a Rust program printed,
      # needs time's own text. A class and its fields name exactly one time
      # value, the type the class stands for, as #source answers it, so an
      # error raised by time, built in Ruby, or derived through #source and
      # the conversions all answer alike: Error::ComponentRange gives
      # <tt>ComponentRange { name: "day", is_conditional: true }</tt>, and
      # Error::Parse::TryFromParsed::ComponentRange wraps it as time's
      # +Parse+ does. A message given to +new+ is no part of the value.
      #
      # +nil+ for this class itself, which the gem raises for a panic; for
      # Error::Format, Error::Parse, and the other enums' own classes, which
      # hold a variant this gem predates; for Error::Format::StdIo, whose
      # <tt>std::io::Error</tt>'s +Debug+ no Ruby error carries; and for fields of a
      # type no time value holds. Mirrors time's derived +Debug+ on each
      # error type (<tt>src/error/*.rs</tt>;
      # doc/contributors/design/translation.md).
      #
      # === Example
      #
      #   begin
      #     Ferro::Time::Date.from_calendar_date(2019, Ferro::Time::Month::February, 29)
      #   rescue Ferro::Time::Error => e
      #     e.debug # => "ComponentRange { name: \"day\", is_conditional: true }"
      #   end
      def debug
        Native.error_debug(Error.__send__(:debug_path, self.class), debug_fields)
      end

      # The path under Ferro::Time of the nearest class of the gem's own
      # that +klass+ is, so a subclass answers as the class it extends.
      def self.debug_path(klass)
        ours = klass.ancestors.find { |ancestor| ancestor.is_a?(Class) && ancestor.name.to_s.start_with?("Ferro::Time::Error") }
        ours.to_s.delete_prefix("Ferro::Time::")
      end
      private_class_method :debug_path

      # The fields time's value holds, as +new+ takes them.
      private def debug_fields
        []
      end

      # Whether +other+ is the same time error value, as time's derived
      # +PartialEq+ says: an error of the same time type, holding the same
      # fields, wherever each was raised and whatever its message.
      #
      # time derives +PartialEq+ on every error type but +Error+ and
      # +Format+ (<tt>src/error/*.rs</tt>). So an Error::ComponentRange,
      # an Error::Parse::TryFromParsed::ComponentRange, or any other class
      # under ConversionRange, ComponentRange, DifferentVariant,
      # InvalidVariant, IndeterminateOffset, ParseFromDescription,
      # TryFromParsed, Parse, or InvalidFormatDescription compares by
      # value. This class itself, Error::Format and its variants, and an
      # error with no time value behind it (#debug answers +nil+) keep
      # Ruby's <tt>Exception#==</tt>, which compares the class, the
      # message, and the backtrace. Only Error::ComponentRange derives
      # +Hash+ as well, so only it is <tt>eql?</tt> to an equal error.
      #
      # [other] Object.
      #
      # === Example
      #
      #   first = begin
      #     Ferro::Time::Date.from_calendar_date(2019, Ferro::Time::Month::February, 29)
      #   rescue Ferro::Time::Error::ComponentRange => e
      #     e
      #   end
      #   first == Ferro::Time::Error::ComponentRange.new("day", true) # => true
      def ==(other)
        own = Error.__send__(:compared, self) && debug
        return super unless own

        other.is_a?(Error) && Error.__send__(:debug_path, other.class) == Error.__send__(:debug_path, self.class) &&
          other.debug == own
      end

      # Whether +error+'s class stands for a time type that derives
      # +PartialEq+.
      def self.compared(error)
        COMPARED.any? { |klass| error.is_a?(klass) }
      end
      private_class_method :compared

      # An error type indicating that a conversion failed because the
      # target type could not store the initial value.
      #
      # Mirrors time's <tt>error::ConversionRange</tt>
      # (<tt>src/error/conversion_range.rs</tt>). Its only sources are
      # time's conversions with std's +Duration+: SignedDuration.try_from
      # raises it for seconds past a 64-bit signed integer, and
      # SignedDuration#to_r for a negative duration, which no std
      # +Duration+ holds (<tt>src/signed_duration.rs:1423-1455</tt>).
      #
      # === Example
      #
      #   Ferro::Time::Error::ConversionRange.new.message # => "Source value is out of range for the target type"
      #
      #   (-Ferro::Time::Duration::SECOND).to_r
      #   # raises Ferro::Time::Error::ConversionRange: Source value is out of range for the target type
      class ConversionRange < Error
        # Creates the error, with time's message by default.
        #
        # [message] String, or +nil+ for time's.
        def initialize(message = nil)
          super(message || "Source value is out of range for the target type")
        end
      end

      # An error type indicating that a component provided to a method was
      # out of range, causing a failure.
      #
      # A day of 32, an hour of 24, February 29 of a common year: time
      # names the component and says whether it could have been valid had
      # other components been different. The message is time's,
      # <tt>"day was not in range"</tt>.
      #
      # Mirrors time's <tt>error::ComponentRange</tt>
      # (<tt>src/error/component_range.rs:6-57</tt>).
      #
      # === Example
      #
      #   begin
      #     Ferro::Time::Date.from_calendar_date(2019, Ferro::Time::Month::February, 29)
      #   rescue Ferro::Time::Error::ComponentRange => e
      #     [e.name, e.is_conditional] # => ["day", true]
      #   end
      class ComponentRange < Error
        # The ComponentRange +error+ holds: +error+ itself, or a new one
        # with the name and conditionality of an
        # Error::Format::ComponentRange or
        # Error::TryFromParsed::ComponentRange. Any other Error raises
        # DifferentVariant, and anything else +TypeError+.
        #
        # Mirrors time's <tt>TryFrom<Error></tt>, <tt>TryFrom<Format></tt>,
        # and <tt>TryFrom<TryFromParsed></tt> for +ComponentRange+
        # (<tt>src/error/component_range.rs:66-76</tt>,
        # <tt>format.rs:58-68</tt>, <tt>try_from_parsed.rs:38-48</tt>). A
        # Ruby error is both its Rust type and the +Error+ variant that
        # holds it, so a nested ComponentRange converts from its own type,
        # which succeeds, rather than as an +Error+, which would not.
        #
        # [error] Error.
        #
        # === Example
        #
        #   held = Ferro::Time::Error::TryFromParsed::ComponentRange.new("day", true)
        #   Ferro::Time::Error::ComponentRange.try_from(held).message # => "day was not in range"
        def self.try_from(error)
          case error
          when ComponentRange then error
          when Format::ComponentRange, TryFromParsed::ComponentRange then error.source
          when Error then raise DifferentVariant
          else raise TypeError, "no implicit conversion of #{error.class} into Ferro::Time::Error"
          end
        end

        # The name of the component whose value was out of range.
        attr_reader :name

        # Whether the value's permitted range is conditional, i.e. whether
        # an input with this value could have succeeded if the values of
        # other components were different.
        attr_reader :is_conditional

        # Creates the error for the component +name+.
        #
        # [name] String.
        # [is_conditional] +true+ or +false+.
        def initialize(name, is_conditional)
          @name = name
          @is_conditional = is_conditional
          super("#{name} was not in range")
        end

        # Whether +other+ is an equal ComponentRange, as #== says. time
        # derives +Hash+ on ComponentRange, the only error type it does,
        # so an equal one is also the same Hash key.
        #
        # [other] Object.
        def eql?(other)
          self == other
        end

        # A hash of the value, the same for every equal ComponentRange, as
        # time's derived +Hash+ is.
        def hash
          [Error.__send__(:debug_path, self.class), debug].hash
        end

        # The fields time's value holds, as +new+ takes them.
        private def debug_fields
          [@name, @is_conditional]
        end
      end

      # The system's UTC offset could not be determined at the given
      # datetime.
      #
      # Mirrors time's <tt>error::IndeterminateOffset</tt>
      # (<tt>src/error/indeterminate_offset.rs</tt>).
      #
      # === Example
      #
      #   Ferro::Time::Error::IndeterminateOffset.new.message # => "The system's UTC offset could not be determined"
      class IndeterminateOffset < Error
        # Creates the error, with time's message by default.
        #
        # [message] String, or +nil+ for time's.
        def initialize(message = nil)
          super(message || "The system's UTC offset could not be determined")
        end
      end

      # An error type indicating that a +TryFrom+ call failed because the
      # original value was of a different variant.
      #
      # Mirrors time's <tt>error::DifferentVariant</tt>
      # (<tt>src/error/different_variant.rs</tt>). Raised by
      # FormatDescription::Component.try_from for a format item that is not
      # a component, and by the conversions between time's error types
      # (ComponentRange.try_from, TryFromParsed.try_from,
      # ParseFromDescription.try_from) for an error of another variant.
      #
      # === Example
      #
      #   Ferro::Time::Error::DifferentVariant.new.message # => "value was of a different variant than required"
      class DifferentVariant < Error
        # Creates the error, with time's message by default.
        #
        # [message] String, or +nil+ for time's.
        def initialize(message = nil)
          super(message || "value was of a different variant than required")
        end
      end

      # An error type indicating that a +FromStr+ call failed because the
      # value was not a valid variant.
      #
      # Mirrors time's <tt>error::InvalidVariant</tt>
      # (<tt>src/error/invalid_variant.rs</tt>).
      #
      # === Example
      #
      #   Ferro::Time::Month.from_str("Smarch") # raises Ferro::Time::Error::InvalidVariant
      class InvalidVariant < Error
        # Creates the error, with time's message by default.
        #
        # [message] String, or +nil+ for time's.
        def initialize(message = nil)
          super(message || "value was not a valid variant")
        end
      end

      # An error occurred when formatting.
      #
      # Each variant is a subclass, and a variant a later time adds raises
      # this class with time's text, since the enum is non-exhaustive.
      # The gem never raises +StdIo+ itself: it formats into Strings, which
      # never fail to write.
      #
      # Mirrors time's <tt>error::Format</tt> (<tt>src/error/format.rs</tt>).
      #
      # === Example
      #
      #   hour = Ferro::Time::FormatDescription.parse_owned(3, "[hour]")
      #   Ferro::Time::Date::MIN.format(hour) # raises Ferro::Time::Error::Format::InsufficientTypeInformation
      class Format < Error
        # The Format variant that holds +error+: an
        # Error::Format::ComponentRange with the name and conditionality of
        # an Error::ComponentRange, or an Error::Format::StdIo holding one of
        # Ruby's I/O errors, an +IOError+ or a +SystemCallError+, which stand
        # for Rust's <tt>std::io::Error</tt> (plan 027, decision 7).
        # Anything else raises +TypeError+.
        #
        # Mirrors time's <tt>From<ComponentRange> for Format</tt> and
        # <tt>From<std::io::Error> for Format</tt>
        # (<tt>src/error/format.rs:44-56</tt>).
        #
        # [error] Error::ComponentRange, IOError, or SystemCallError.
        #
        # === Example
        #
        #   range = Ferro::Time::Error::ComponentRange.new("hour", false)
        #   Ferro::Time::Error::Format.from(range).class # => Ferro::Time::Error::Format::ComponentRange
        #   Ferro::Time::Error::Format.from(Errno::EPIPE.new).source.class # => Errno::EPIPE
        def self.from(error)
          refuse_unless_enum(Format, :from)
          case error
          when Error::ComponentRange then ComponentRange.new(error.name, error.is_conditional)
          when IOError, SystemCallError then StdIo.new(error)
          else raise TypeError, "no implicit conversion of #{error.class} into Ferro::Time::Error::ComponentRange"
          end
        end

        # The I/O error +format+ holds, as <tt>TryFrom<Format> for
        # std::io::Error</tt> answers it, when it is a kind of +expected+.
        # Raises Error::DifferentVariant for another variant, and
        # +TypeError+ for a StdIo holding the other of Ruby's two I/O
        # error classes. Private to the gem: IoErrorConversion calls it.
        def self.io_error(format, expected)
          raise TypeError, "no implicit conversion of #{format.class} into Ferro::Time::Error::Format" unless format.is_a?(Format)
          raise DifferentVariant unless format.is_a?(StdIo)

          held = format.source
          raise TypeError, "no implicit conversion of #{held.class} into #{expected}" unless held.is_a?(expected)

          held
        end
        private_class_method :io_error

        # The type being formatted does not contain sufficient information
        # to format a component.
        #
        # === Example
        #
        #   Ferro::Time::Error::Format::InsufficientTypeInformation.new.message
        #   # => "The type being formatted does not contain sufficient information to format a component."
        class InsufficientTypeInformation < Format
          # Creates the error, with time's message by default.
          #
          # [message] String, or +nil+ for time's.
          def initialize(message = nil)
            super(message ||
              "The type being formatted does not contain sufficient information to format a component.")
          end
        end

        # The component named has a value that cannot be formatted into the
        # requested format. This variant is only returned when using
        # well-known formats.
        #
        # === Example
        #
        #   Ferro::Time::Error::Format::InvalidComponent.new("year").message
        #   # => "The year component cannot be formatted into the requested format."
        class InvalidComponent < Format
          # Creates the error for +component+.
          #
          # [component] String, the name of the component.
          def initialize(component)
            @component = component
            super("The #{component} component cannot be formatted into the requested format.")
          end

          # The fields time's value holds, as +new+ takes them.
          private def debug_fields
            [@component]
          end

          # The variant's one field, the component's name, positional as Rust leaves it
          # (doc/contributors/design/translation.md), so <tt>in
          # InvalidComponent[name]</tt> reads as Rust's pattern does.
          def deconstruct
            [@component]
          end

          # The variant's fields as an Array, as #deconstruct gives them.
          def to_a
            deconstruct
          end
        end

        # A component provided was out of range.
        #
        # === Example
        #
        #   Ferro::Time::Error::Format::ComponentRange.new("year", false).to_a.first.name # => "year"
        class ComponentRange < Format
          # Creates the error for the component +name+.
          #
          # [name] String.
          # [is_conditional] +true+ or +false+.
          def initialize(name, is_conditional)
            @name = name
            @is_conditional = is_conditional
            super("#{name} was not in range")
          end

          # The fields time's value holds, as +new+ takes them.
          private def debug_fields
            [@name, @is_conditional]
          end

          # The Error::ComponentRange this holds, as time's
          # <tt>Format::source</tt> answers it (<tt>src/error/format.rs:82-91</tt>).
          #
          # === Example
          #
          #   Ferro::Time::Error::Format::ComponentRange.new("year", false).source.class
          #   # => Ferro::Time::Error::ComponentRange
          def source
            Error::ComponentRange.new(@name, @is_conditional)
          end

          # The variant's one field, the Error::ComponentRange it holds, as
          # #source answers it: positional as Rust leaves it
          # (doc/contributors/design/translation.md), so <tt>in
          # ComponentRange[range]</tt> reads as Rust's pattern does. time
          # names no field of its own here; the name and conditionality are
          # the held range's.
          def deconstruct
            [source]
          end

          # The variant's fields as an Array, as #deconstruct gives them.
          def to_a
            deconstruct
          end
        end

        # A value of <tt>std::io::Error</tt> was returned internally.
        #
        # Ruby's +IOError+ and +SystemCallError+ stand for Rust's
        # <tt>std::io::Error</tt>, and this holds one, positional as Rust's
        # tuple variant does: #to_a, #deconstruct, and #source answer it,
        # and its message is the held error's, where time's +Display+ writes
        # the <tt>io::Error</tt>'s. The two differ for a +SystemCallError+:
        # Rust writes <tt>Broken pipe (os error 32)</tt> where Ruby's
        # message is <tt>Broken pipe</tt>. The code Rust appends is the
        # system's own, which on Windows is not the C +errno+ a Ruby
        # +SystemCallError+ carries. A String given to +new+, as +raise+
        # passes one, is the message of a new +IOError+ it holds, as
        # <tt>io::Error::other</tt> makes one from a message. #debug answers
        # +nil+: Rust's +Debug+ of an <tt>io::Error</tt> names its kind and
        # the system's code, which no Ruby I/O error carries on every
        # system. The gem formats into Strings, which never fail to write, so
        # it never raises one itself (plan 007, decision 11; plan 027,
        # decision 7).
        #
        # === Example
        #
        #   error = Ferro::Time::Error::Format::StdIo.new(Errno::EPIPE.new)
        #   error.message # => "Broken pipe"
        #   error.source.class # => Errno::EPIPE
        #   Ferro::Time::Error::Format::StdIo.new("closed stream").source.class # => IOError
        class StdIo < Format
          # Creates the error holding +error+.
          #
          # [error] IOError or SystemCallError, or a String, the message of
          #         a new IOError.
          def initialize(error = nil)
            error = IOError.new(error) if error.nil? || error.is_a?(String)
            unless error.is_a?(IOError) || error.is_a?(SystemCallError)
              raise TypeError, "no implicit conversion of #{error.class} into IOError or SystemCallError"
            end

            @error = error
            super(error.message)
          end

          # The I/O error this holds, as time's <tt>Format::source</tt>
          # answers it (<tt>src/error/format.rs:82-91</tt>).
          def source
            @error
          end

          # The variant's one field, the I/O error, positional as Rust
          # leaves it (doc/contributors/design/translation.md), so <tt>in
          # StdIo[error]</tt> reads as Rust's pattern does.
          def deconstruct
            [@error]
          end

          # The variant's fields as an Array, as #deconstruct gives them.
          def to_a
            deconstruct
          end
        end

        # time's <tt>TryFrom<Format> for std::io::Error</tt>, on Ruby's
        # two I/O error classes, as a refinement (plan 027, decisions 4
        # and 7): under +using+, <tt>IOError.try_from(format)</tt> and
        # <tt>SystemCallError.try_from(format)</tt> answer the error an
        # Error::Format::StdIo holds. Another variant raises
        # Error::DifferentVariant, and a StdIo holding the other class
        # raises +TypeError+, since one Rust type stands for two Ruby
        # classes. Outside the scope, neither class has +try_from+.
        #
        # Mirrors time's <tt>TryFrom<Format> for std::io::Error</tt>
        # (<tt>src/error/format.rs:70-80</tt>).
        #
        # === Example
        #
        #   using Ferro::Time::Error::Format::IoErrorConversion
        #
        #   format = Ferro::Time::Error::Format.from(Errno::EPIPE.new)
        #   SystemCallError.try_from(format).class # => Errno::EPIPE
        #   IOError.try_from(Ferro::Time::Error::Format::InsufficientTypeInformation.new) # raises Ferro::Time::Error::DifferentVariant
        module IoErrorConversion
          refine IOError.singleton_class do
            # The IOError +format+ holds.
            def try_from(format)
              Ferro::Time::Error::Format.__send__(:io_error, format, self)
            end
          end

          refine SystemCallError.singleton_class do
            # The SystemCallError +format+ holds.
            def try_from(format)
              Ferro::Time::Error::Format.__send__(:io_error, format, self)
            end
          end
        end
      end

      # An error that occurred while parsing the input into time's
      # +Parsed+ struct.
      #
      # time raises it inside Error::Parse, as
      # Error::Parse::ParseFromDescription and its subclasses; on its own it
      # comes from Parsing::Parsed's methods (plan 009, decision 16).
      #
      # Mirrors time's <tt>error::ParseFromDescription</tt>
      # (<tt>src/error/parse_from_description.rs</tt>).
      #
      # === Example
      #
      #   Ferro::Time::Error::ParseFromDescription::InvalidComponent.new("year").message
      #   # => "the 'year' component could not be parsed"
      class ParseFromDescription < Error
        # The ParseFromDescription +error+ holds: +error+ itself, or the
        # twin of an Error::Parse::ParseFromDescription, the same variant
        # with the same fields. Any other Error raises DifferentVariant,
        # and anything else +TypeError+.
        #
        # Mirrors time's <tt>TryFrom<Error></tt> and <tt>TryFrom<Parse></tt>
        # for +ParseFromDescription+
        # (<tt>src/error/parse_from_description.rs:45-55</tt>,
        # <tt>parse.rs:79-89</tt>).
        #
        # [error] Error.
        #
        # === Example
        #
        #   held = Ferro::Time::Error::Parse::ParseFromDescription::InvalidComponent.new("year")
        #   Ferro::Time::Error::ParseFromDescription.try_from(held).class
        #   # => Ferro::Time::Error::ParseFromDescription::InvalidComponent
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

        # A string literal was not what was expected.
        #
        # === Example
        #
        #   Ferro::Time::Error::ParseFromDescription::InvalidLiteral.new.message # => "a character literal was not valid"
        class InvalidLiteral < ParseFromDescription
          # Creates the error, with time's message by default.
          #
          # [message] String, or +nil+ for time's.
          def initialize(message = nil)
            super(message || "a character literal was not valid")
          end
        end

        # A dynamic component was not valid.
        #
        # === Example
        #
        #   Ferro::Time::Error::ParseFromDescription::InvalidComponent.new("year").to_a # => ["year"]
        class InvalidComponent < ParseFromDescription
          # Creates the error for the component +name+.
          #
          # [name] String, the name of the component.
          def initialize(name)
            @name = name
            super("the '#{name}' component could not be parsed")
          end

          # The fields time's value holds, as +new+ takes them.
          private def debug_fields
            [@name]
          end

          # The variant's one field, the component's name, positional as Rust leaves it
          # (doc/contributors/design/translation.md), so <tt>in
          # InvalidComponent[name]</tt> reads as Rust's pattern does.
          def deconstruct
            [@name]
          end

          # The variant's fields as an Array, as #deconstruct gives them.
          def to_a
            deconstruct
          end
        end

        # The input was expected to have ended, but there are characters
        # that remain.
        #
        # === Example
        #
        #   Ferro::Time::Error::ParseFromDescription::UnexpectedTrailingCharacters.new.message
        #   # => "unexpected trailing characters; the end of input was expected"
        class UnexpectedTrailingCharacters < ParseFromDescription
          # Creates the error, with time's message by default.
          #
          # [message] String, or +nil+ for time's.
          def initialize(message = nil)
            super(message || "unexpected trailing characters; the end of input was expected")
          end
        end
      end

      # An error that occurred when converting time's +Parsed+ struct to
      # another type.
      #
      # time raises it inside Error::Parse, as Error::Parse::TryFromParsed
      # and its subclasses; on its own it comes from +try_from+ a
      # Parsing::Parsed (plan 009, decision 16).
      #
      # Mirrors time's <tt>error::TryFromParsed</tt>
      # (<tt>src/error/try_from_parsed.rs</tt>).
      #
      # === Example
      #
      #   Ferro::Time::Error::TryFromParsed::ComponentRange.new("hour", false).message # => "hour was not in range"
      class TryFromParsed < Error
        # The TryFromParsed +error+ holds: +error+ itself, or the twin of an
        # Error::Parse::TryFromParsed, the same variant with the same
        # fields. Any other Error raises DifferentVariant, and anything
        # else +TypeError+.
        #
        # Mirrors time's <tt>TryFrom<Error></tt> and <tt>TryFrom<Parse></tt>
        # for +TryFromParsed+ (<tt>src/error/try_from_parsed.rs:67-77</tt>,
        # <tt>parse.rs:60-70</tt>).
        #
        # [error] Error.
        #
        # === Example
        #
        #   begin
        #     Ferro::Time::Date.parse("2021-02-30", Ferro::Time::FormatDescription.parse_owned(3, "[year]-[month]-[day]"))
        #   rescue Ferro::Time::Error::Parse => e
        #     Ferro::Time::Error::TryFromParsed.try_from(e).class # => Ferro::Time::Error::TryFromParsed::ComponentRange
        #   end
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

        # An Error::TryFromParsed::ComponentRange with the name and
        # conditionality of +component_range+. Anything else raises
        # +TypeError+.
        #
        # Mirrors time's <tt>From<ComponentRange> for TryFromParsed</tt>
        # (<tt>src/error/try_from_parsed.rs:31-36</tt>).
        #
        # [component_range] Error::ComponentRange.
        #
        # === Example
        #
        #   range = Ferro::Time::Error::ComponentRange.new("hour", false)
        #   Ferro::Time::Error::TryFromParsed.from(range).class # => Ferro::Time::Error::TryFromParsed::ComponentRange
        def self.from(component_range)
          refuse_unless_enum(TryFromParsed, :from)
          unless component_range.is_a?(Error::ComponentRange)
            raise TypeError, "no implicit conversion of #{component_range.class} into Ferro::Time::Error::ComponentRange"
          end

          ComponentRange.new(component_range.name, component_range.is_conditional)
        end

        # The +Parsed+ struct did not include enough information to
        # construct the type.
        #
        # === Example
        #
        #   Ferro::Time::Error::TryFromParsed::InsufficientInformation.new.message
        #   # => "the `Parsed` struct did not include enough information to construct the type"
        class InsufficientInformation < TryFromParsed
          # Creates the error, with time's message by default.
          #
          # [message] String, or +nil+ for time's.
          def initialize(message = nil)
            super(message || "the `Parsed` struct did not include enough information to construct the type")
          end
        end

        # Some component contained an invalid value for the type.
        #
        # === Example
        #
        #   Ferro::Time::Error::TryFromParsed::ComponentRange.new("hour", false).to_a.first.name # => "hour"
        class ComponentRange < TryFromParsed
          # Creates the error for the component +name+.
          #
          # [name] String.
          # [is_conditional] +true+ or +false+.
          def initialize(name, is_conditional)
            @name = name
            @is_conditional = is_conditional
            super("#{name} was not in range")
          end

          # The fields time's value holds, as +new+ takes them.
          private def debug_fields
            [@name, @is_conditional]
          end

          # The Error::ComponentRange this holds, as time's
          # <tt>TryFromParsed::source</tt> answers it
          # (<tt>src/error/try_from_parsed.rs:50-58</tt>).
          #
          # === Example
          #
          #   Ferro::Time::Error::TryFromParsed::ComponentRange.new("hour", false).source.class
          #   # => Ferro::Time::Error::ComponentRange
          def source
            Error::ComponentRange.new(@name, @is_conditional)
          end

          # The variant's one field, the Error::ComponentRange it holds, as
          # #source answers it: positional as Rust leaves it
          # (doc/contributors/design/translation.md), so <tt>in
          # ComponentRange[range]</tt> reads as Rust's pattern does. time
          # names no field of its own here; the name and conditionality are
          # the held range's.
          def deconstruct
            [source]
          end

          # The variant's fields as an Array, as #deconstruct gives them.
          def to_a
            deconstruct
          end
        end
      end

      # An error that occurred at some stage of parsing.
      #
      # Every +parse+ raises one of its leaves: the input did not match the
      # description (Parse::ParseFromDescription's), or it matched but named
      # a value the type cannot hold (Parse::TryFromParsed's). Rescue this
      # class for either.
      #
      # Mirrors time's <tt>error::Parse</tt> (<tt>src/error/parse.rs</tt>).
      # Its deprecated variant, Parse::UnexpectedTrailingCharacters, holds
      # +Infallible+, so its class has no instances.
      #
      # === Example
      #
      #   begin
      #     Ferro::Time::Date.parse("2019-02-30", Ferro::Time::FormatDescription::WellKnown::Iso8601::DATE)
      #   rescue Ferro::Time::Error::Parse => e
      #     e.message # => "day was not in range"
      #   end
      class Parse < Error
        # The Parse variant that holds +error+: the twin under
        # Error::Parse::TryFromParsed of an Error::TryFromParsed, or under
        # Error::Parse::ParseFromDescription of an
        # Error::ParseFromDescription, the same variant with the same
        # fields. An Error::Parse is returned as it is, as Rust's
        # <tt>From<T> for T</tt> does. Anything else raises +TypeError+.
        #
        # Mirrors time's <tt>From<TryFromParsed></tt> and
        # <tt>From<ParseFromDescription></tt> for +Parse+
        # (<tt>src/error/parse.rs:53-58</tt>, <tt>:72-77</tt>).
        #
        # [error] Error::TryFromParsed or Error::ParseFromDescription.
        #
        # === Example
        #
        #   insufficient = Ferro::Time::Error::TryFromParsed::InsufficientInformation.new
        #   Ferro::Time::Error::Parse.from(insufficient).class
        #   # => Ferro::Time::Error::Parse::TryFromParsed::InsufficientInformation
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

        # The input matched the description but described a value the
        # type cannot hold, or not enough of one.
        #
        # === Example
        #
        #   year = Ferro::Time::FormatDescription.parse_owned(3, "[year]")
        #   Ferro::Time::Date.parse("2020", year) # raises Ferro::Time::Error::Parse::TryFromParsed::InsufficientInformation
        class TryFromParsed < Parse
          # The Error::TryFromParsed this holds, the same variant with the
          # same fields, as time's <tt>Parse::source</tt> answers it
          # (<tt>src/error/parse.rs:41-51</tt>).
          #
          # === Example
          #
          #   Ferro::Time::Error::Parse::TryFromParsed::InsufficientInformation.new.source.class
          #   # => Ferro::Time::Error::TryFromParsed::InsufficientInformation
          def source
            Error::TryFromParsed.try_from(self)
          end

          # The variant's one field, the Error::TryFromParsed it holds, as #source
          # answers it: positional as Rust leaves it (doc/contributors/design/translation.md),
          # so <tt>in TryFromParsed[error]</tt> reads as Rust's pattern does.
          #
          # === Example
          #
          #   Ferro::Time::Error::Parse::TryFromParsed::InsufficientInformation.new.to_a.map(&:class)
          #   # => [Ferro::Time::Error::TryFromParsed::InsufficientInformation]
          def deconstruct
            [source]
          end

          # The variant's fields as an Array, as #deconstruct gives them.
          def to_a
            deconstruct
          end

          # The parsed input did not include enough information to
          # construct the type.
          #
          # === Example
          #
          #   Ferro::Time::Error::Parse::TryFromParsed::InsufficientInformation.new.message
          #   # => "the `Parsed` struct did not include enough information to construct the type"
          class InsufficientInformation < TryFromParsed
            # Creates the error, with time's message by default.
            #
            # [message] String, or +nil+ for time's.
            def initialize(message = nil)
              super(message || "the `Parsed` struct did not include enough information to construct the type")
            end
          end

          # Some component contained an invalid value for the type.
          #
          # === Example
          #
          #   Ferro::Time::Date.parse("2019-02-30", Ferro::Time::FormatDescription::WellKnown::Iso8601::DATE)
          #   # raises Ferro::Time::Error::Parse::TryFromParsed::ComponentRange
          class ComponentRange < TryFromParsed
            # Creates the error for the component +name+.
            #
            # [name] String.
            # [is_conditional] +true+ or +false+.
            def initialize(name, is_conditional)
              @name = name
              @is_conditional = is_conditional
              super("#{name} was not in range")
            end

            # The fields time's value holds, as +new+ takes them.
            private def debug_fields
              [@name, @is_conditional]
            end

            # The Error::TryFromParsed::ComponentRange this holds, with the
            # same name and conditionality.
            #
            # === Example
            #
            #   Ferro::Time::Error::Parse::TryFromParsed::ComponentRange.new("day", true).source.to_a.first.name
            #   # => "day"
            def source
              Error::TryFromParsed::ComponentRange.new(@name, @is_conditional)
            end
          end
        end

        # The input did not match the description.
        #
        # === Example
        #
        #   Ferro::Time::Date.parse("x", Ferro::Time::FormatDescription::WellKnown::Iso8601::DATE)
        #   # raises Ferro::Time::Error::Parse::ParseFromDescription::InvalidComponent
        class ParseFromDescription < Parse
          # The Error::ParseFromDescription this holds, the same variant
          # with the same fields, as time's <tt>Parse::source</tt> answers
          # it (<tt>src/error/parse.rs:41-51</tt>).
          #
          # === Example
          #
          #   Ferro::Time::Error::Parse::ParseFromDescription::InvalidComponent.new("year").source.to_a # => ["year"]
          def source
            Error::ParseFromDescription.try_from(self)
          end

          # The variant's one field, the Error::ParseFromDescription it holds, as #source
          # answers it: positional as Rust leaves it (doc/contributors/design/translation.md),
          # so <tt>in ParseFromDescription[error]</tt> reads as Rust's pattern does.
          #
          # === Example
          #
          #   Ferro::Time::Error::Parse::ParseFromDescription::InvalidComponent.new("year").to_a.first.to_a # => ["year"]
          def deconstruct
            [source]
          end

          # The variant's fields as an Array, as #deconstruct gives them.
          def to_a
            deconstruct
          end

          # A string literal was not what was expected.
          #
          # === Example
          #
          #   Ferro::Time::Error::Parse::ParseFromDescription::InvalidLiteral.new.message
          #   # => "a character literal was not valid"
          class InvalidLiteral < ParseFromDescription
            # Creates the error, with time's message by default.
            #
            # [message] String, or +nil+ for time's.
            def initialize(message = nil)
              super(message || "a character literal was not valid")
            end
          end

          # A dynamic component was not valid.
          #
          # === Example
          #
          #   Ferro::Time::Error::Parse::ParseFromDescription::InvalidComponent.new("year").message
          #   # => "the 'year' component could not be parsed"
          class InvalidComponent < ParseFromDescription
            # Creates the error for the component +name+.
            #
            # [name] String, the name of the component.
            def initialize(name)
              @name = name
              super("the '#{name}' component could not be parsed")
            end

            # The fields time's value holds, as +new+ takes them.
            private def debug_fields
              [@name]
            end

            # The Error::ParseFromDescription::InvalidComponent this holds,
            # naming the same component.
            #
            # === Example
            #
            #   Ferro::Time::Error::Parse::ParseFromDescription::InvalidComponent.new("year").source.to_a # => ["year"]
            def source
              Error::ParseFromDescription::InvalidComponent.new(@name)
            end
          end

          # The input was expected to have ended, but there are characters
          # that remain.
          #
          # === Example
          #
          #   Ferro::Time::Error::Parse::ParseFromDescription::UnexpectedTrailingCharacters.new.message
          #   # => "unexpected trailing characters; the end of input was expected"
          class UnexpectedTrailingCharacters < ParseFromDescription
            # Creates the error, with time's message by default.
            #
            # [message] String, or +nil+ for time's.
            def initialize(message = nil)
              super(message || "unexpected trailing characters; the end of input was expected")
            end
          end
        end
      end

      # The format description provided was not valid.
      #
      # Each variant is a subclass carrying the fields time names, among
      # them the zero-based byte +index+ where the problem is.
      #
      # Mirrors time's <tt>error::InvalidFormatDescription</tt>
      # (<tt>src/error/invalid_format_description.rs</tt>).
      #
      # === Example
      #
      #   begin
      #     Ferro::Time::FormatDescription.parse_owned(3, "[foo]")
      #   rescue Ferro::Time::Error::InvalidFormatDescription => e
      #     e.message # => "invalid component name `foo` at byte index 1"
      #   end
      class InvalidFormatDescription < Error
        # There was a bracket pair that was opened but not closed.
        #
        # === Example
        #
        #   Ferro::Time::FormatDescription.parse_owned(3, "[foo") # raises Ferro::Time::Error::InvalidFormatDescription::UnclosedOpeningBracket
        class UnclosedOpeningBracket < InvalidFormatDescription
          # The zero-based index of the opening bracket.
          attr_reader :index

          # Creates the error.
          #
          # [index] Integer.
          def initialize(index)
            @index = index
            super("unclosed opening bracket at byte index #{index}")
          end

          # The fields time's value holds, as +new+ takes them.
          private def debug_fields
            [@index]
          end
        end

        # A component name is not valid.
        #
        # === Example
        #
        #   Ferro::Time::FormatDescription.parse_owned(3, "[foo]") # raises Ferro::Time::Error::InvalidFormatDescription::InvalidComponentName
        class InvalidComponentName < InvalidFormatDescription
          # The name of the invalid component name.
          attr_reader :name

          # The zero-based index the component name starts at.
          attr_reader :index

          # Creates the error.
          #
          # [name] String.
          # [index] Integer.
          def initialize(name, index)
            @name = name
            @index = index
            super("invalid component name `#{name}` at byte index #{index}")
          end

          # The fields time's value holds, as +new+ takes them.
          private def debug_fields
            [@name, @index]
          end
        end

        # A modifier is not valid.
        #
        # === Example
        #
        #   Ferro::Time::FormatDescription.parse_owned(3, "[day bar]") # raises Ferro::Time::Error::InvalidFormatDescription::InvalidModifier
        class InvalidModifier < InvalidFormatDescription
          # The value of the invalid modifier.
          attr_reader :value

          # The zero-based index the modifier starts at.
          attr_reader :index

          # Creates the error.
          #
          # [value] String.
          # [index] Integer.
          def initialize(value, index)
            @value = value
            @index = index
            super("invalid modifier `#{value}` at byte index #{index}")
          end

          # The fields time's value holds, as +new+ takes them.
          private def debug_fields
            [@value, @index]
          end
        end

        # A component name is missing.
        #
        # === Example
        #
        #   Ferro::Time::FormatDescription.parse_owned(3, "[]") # raises Ferro::Time::Error::InvalidFormatDescription::MissingComponentName
        class MissingComponentName < InvalidFormatDescription
          # The zero-based index where the component name should start.
          attr_reader :index

          # Creates the error.
          #
          # [index] Integer.
          def initialize(index)
            @index = index
            super("missing component name at byte index #{index}")
          end

          # The fields time's value holds, as +new+ takes them.
          private def debug_fields
            [@index]
          end
        end

        # A required modifier is missing.
        #
        # === Example
        #
        #   Ferro::Time::FormatDescription.parse_owned(3, "[ignore]") # raises Ferro::Time::Error::InvalidFormatDescription::MissingRequiredModifier
        class MissingRequiredModifier < InvalidFormatDescription
          # The name of the modifier that is missing.
          attr_reader :name

          # The zero-based index of the component.
          attr_reader :index

          # Creates the error.
          #
          # [name] String.
          # [index] Integer.
          def initialize(name, index)
            @name = name
            @index = index
            super("missing required modifier `#{name}` for component at byte index #{index}")
          end

          # The fields time's value holds, as +new+ takes them.
          private def debug_fields
            [@name, @index]
          end
        end

        # Something was expected, but not found.
        #
        # === Example
        #
        #   Ferro::Time::Error::InvalidFormatDescription::Expected.new("closing bracket", 3).message
        #   # => "expected closing bracket at byte index 3"
        class Expected < InvalidFormatDescription
          # What was expected to be present, but wasn't.
          attr_reader :what

          # The zero-based index the item was expected to be found at.
          attr_reader :index

          # Creates the error.
          #
          # [what] String.
          # [index] Integer.
          def initialize(what, index)
            @what = what
            @index = index
            super("expected #{what} at byte index #{index}")
          end

          # The fields time's value holds, as +new+ takes them.
          private def debug_fields
            [@what, @index]
          end
        end

        # Certain behavior is not supported in the given context.
        #
        # === Example
        #
        #   Ferro::Time::Error::InvalidFormatDescription::NotSupported.new("x", "", 0).message
        #   # => "x is not supported at byte index 0"
        class NotSupported < InvalidFormatDescription
          # The behavior that is not supported.
          attr_reader :what

          # The context in which the behavior is not supported.
          attr_reader :context

          # The zero-based index the error occurred at.
          attr_reader :index

          # Creates the error. An empty +context+ leaves the context out of
          # the message, as time's +Display+ does.
          #
          # [what] String.
          # [context] String.
          # [index] Integer.
          def initialize(what, context, index)
            @what = what
            @context = context
            @index = index
            super(context.empty? ? "#{what} is not supported at byte index #{index}" :
              "#{what} is not supported in #{context} at byte index #{index}")
          end

          # The fields time's value holds, as +new+ takes them.
          private def debug_fields
            [@what, @context, @index]
          end
        end

        # A modifier was present more than once.
        #
        # === Example
        #
        #   Ferro::Time::FormatDescription.parse_owned(3, "[day padding:zero padding:zero]")
        #   # raises Ferro::Time::Error::InvalidFormatDescription::DuplicateModifier
        class DuplicateModifier < InvalidFormatDescription
          # The name of the modifier that is duplicated.
          attr_reader :name

          # The zero-based index of the second occurrence of the modifier.
          attr_reader :index

          # Creates the error.
          #
          # [name] String.
          # [index] Integer.
          def initialize(name, index)
            @name = name
            @index = index
            super("duplicate modifier `#{name}` at byte index #{index}")
          end

          # The fields time's value holds, as +new+ takes them.
          private def debug_fields
            [@name, @index]
          end
        end

        # A combination of modifiers is not valid.
        #
        # === Example
        #
        #   Ferro::Time::Error::InvalidFormatDescription::InvalidModifierCombination.new("a", "b", 0).message
        #   # => "the `a` modifier is not valid at byte index 0 b"
        class InvalidModifierCombination < InvalidFormatDescription
          # The modifier that is not valid in combination with the other
          # modifiers.
          attr_reader :modifier

          # The context in which the modifier is not valid.
          attr_reader :context

          # The zero-based index the error occurred at.
          attr_reader :index

          # Creates the error.
          #
          # [modifier] String.
          # [context] String.
          # [index] Integer.
          def initialize(modifier, context, index)
            @modifier = modifier
            @context = context
            @index = index
            super("the `#{modifier}` modifier is not valid at byte index #{index} #{context}")
          end

          # The fields time's value holds, as +new+ takes them.
          private def debug_fields
            [@modifier, @context, @index]
          end
        end
      end

      # The classes standing for time's error types that derive
      # +PartialEq+, which #== compares by value. Private to the gem.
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

      # Deprecated since time 0.3.28: "no longer output. moved to the
      # +ParseFromDescription+ variant". time returns
      # Error::ParseFromDescription::UnexpectedTrailingCharacters, or
      # Error::Parse::ParseFromDescription::UnexpectedTrailingCharacters
      # from a parse, in its place.
      #
      # time keeps the variant for code that matches on it, and its one
      # field is +Infallible+, so no value of it exists. The class has no
      # instances, as Ruby's Integer has no +new+: +new+, +exception+,
      # and +allocate+ raise +NoMethodError+, and so +raise+ with it fails,
      # but +rescue+ and <tt>case ... in</tt> name it as Rust matches it
      # (plan 027, decision 2). Naming it warns when Ruby's deprecation
      # warnings are on (<tt>ruby -W:deprecated</tt>).
      #
      # Mirrors time's deprecated <tt>Error::UnexpectedTrailingCharacters</tt>
      # (<tt>src/error/mod.rs:61-71</tt>).
      class UnexpectedTrailingCharacters < Error
        class << self
          undef_method :new, :exception, :allocate
        end
      end

      deprecate_constant :UnexpectedTrailingCharacters

      class Parse
        # Deprecated since time 0.3.28: "no longer output. moved to the
        # +ParseFromDescription+ variant". time raises
        # Error::Parse::ParseFromDescription::UnexpectedTrailingCharacters
        # in its place.
        #
        # Its one field is +Infallible+, so, like
        # Error::UnexpectedTrailingCharacters, the class has no instances
        # (plan 027, decision 2), and naming it warns when Ruby's
        # deprecation warnings are on.
        #
        # Mirrors time's deprecated <tt>Parse::UnexpectedTrailingCharacters</tt>
        # (<tt>src/error/parse.rs:16-26</tt>).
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
