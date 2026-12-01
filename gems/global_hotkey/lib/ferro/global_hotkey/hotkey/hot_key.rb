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
      #   global-hotkey 0.10.0 src/hotkey.rs:48-168
      #++

      class HotKey < Data.define(:mods, :key, :id)
        class << self
          def new(...)
            construct(...)
          end

          def construct(*given, **fields) # :nodoc:
            # @type var given: Array[Object?]
            # @type var fields: Hash[Symbol, Object?]
            unknown = fields.keys - %i[mods key id]
            unless unknown.empty?
              label = (unknown.size == 1) ? "keyword" : "keywords"
              raise ArgumentError, "unknown #{label}: #{unknown.map(&:inspect).join(', ')}"
            end

            if fields.empty?
              unless (2..3).cover?(given.size)
                raise ArgumentError, "wrong number of arguments (given #{given.size}, expected 2..3)"
              end

              mods, key, id = given
            else
              raise ArgumentError, "pass a hotkey's fields positionally or by keyword, not both" unless given.empty?

              mods, key, id = fields.values_at(:mods, :key, :id)
            end
            return literal(mods, key, id) unless id.nil?

            unless mods.nil? || mods.is_a?(Modifiers)
              raise TypeError, "wrong argument type #{mods.class} (expected #{Modifiers})"
            end
            raise TypeError, "wrong argument type #{key.class} (expected #{Code})" unless key.is_a?(Code)

            bits, _, id = GlobalHotkey.__send__(:settle, Native.hotkey_new(mods&.bits, key.to_s))
            literal(Modifiers.from_bits_retain(bits), key, id)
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

          def literal(mods, key, id) # :nodoc:
            raise TypeError, "wrong argument type #{mods.class} (expected #{Modifiers})" unless mods.is_a?(Modifiers)
            raise TypeError, "wrong argument type #{key.class} (expected #{Code})" unless key.is_a?(Code)

            id = GlobalHotkey.__send__(:u32, id)
            # @type var hotkey: HotKey
            hotkey = allocate
            hotkey.__send__(:initialize, mods:, key:, id:)
            hotkey
          end
          private :literal

          def from_parts(parts) # :nodoc:
            bits, key, id = parts
            new(mods: Modifiers.from_bits_retain(bits), key: Code.from_str(key), id:)
          end
          private :from_parts
        end

        def with(**changes)
          changed = super
          return changed if changed.equal?(self)

          self.class.__send__(:literal, changed.mods, changed.key, changed.id)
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
