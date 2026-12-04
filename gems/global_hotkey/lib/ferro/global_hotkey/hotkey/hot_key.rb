# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

module Ferro
  module GlobalHotkey
    module Hotkey
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: Apache-2.0 OR MIT
      # SPDX-SnippetCopyrightText: 2022-2022 Tauri Programme within The Commons Conservancy
      # SPDX-SnippetComment: HotKey, its methods, and their docs from
      #   global-hotkey 0.11.0 src/hotkey.rs:48-200
      #++

      class HotKey < Data.define(:mods, :key, :repeat, :id)
        class << self
          def new(...)
            construct(...)
          end

          def new_with_repeat(mods, key, repeat)
            construct(mods, key, repeat)
          end

          def construct(*given, **fields) # :nodoc:
            # @type var given: Array[Object?]
            # @type var fields: Hash[Symbol, Object?]
            unknown = fields.keys - %i[mods key repeat id]
            unless unknown.empty?
              label = (unknown.size == 1) ? "keyword" : "keywords"
              raise ArgumentError, "unknown #{label}: #{unknown.map(&:inspect).join(', ')}"
            end

            if fields.empty?
              unless (2..4).cover?(given.size)
                raise ArgumentError, "wrong number of arguments (given #{given.size}, expected 2..4)"
              end

              mods, key, repeat, id = given
              repeat = false if given.size == 2
            else
              raise ArgumentError, "pass a hotkey's fields positionally or by keyword, not both" unless given.empty?

              mods, key, id = fields.values_at(:mods, :key, :id)
              repeat = fields.fetch(:repeat, false)
            end
            return literal(mods, key, repeat, id) unless id.nil?

            unless mods.nil? || mods.is_a?(Modifiers)
              raise TypeError, "wrong argument type #{mods.class} (expected #{Modifiers})"
            end
            raise TypeError, "wrong argument type #{key.class} (expected #{Code})" unless key.is_a?(Code)
            raise TypeError, "wrong argument type #{repeat.class} (expected true or false)" unless [true, false].include?(repeat)

            bits, _, repeat, id = GlobalHotkey.__send__(:settle, Native.hotkey_new(mods&.bits, key.to_s, repeat ? true : false))
            literal(Modifiers.from_bits_retain(bits), key, repeat, id)
          end
          private :construct

          def id(hotkey)
            raise TypeError, "wrong argument type #{hotkey.class} (expected #{HotKey})" unless hotkey.is_a?(HotKey)

            hotkey.id
          end

          def from_str(string)
            from_parts(GlobalHotkey.__send__(:settle, Native.hotkey_parse(string)))
          end

          def try_from(value)
            from_str(value)
          end

          def literal(mods, key, repeat, id) # :nodoc:
            raise TypeError, "wrong argument type #{mods.class} (expected #{Modifiers})" unless mods.is_a?(Modifiers)
            raise TypeError, "wrong argument type #{key.class} (expected #{Code})" unless key.is_a?(Code)
            raise TypeError, "wrong argument type #{repeat.class} (expected true or false)" unless [true, false].include?(repeat)

            id = GlobalHotkey.__send__(:u32, id)
            # @type var hotkey: HotKey
            hotkey = allocate
            hotkey.__send__(:initialize, mods:, key:, repeat:, id:)
            hotkey
          end
          private :literal

          def from_parts(parts) # :nodoc:
            bits, key, repeat, id = parts
            new(mods: Modifiers.from_bits_retain(bits), key: Code.from_str(key), repeat:, id:)
          end
          private :from_parts
        end

        def with(**changes)
          changed = super
          return changed if changed.equal?(self)

          self.class.__send__(:literal, changed.mods, changed.key, changed.repeat, changed.id)
        end

        def ==(other)
          return false unless other.class == self.class

          # @type var other: HotKey
          mods == other.mods && key == other.key && id == other.id
        end

        def eql?(other)
          return false unless other.class == self.class

          # @type var other: HotKey
          mods.eql?(other.mods) && key.eql?(other.key) && id.eql?(other.id)
        end

        def hash
          [self.class, mods, key, id].hash
        end

        def matches(modifiers, key)
          raise TypeError, "wrong argument type #{modifiers.class} (expected #{Modifiers})" unless modifiers.is_a?(Modifiers)
          raise TypeError, "wrong argument type #{key.class} (expected #{Code})" unless key.is_a?(Code)

          GlobalHotkey.__send__(:settle,
            Native.hotkey_matches(GlobalHotkey.__send__(:parts, self), modifiers.bits, key.to_s))
        end

        def into_string
          GlobalHotkey.__send__(:settle, Native.hotkey_into_string(GlobalHotkey.__send__(:parts, self)))
        end

        def debug
          Native.hotkey_debug(GlobalHotkey.__send__(:parts, self))
        end

        def to_s
          into_string
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
