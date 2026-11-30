# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "urgency"

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: Hint, its variants, their documentation, and its
    #   methods from notify-rust 4.19.0 src/hints.rs:28-145
    #++

    module Hint
      URGENCY = NotifyRust::Urgency
      private_constant :URGENCY

      class ActionIcons
        include TupleVariant
        include Hint

        def initialize(value)
          hold(Field.bool(value))
        end
      end

      class Category
        include TupleVariant
        include Hint

        def initialize(value)
          hold(Field.string(value))
        end
      end

      class DesktopEntry
        include TupleVariant
        include Hint

        def initialize(value)
          hold(Field.string(value))
        end
      end

      class ImagePath
        include TupleVariant
        include Hint

        def initialize(value)
          hold(Field.string(value))
        end
      end

      class Resident
        include TupleVariant
        include Hint

        def initialize(value)
          hold(Field.bool(value))
        end
      end

      class SoundFile
        include TupleVariant
        include Hint

        def initialize(value)
          hold(Field.string(value))
        end
      end

      class SoundName
        include TupleVariant
        include Hint

        def initialize(value)
          hold(Field.string(value))
        end
      end

      class SuppressSound
        include TupleVariant
        include Hint

        def initialize(value)
          hold(Field.bool(value))
        end
      end

      class Transient
        include TupleVariant
        include Hint

        def initialize(value)
          hold(Field.bool(value))
        end
      end

      class X
        include TupleVariant
        include Hint

        def initialize(value)
          hold(Field.i32(value))
        end
      end

      class Y
        include TupleVariant
        include Hint

        def initialize(value)
          hold(Field.i32(value))
        end
      end

      class Urgency
        include TupleVariant
        include Hint

        def initialize(value)
          hold(Field.of(URGENCY, value))
        end
      end

      class Custom
        include TupleVariant
        include Hint

        def initialize(key, value)
          hold(Field.string(key), Field.string(value))
        end
      end

      class CustomInt
        include TupleVariant
        include Hint

        def initialize(key, value)
          hold(Field.string(key), Field.i32(value))
        end
      end

      class Unit # :nodoc:
        include UnitVariant
        include Hint

        def initialize(name)
          @name = name
          freeze
        end

        private def to_native
          [@name]
        end
      end
      private_constant :Unit

      Invalid = Unit.new(:Invalid)

      def self.from_key_val(name, value)
        from_native(Native.hint_from_key_val(NotifyRust.__send__(:string, name), NotifyRust.__send__(:string, value)))
      end

      def self.from_native(tag) # :nodoc:
        name, *values = tag
        return Invalid if name == :Invalid
        if name == :Urgency
          return Hint::Urgency.new((_ = URGENCY).__send__(:from_native, values.first))
        end

        const_get(String(name), false).new(*values.map(&:freeze))
      end
      private_class_method :from_native

      def as_bool
        Native.hint_as_bool(to_native)
      end

      def as_i32
        Native.hint_as_i32(to_native)
      end

      def as_str
        Native.hint_as_str(to_native)
      end

      def debug
        Native.hint_debug(to_native)
      end

      private def to_native
        name = self.class.name.split("::").last.to_sym
        values = (_ = self).deconstruct.map { |value| value.is_a?(URGENCY) ? (_ = value).__send__(:to_native) : value }
        [name, *values]
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
