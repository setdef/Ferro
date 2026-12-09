# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    module Arguments # :nodoc:
      NANOSECONDS = 1_000_000_000

      U64_MAX = (2 ** 64) - 1

      LONG_MAX = (1 << (([1].pack("l!").bytesize * 8) - 1)) - 1

      class << self
        def wrap_as(receiver, value)
          return value if receiver.equal?(value.class)

          Native.wrap_as(value, receiver)
        end

        def data_as(receiver, value)
          return value if receiver.equal?(value.class)

          receiver.__send__(:new, **value.to_h)
        end

        def variant_key(registry, klass)
          registry.key(klass) ||
            registry.key(klass.ancestors.find { |ancestor| registry.value?(ancestor) }) ||
            raise(TypeError, "#{klass} is not a variant")
        end

        def month(month)
          raise TypeError, "no implicit conversion of #{month.class} into Ferro::Time::Month" unless month.is_a?(Month)

          month.to_i
        end

        def month_of(number)
          Month.const_get(:ALL).fetch(number - 1)
        end

        def weekday(weekday)
          unless weekday.is_a?(Weekday)
            raise TypeError, "no implicit conversion of #{weekday.class} into Ferro::Time::Weekday"
          end

          weekday.__send__(:days_from_monday)
        end

        def weekday_of(days)
          Weekday.const_get(:ALL).fetch(days)
        end

        def duration(duration)
          unless duration.is_a?(SignedDuration)
            raise TypeError, "no implicit conversion of #{duration.class} into Ferro::Time::SignedDuration"
          end

          duration
        end

        def std_duration(seconds)
          case seconds
          when Float then Native.std_from_secs_f64(seconds)
          when Numeric then (Rational(_ = seconds) * NANOSECONDS).round(half: :even).divmod(NANOSECONDS)
          else raise TypeError, "no implicit conversion of #{seconds.class} into Numeric"
          end
        end

        def std_duration_or_nil(seconds)
          return unless seconds.is_a?(Numeric)

          whole, nanoseconds = std_duration(seconds)
          [whole, nanoseconds] if whole.between?(0, U64_MAX)
        rescue ArgumentError, RangeError
          nil
        end

        def seconds(nanoseconds)
          Rational(nanoseconds, NANOSECONDS)
        end

        def calendar_date(parts)
          year, month, day = parts
          [year, month_of(month), day]
        end

        def iso_week_date(parts)
          year, week, weekday = parts
          [year, week, weekday_of(weekday)]
        end

        def description(description)
          wk = FormatDescription::WellKnown
          case description
          when FormatDescription::BorrowedFormatItem, FormatDescription::OwnedFormatItem, Array then items_description(description)
          when FormatDescription::FormatDescriptionV3 then description
          when wk::Iso8601 then description.__send__(:config).__send__(:settings)
          else
            return :rfc2822 if description.equal?(wk::Rfc2822)
            return :rfc3339 if description.equal?(wk::Rfc3339)
            return wk::Iso8601::DEFAULT.__send__(:config).__send__(:settings) if description.equal?(wk::Iso8601)

            raise TypeError, "no implicit conversion of #{description.inspect} into a format description"
          end
        end

        def items_description(description)
          fd = FormatDescription
          return [:item, encode_item(description)] unless description.is_a?(Array)

          family = description.first.is_a?(fd::BorrowedFormatItem) ? fd::BorrowedFormatItem : fd::OwnedFormatItem
          [:items, items_of(family, description).map { |item| encode_item(item) }]
        end

        def item_of(family, item)
          raise TypeError, "no implicit conversion of #{item.class} into #{family.name}" unless item.is_a?(family)

          _ = item
        end

        def items_of(family, items)
          raise TypeError, "no implicit conversion of #{items.class} into Array" unless items.is_a?(Array)

          items.map { |item| item_of(family, item) }.freeze
        end

        def item_field(item, value)
          b = FormatDescription::BorrowedFormatItem
          o = FormatDescription::OwnedFormatItem
          family = item.is_a?(b) ? b : o
          case item
          when b.const_get(:LITERALS).fetch(:Literal), o.const_get(:LITERALS).fetch(:Literal) then bytes(value)
          when b::StringLiteral, o::StringLiteral then text(value)
          when b::Component, o::Component then component(value)
          when b::Optional, o::Optional then item_of(family, value)
          else items_of(family, value)
          end
        end

        def any_item(item)
          return _ = item if item.is_a?(FormatDescription::BorrowedFormatItem) || item.is_a?(FormatDescription::OwnedFormatItem)

          raise TypeError, "no implicit conversion of #{item.class} into a format item"
        end

        def flag(value)
          modifier_field(:bool, value)
          value
        end

        def string(value)
          raise TypeError, "no implicit conversion of #{value.class} into String" unless value.is_a?(String)

          value
        end

        def usize(value)
          raise TypeError, "no implicit conversion of #{value.class} into Integer" unless value.is_a?(Integer)
          raise RangeError, "integer #{value} too small to convert into `usize`" if value.negative?
          raise RangeError, "integer #{value} too big to convert into `usize`" if value > U64_MAX

          value
        end

        def parsed(parsed)
          raise TypeError, "no implicit conversion of #{parsed.class} into Ferro::Time::Parsing::Parsed" unless parsed.is_a?(Parsing::Parsed)

          parsed
        end

        def modifier_field(kind, value)
          case kind
          when :bool
            raise TypeError, "no implicit conversion of #{value.class} into true or false" unless value == true || value == false
          when :count then nonzero_u16(value)
          else
            raise TypeError, "no implicit conversion of #{value.class} into #{kind.name}" unless value.instance_of?(kind)
          end
        end

        def nonzero_u16(value)
          raise TypeError, "no implicit conversion of #{value.class} into Integer" unless value.is_a?(Integer)
          raise RangeError, "integer #{value} too small to convert into `NonZero<u16>`" if value < 1
          raise RangeError, "integer #{value} too big to convert into `NonZero<u16>`" if value > 65_535
        end

        def nonzero_u8_option(value)
          return if value.nil?
          raise TypeError, "no implicit conversion of #{value.class} into Integer" unless value.is_a?(Integer)
          raise RangeError, "integer #{value} too small to convert into `NonZero<u8>`" if value < 1
          raise RangeError, "integer #{value} too big to convert into `NonZero<u8>`" if value > 255
        end

        def encode_field(value)
          case value
          when true, false, Integer then value
          else value.__send__(:index)
          end
        end

        def component_modifier(component_class, modifier)
          key = variant_key(FormatDescription::Component.const_get(:CLASSES), component_class)
          expected = FormatDescription::Modifier.const_get(:CLASSES).fetch(key)
          return if modifier.is_a?(expected)

          raise TypeError, "no implicit conversion of #{modifier.class} into #{expected.name}"
        end

        def component(component)
          unless component.is_a?(FormatDescription::Component)
            raise TypeError, "no implicit conversion of #{component.class} into Ferro::Time::FormatDescription::Component"
          end

          _ = component
        end

        def bytes(string)
          raise TypeError, "no implicit conversion of #{string.class} into String" unless string.is_a?(String)

          frozen(binary_copy(string))
        end

        def binary_copy(string)
          # Where Ruby's String lengths are a 32-bit C long, as on Windows, every
          # copy Ruby makes of a whole String of 2**31 - 1 bytes, its longest,
          # by String#b, String.new on Ruby 4.1, or dup of a subclass or of a
          # String with instance variables, ends the process, so the native
          # layer copies it (Native.binary_copy explains why).
          Native.binary_copy(string)
        end

        def frozen(string)
          # Kernel#freeze does what String#freeze does but for resizing the
          # buffer first, which raises ArgumentError for such a String (v4.0.10
          # string.c:3309-3318).
          Kernel.instance_method(:freeze).bind_call(string)
        end

        def text(string)
          raise TypeError, "no implicit conversion of #{string.class} into String" unless string.is_a?(String)

          utf8 = binary_copy(string).force_encoding(Encoding::UTF_8)
          raise EncodingError, "invalid byte sequence in UTF-8" unless utf8.valid_encoding?

          frozen(utf8)
        end

        def encode_item(item)
          b = FormatDescription::BorrowedFormatItem
          o = FormatDescription::OwnedFormatItem
          field = item.deconstruct.first
          case item
          when b::StringLiteral, o::StringLiteral then [1, field]
          when b::Component, o::Component then [2, (_ = field).__send__(:encode)]
          when b::Compound, o::Compound then [3, (_ = field).map { |inner| encode_item(inner) }]
          when b::Optional, o::Optional then [4, encode_item(_ = field)]
          when b::First, o::First then [5, (_ = field).map { |inner| encode_item(inner) }]
          else [0, (_ = field)]
          end
        end

        def decode_borrowed(encoded)
          b = FormatDescription::BorrowedFormatItem
          raise TypeError, "malformed format item" unless encoded.is_a?(Array)

          tag, value = encoded
          case tag
          when 0 then b.const_get(:LITERALS).fetch(:Literal).new(value)
          when 1 then b::StringLiteral.new(value)
          when 2 then b::Component.new(decode_component(value))
          when 3 then b::Compound.new(value.map { |inner| decode_borrowed(inner) })
          when 4 then b::Optional.new(decode_borrowed(value))
          else b::First.new(value.map { |inner| decode_borrowed(inner) })
          end
        end

        def decode_owned(encoded)
          o = FormatDescription::OwnedFormatItem
          raise TypeError, "malformed format item" unless encoded.is_a?(Array)

          tag, value = encoded
          case tag
          when 0 then o.const_get(:LITERALS).fetch(:Literal).new(value)
          when 1 then o::StringLiteral.new(value)
          when 2 then o::Component.new(decode_component(value))
          when 3 then o::Compound.new(value.map { |inner| decode_owned(inner) })
          when 4 then o::Optional.new(decode_owned(value))
          else o::First.new(value.map { |inner| decode_owned(inner) })
          end
        end

        def decode_component(encoded)
          raise TypeError, "malformed component" unless encoded.is_a?(Array)

          name, *values = encoded
          modifier = FormatDescription::Modifier.const_get(:CLASSES).fetch(name.to_s.to_sym)
          kinds = modifier.const_get(:KINDS)
          # @type var fields: Hash[Symbol, Object]
          fields = {}
          kinds.each_with_index do |(field, kind), index|
            value = values.fetch(index)
            fields[field] = kind.is_a?(Class) ? kind.const_get(:ALL).fetch(value) : value
          end
          FormatDescription::Component.const_get(:CLASSES).fetch(name.to_s.to_sym).new(modifier.__send__(:new, **fields))
        end

        def owned_item(item)
          decode_owned(encode_item(item))
        end

        def owned_items(items)
          fd = FormatDescription
          return _ = items_of(fd::OwnedFormatItem, items) if items.all?(fd::OwnedFormatItem)

          items_of(fd::BorrowedFormatItem, items).map { |item| owned_item(item) }
        end

        def sink(output)
          case output
          when String
            raise FrozenError.new("can't modify frozen String: #{output.inspect}", receiver: output) if output.frozen?
          else
            unless (_ = output).respond_to?(:write)
              raise TypeError, "wrong argument type #{(_ = output).class} (expected String or an object that answers write)"
            end
          end
        end

        def write_into(output, written, ends, count, failure)
          case output
          when String
            append_bytes(output, written)
          else
            start = 0
            ends.each do |stop|
              write_piece(output, slice_bytes(written, start, stop - start))
              start = stop
            end
          end
          raise(failure || Error) unless count

          count
        end

        def append_bytes(output, written)
          # Where a C long is 32 bits, as on Windows, Ruby ends the process in
          # append_as_bytes when the result is exactly LONG_MAX bytes, since the
          # buffer needs one more byte than a long holds (v4.0.10
          # string.c:3949). The bytes are joined in a new String instead, and
          # the output takes a dup of it: String#replace of a String that
          # shares its buffer does not copy it (str_replace, string.c:1971-1990
          # at fa7fcd4952), where replace of any other copies it as String#b
          # does and ends the process the same way.
          if output.bytesize + written.bytesize == LONG_MAX
            joined = binary_copy(output) + written
            output.replace(joined.force_encoding(output.encoding).dup)
          else
            output.append_as_bytes(written)
          end
        end

        def slice_bytes(written, start, length)
          # Where a C long is 32 bits, as on Windows, byteslice of any part of
          # a String of LONG_MAX bytes, the longest, ends the process, since
          # it shares the whole String (v4.0.10 string.c:3161-3164), so the
          # native layer copies the slice.
          (written.bytesize == LONG_MAX) ? Native.slice_bytes(written, start, length) : (_ = written.byteslice(start, length))
        end

        def write_piece(output, piece)
          output.write(piece)
        rescue IOError, SystemCallError => error
          raise Error::Format::StdIo.new(error)
        rescue => error
          raise Error::Format::StdIo.new(IOError.new(error.message))
        end

        def instant_offset(instant, now)
          raise TypeError, "wrong argument type #{instant.class} (expected Numeric)" unless instant.is_a?(Numeric)

          (Rational(_ = instant) * NANOSECONDS).floor - now
        end

        def instant_signed(instant, name, duration)
          now = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
          offset = Native.instant_signed(instant_offset(instant, now), name, duration(_ = duration))
          Rational(now + offset, NANOSECONDS) unless offset.nil?
        end

        def system_time(time)
          raise TypeError, "no implicit conversion of #{time.class} into Time" unless time.is_a?(::Time)

          [time.to_i, time.nsec]
        end

        def ruby_time(parts)
          seconds, nanoseconds = parts
          ::Time.at(seconds, nanoseconds, :nsec, in: "UTC")
        end
      end
    end
  end
end
