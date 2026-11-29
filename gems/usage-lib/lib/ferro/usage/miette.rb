# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require_relative "error_variant"

module Ferro
  module Usage
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: the miette module of usage-lib 7.4.1,
    #   src/miette.rs:1-176
    #++

    # usage's small diagnostics module, which keeps the names of the miette
    # crate's API so code written against it reads the same.
    #
    # A parse answers Miette::Error, a box holding either a usage error or
    # a message. Miette::SourceSpan and Miette::NamedSource say where in a
    # text an error points.
    #
    # Mirrors usage's +miette+ module (<tt>src/miette.rs</tt>).
    module Miette
      # A failed parse, holding the error it stopped at.
      #
      # Parser#parse and Ferro::Usage.parse raise it, as Rust's return
      # <tt>Result<ParseOutput, miette::Error></tt>. Its message is the
      # crate's text, and #downcast_ref answers the error it holds: an
      # Error::UsageErr when the parse stopped at one, as for a flag no
      # declaration takes, or a MietteError holding a message usage
      # folded several errors into, such as <tt>Missing required arg:
      # <run></tt>. To see each error apart, use Parser#explain.
      #
      # #debug is usage's +Debug+ text, which renders the diagnostic, with
      # the line and a marker under the place, where the error has one.
      #
      # Build one around another error with Error.new, Error.msg, or
      # Error.from, as Rust code does to return its own errors where usage
      # returns this one.
      #
      # Mirrors usage's <tt>miette::Error</tt> (<tt>src/miette.rs:121-176</tt>).
      #
      # === Example
      #
      #   begin
      #     Ferro::Usage::Parser.new(spec).parse(["proof", "--jsn"])
      #   rescue Ferro::Usage::Miette::Error => e
      #     flag = e.downcast_ref(Ferro::Usage::Error::UsageErr::InvalidFlag)
      #     warn "no flag #{flag.token}" if flag
      #   end
      class Error < StandardError
        # An error holding +error+, any exception, as Rust's boxes any
        # <tt>std::error::Error</tt>. Its message is +error+'s, and
        # #downcast_ref answers +error+. Mirrors <tt>Error::new</tt>
        # (<tt>src/miette.rs:125-127</tt>).
        #
        # #debug renders the diagnostic of one of usage's errors, as Rust's
        # does, from the error's fields; for an error whose fields hold no
        # Rust value, such as Error::UsageErr::KdlError, whose KDL error
        # Ruby cannot hold, #debug raises +TypeError+. For any other
        # exception, #debug is its message, then a <tt>Caused by:</tt> line
        # for each exception in its chain of +cause+, Ruby's counterpart of
        # Rust's +source+, which cannot loop: a chain that comes back to an
        # exception it holds, through a +cause+ method that answers one, ends
        # there.
        #
        # [error] Exception.
        def self.new(error)
          raise TypeError, "wrong argument type #{error.class} (expected Exception)" unless error.is_a?(Exception)

          message, debug = Error.__send__(:texts_of, error)
          made = allocate
          made.__send__(:hold, error, debug)
          Exception.instance_method(:initialize).bind_call(made, message)
          made
        end

        # An error holding a MietteError with +message+. Mirrors
        # <tt>Error::msg</tt> (<tt>src/miette.rs:129-131</tt>).
        #
        # [message] String.
        def self.msg(message)
          new(MietteError.new(message))
        end

        # An error holding +error+, an Error::UsageErr, as Error.new does.
        # Mirrors <tt>From<UsageErr> for Error</tt> (<tt>src/miette.rs:172-176</tt>).
        #
        # [error] Error::UsageErr.
        def self.from(error)
          raise TypeError, "wrong argument type #{error.class} (expected Ferro::Usage::Error::UsageErr)" unless
            error.is_a?(Usage::Error::UsageErr)

          new(error)
        end

        # The error this one holds if it is a +klass+, or +nil+. Mirrors
        # usage's <tt>Error::downcast_ref::<T></tt>, the Rust type given as
        # a class: Error::UsageErr, one of its variants, or MietteError.
        #
        # [klass] Class or Module.
        #
        # === Example
        #
        #   e.downcast_ref(Ferro::Usage::Error::UsageErr) # => #<Ferro::Usage::Error::UsageErr::InvalidFlag ...>
        def downcast_ref(klass)
          raise TypeError, "wrong argument type #{klass.class} (expected Module)" unless klass.is_a?(Module)

          @inner if klass === @inner
        end

        # usage's +Debug+ text for this error, formatted by Rust: the
        # rendered diagnostic. +inspect+ stays Ruby's. Raises +TypeError+
        # for an error Error.new built around one of usage's errors whose
        # fields hold no Rust value.
        def debug
          @debug or raise TypeError, "#{@inner.class} has no Rust value for these fields"
        end

        # The +Display+ and +Debug+ texts of an Error holding +error+, the
        # +Debug+ text +nil+ when the native layer cannot make the Rust
        # value: one of usage's errors from its fields, any other from the
        # messages of it and its causes.
        private_class_method def self.texts_of(error)
          if error.class.is_a?(ErrorVariant)
            texts = Native.miette_texts(Arguments.path_of(error.class), error.__send__(:native_fields))
            return texts || [error.message, nil]
          end

          messages = [] #: Array[String]
          seen = {} #: Hash[Exception, bool]
          seen.compare_by_identity
          cause = error #: Exception?
          while cause && !seen.key?(cause)
            seen[cause] = true
            messages << Arguments.string(cause.message)
            cause = cause.cause
          end
          Native.miette_chain_texts(messages)
        end

        # An error the native layer raised, holding +fields+' one error.
        private_class_method def self.from_native(message, debug, fields)
          error = allocate
          inner = _ = fields.first
          error.__send__(:hold, inner && Arguments.failure(inner.drop(1)), debug)
          Exception.instance_method(:initialize).bind_call(error, message)
          error
        end

        # Keeps the inner error and the +Debug+ text.
        private def hold(inner, debug)
          @inner = inner
          @debug = debug.freeze
        end
      end

      # Rust's <tt>miette::Report</tt>, another name for Error.
      Report = Error

      # A message, as usage's diagnostics carry one where no error type
      # fits. Build one with its message, as Rust's <tt>MietteError::new</tt>.
      #
      # Mirrors usage's +MietteError+ (<tt>src/miette.rs:104-119</tt>).
      #
      # === Example
      #
      #   Ferro::Usage::Miette::MietteError.new("bad spec").message # => "bad spec"
      class MietteError < StandardError
        extend ErrorVariant
        include ErrorVariant::Methods

        tuple_fields :text

        # Creates the error from its fields, as Rust builds the variant, with
        # usage's message for them.
        def initialize(text)
          build({ field0: text })
        end
        undef_method :deconstruct, :to_a
      end

      # An Error holding a MietteError with +message+, as usage's
      # <tt>miette!</tt> macro builds one. Mirrors the macro
      # (<tt>src/miette.rs:285-293</tt>), which expands to
      # <tt>Error::msg(format!(...))</tt>, so this is Error.msg under the
      # macro's name. The macro's format string and its arguments are
      # Ruby's own interpolation: give the finished String. The macro's
      # second arm, which takes an error and uses its +to_s+, is the same
      # call with <tt>error.to_s</tt>.
      #
      # === Example
      #
      #   error = Ferro::Usage::Miette.miette("Missing required arg: <#{name}>")
      #   error.message # => "Missing required arg: <run>"
      #
      # [message] String.
      def self.miette(message)
        Error.msg(message)
      end

      # Raises what Miette.miette builds, as usage's <tt>bail!</tt> macro
      # returns it as an +Err+. Mirrors the macro (<tt>src/miette.rs:295-300</tt>),
      # which expands to <tt>return Err(miette!(...))</tt>; Rust's early
      # return is Ruby's +raise+, as the translation of a +Result+ has it.
      #
      # === Example
      #
      #   begin
      #     Ferro::Usage::Miette.bail("stop")
      #   rescue Ferro::Usage::Miette::Error => e
      #     e.message # => "stop"
      #   end
      #
      # [message] String.
      def self.bail(message)
        raise miette(message)
      end

      # A place in a text: an offset and a length, in bytes.
      #
      # A frozen value, as Rust's +Copy+ type is: +dup+ and +clone+ answer
      # the span itself. Spans compare by offset and length.
      #
      # Mirrors usage's +SourceSpan+ (<tt>src/miette.rs:20-55</tt>).
      #
      # === Example
      #
      #   span = Ferro::Usage::Miette::SourceSpan.from([3, 2])
      #   span.offset # => 3
      #   span.len    # => 2
      class SourceSpan
        # A span starting at +offset+, a SourceOffset, +len+ bytes long.
        # Mirrors <tt>SourceSpan::new</tt>.
        #
        # [offset] SourceOffset.
        # [len] Integer.
        def initialize(offset, len)
          raise TypeError, "wrong argument type #{offset.class} (expected Ferro::Usage::Miette::SourceOffset)" unless
            offset.is_a?(SourceOffset)

          @offset = offset.__send__(:value)
          @len = Arguments.usize(len)

          freeze
        end

        # A span from +value+: an Array of an offset and a length, as Rust's
        # <tt>From<(usize, usize)></tt>, or a Range of offsets, as
        # <tt>From<Range<usize>></tt>, whose length is never below zero.
        #
        # [value] <tt>[Integer, Integer]</tt> or Range of Integers.
        def self.from(value)
          case value
          when Range
            first = Arguments.usize(value.begin)
            last = Arguments.usize(value.end) - (value.exclude_end? ? 0 : -1)
            new(SourceOffset.from(first), [last - first, 0].max)
          else
            offset, len = Array(value)
            new(SourceOffset.from(_ = offset), _ = len)
          end
        end

        # The span at offset 0, of length 0, as Rust's derived +Default+.
        def self.default
          from([0, 0])
        end

        # The span the native layer gave, <tt>[:span, offset, len]</tt>.
        private_class_method def self.from_native(field)
          parts = _ = field
          from([parts[1], parts[2]])
        end

        # Where the span starts, in bytes. Mirrors <tt>SourceSpan::offset</tt>.
        def offset
          @offset
        end

        # How many bytes it covers. Mirrors <tt>SourceSpan::len</tt>.
        def len
          @len
        end

        # Whether it covers nothing. Mirrors <tt>SourceSpan::is_empty</tt>.
        def is_empty
          @len.zero?
        end

        # Whether +other+ is a span at the same place, as Rust's derived
        # +PartialEq+ compares.
        def ==(other)
          other.is_a?(SourceSpan) && other.offset == offset && other.len == len
        end
        alias eql? ==

        # A hash code that agrees with #eql?.
        def hash
          [SourceSpan, @offset, @len].hash
        end

        # The span itself: it is frozen and +Copy+.
        def dup
          self
        end

        # The span itself; <tt>freeze: false</tt> raises +ArgumentError+,
        # since the span cannot be unfrozen.
        def clone(freeze: nil)
          raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

          self
        end

        # usage's derived +Debug+ text, formatted by Rust.
        def debug
          Native.span_debug(@offset, @len)
        end
      end

      # An offset into a text, in bytes, which only a SourceSpan reads.
      #
      # A frozen value, as Rust's +Copy+ type is. Rust gives no reader for
      # its number, so neither does Ruby.
      #
      # Mirrors usage's +SourceOffset+ (<tt>src/miette.rs:11-18</tt>).
      class SourceOffset
        private_class_method :new

        # The offset +value+ bytes in. Mirrors <tt>From<usize></tt>.
        #
        # [value] Integer, not below zero.
        def self.from(value)
          new(Arguments.usize(value))
        end

        # The offset 0, as Rust's derived +Default+.
        def self.default
          from(0)
        end

        # Keeps +value+ and freezes the offset.
        def initialize(value)
          @value = value
          freeze
        end

        # Whether +other+ is the same offset.
        def ==(other)
          other.is_a?(SourceOffset) && other.__send__(:value) == @value
        end
        alias eql? ==

        # A hash code that agrees with #eql?.
        def hash
          [SourceOffset, @value].hash
        end

        # The offset itself: it is frozen and +Copy+.
        def dup
          self
        end

        # The offset itself; <tt>freeze: false</tt> raises +ArgumentError+.
        def clone(freeze: nil)
          raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

          self
        end

        # usage's derived +Debug+ text, formatted by Rust.
        def debug
          Native.offset_debug(@value)
        end

        # The number, for SourceSpan.
        private def value
          @value
        end
      end

      # A text with a name, which a SourceSpan points into: the spec an
      # Error::UsageErr::InvalidInput is about.
      #
      # Mirrors usage's <tt>NamedSource<S></tt> for a String source, the
      # only kind usage makes (<tt>src/miette.rs:56-77</tt>).
      class NamedSource
        # A source named +name+, holding +source+. Mirrors
        # <tt>NamedSource::new</tt>, which takes any +Display+ name: Ruby
        # takes its +to_s+.
        #
        # [name] Object.
        # [source] String.
        def initialize(name, source)
          @name = Arguments.string(name.to_s).freeze
          @inner = Arguments.string(source).freeze
          freeze
        end

        # The source's name. Mirrors <tt>NamedSource::name</tt>.
        def name
          @name
        end

        # The text. Mirrors <tt>NamedSource::inner</tt>.
        def inner
          @inner
        end

        # Whether +other+ has the same name and text, as Rust's derived
        # +PartialEq+ compares.
        def ==(other)
          other.is_a?(NamedSource) && other.name == name && other.inner == inner
        end

        # usage's derived +Debug+ text, formatted by Rust.
        def debug
          Native.named_source_debug(@name, @inner)
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
