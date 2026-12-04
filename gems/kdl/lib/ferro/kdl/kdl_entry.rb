# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0
    # SPDX-SnippetCopyrightText: 2020 Kat Marchán
    # SPDX-SnippetComment: KdlEntry, its readers, and their docs from kdl
    #   6.7.1 src/entry.rs:9-124, 154-162, 196-216, 404-476
    #++

    class KdlEntry
      include Owned

      def self.new_prop(key, value)
        wrap(Native.entry_new_prop(KdlIdentifier.from(key).__send__(:native), (_ = KdlValue.from(value)).__send__(:parts)))
      end

      def initialize(value) # :nodoc:
        @native = Native.entry_new((_ = KdlValue.from(value)).__send__(:parts))
      end

      def self.from(value)
        return (value.is_a?(self) ? value : wrap((_ = value).__send__(:native).dup)) if value.is_a?(KdlEntry)

        return new(value) unless value.is_a?(::Array)

        unless value.size == 2
          raise ArgumentError, "an entry as an Array takes a name and a value, not #{value.size} items"
        end

        key, item = value
        new_prop(key, item)
      end

      def self.parse(text)
        settle(Native.entry_parse(text))
      end

      def self.from_str(text)
        settle(Native.entry_from_str(text))
      end

      def self.settle(result)
        return wrap(result) if result.is_a?(Native::Entry)

        input, fields = result
        raise Arguments.error(input, fields)
      end
      private_class_method :settle, :allocate

      def self.wrap(native) # :nodoc:
        allocate.tap { |instance| instance.instance_variable_set(:@native, native) }
      end
      private_class_method :wrap

      def name
        identifier = Native.entry_name(native)
        identifier && Snapshot.identifier(identifier)
      end

      def set_name(name)
        writable!
        Native.entry_set_name(native, name.nil? ? nil : KdlIdentifier.from(name).__send__(:native))
      end

      def ty
        identifier = Native.entry_ty(native)
        identifier && Snapshot.identifier(identifier)
      end

      def set_ty(ty)
        writable!
        Native.entry_set_ty(native, KdlIdentifier.from(ty).__send__(:native))
      end

      def value
        Snapshot.value(Native.entry_value(native))
      end

      def set_value(value)
        writable!
        Native.entry_set_value(native, (_ = KdlValue.from(value)).__send__(:parts))
      end

      def span
        Snapshot.span(Native.entry_span(native))
      end

      def set_span(span)
        writable!
        first, second, shape = Arguments.span(span)
        Native.entry_set_span(native, first, second, shape)
      end

      def format
        fields = Native.entry_format(native)
        fields && Snapshot.entry_format(fields)
      end

      def set_format(format)
        writable!
        *fields, keep = Arguments.typed(KdlEntryFormat, format).deconstruct
        Native.entry_set_format(native, fields, Arguments.boolean(keep))
      end

      def clear_format
        writable!
        Native.entry_clear_format(native)
      end

      def keep_format
        writable!
        Native.entry_keep_format(native)
      end

      def autoformat
        writable!
        Native.entry_autoformat(native)
      end

      def ensure_v2
        writable!
        Native.entry_ensure_v2(native)
      end

      def name_mut(&)
        return name unless block_given?

        lend_copy(
          :name_mut,
          lambda {
            name = Native.entry_name(native)
            name && KdlIdentifier.__send__(:wrap, name)
          },
          -> (copy) { Native.entry_return_name(native, (_ = copy).__send__(:native)) },
          &
        )
      end

      def value_mut(&)
        return value unless block_given?

        _ = lend_value(
          :value_mut,
          -> { [true, value] },
          -> (value) { Native.entry_return_value(native, Arguments.typed(KdlValue, value).__send__(:parts)) },
          &
        )
      end

      def ty_mut(&)
        return ty unless block_given?

        lend_copy(
          :ty_mut,
          lambda {
            ty = Native.entry_ty(native)
            ty && KdlIdentifier.__send__(:wrap, ty)
          },
          -> (copy) { Native.entry_return_ty(native, (_ = copy).__send__(:native)) },
          &
        )
      end

      def format_mut(&)
        return format unless block_given?

        lend_value(
          :format_mut,
          lambda {
            current = format
            [!current.nil?, current]
          },
          lambda { |format|
            *fields, keep = Arguments.typed(KdlEntryFormat, format).deconstruct
            Native.entry_return_format(native, fields, Arguments.boolean(keep))
          },
          &
        )
      end

      def len
        Native.entry_len(native)
      end

      def is_empty
        Native.entry_is_empty(native)
      end

      def to_s
        Native.entry_to_s(native)
      end

      def debug
        Native.entry_debug(native)
      end

      def ==(other)
        other.is_a?(KdlEntry) && Native.entry_eq(native, other.__send__(:native))
      end
      alias eql? ==

      def hash
        Native.entry_hash(native)
      end

      private attr_reader :native # :nodoc:
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
