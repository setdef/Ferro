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
    # SPDX-SnippetComment: Base and SpecConfigType, usage-lib 7.4.1
    #   src/spec/config_type.rs:1-160, their doc comments
    #++

    class Spec
      # Rust's module <tt>usage::spec::config_type</tt>: the type a config
      # property's values take, a small grammar such as
      # <tt>list<string></tt> or <tt>map<string, int></tt> (plan 026,
      # decision 7).
      module ConfigType
        # A named, non-composite type: a constant for each name usage
        # knows, and Custom for one it does not, which is not an error, so
        # a spec written for a newer usage still loads. Mirrors usage's
        # +Base+ (<tt>src/spec/config_type.rs:18-37</tt>).
        module Base
          # The name as a spec writes it. Mirrors <tt>impl Display for
          # Base</tt> (<tt>src/spec/config_type.rs:39-56</tt>).
          def to_s
            Native.config_base_text(self, false)
          end

          # usage's derived +Debug+ text, formatted by Rust.
          def debug
            Native.config_base_text(self, true)
          end

          # The base type +name+ names, its aliases included (+boolean+,
          # +str+, +integer+, +usize+, +number+, +table+), or a Custom one.
          # Mirrors <tt>impl From<&str> for Base</tt>
          # (<tt>src/spec/config_type.rs:64-79</tt>).
          #
          # [name] String.
          def self.from(name)
            Native.config_base_from(Arguments.string(name))
          end

          # A unit variant: the class of the constants. Private to the gem.
          class Unit # :nodoc:
            include Model::Frozen
            include Base

            # The variant's name.
            attr_reader :name

            private_class_method :new

            # Keeps +name+ and freezes the variant.
            def initialize(name)
              @name = name
              freeze
            end
          end
          private_constant :Unit

          # +bool+.
          Bool = Unit.__send__(:new, "Bool")
          # +string+.
          String = Unit.__send__(:new, "String")
          # +int+.
          Int = Unit.__send__(:new, "Int")
          # +uint+.
          Uint = Unit.__send__(:new, "Uint")
          # +float+.
          Float = Unit.__send__(:new, "Float")
          # +path+.
          Path = Unit.__send__(:new, "Path")
          # +url+.
          Url = Unit.__send__(:new, "Url")
          # +duration+.
          Duration = Unit.__send__(:new, "Duration")
          # +object+: a free-form table of keys and values the spec does
          # not describe.
          Object = Unit.__send__(:new, "Object")

          # A name this version of usage does not know, by position.
          class Custom
            include Model::Positional
            include Base

            # [name] String.
            def initialize(name)
              hold(Arguments.string(name).freeze)
            end
          end
        end

        # A config property's type, as written: a tuple variant each, Base,
        # List, Set, Map, Option, and Union, holding its parts by position.
        # Where Rust boxes the inner type, Ruby holds it, since Ruby has no
        # box. Mirrors usage's +SpecConfigType+
        # (<tt>src/spec/config_type.rs:82-137</tt>).
        #
        # === Example
        #
        #   kind = Ferro::Usage::Spec::ConfigType::SpecConfigType.from_str("map<string, list<int>>")
        #   kind.to_s # => "map<string, list<int>>"
        module SpecConfigType
          include Model::Positional

          # The type as a spec writes it. Mirrors <tt>impl Display for
          # SpecConfigType</tt> (<tt>src/spec/config_type.rs:123-137</tt>).
          def to_s
            Native.config_type_text(self, false)
          end

          # usage's derived +Debug+ text, formatted by Rust.
          def debug
            Native.config_type_text(self, true)
          end

          # The type a consumer that handles one shape takes: an option's
          # inner type, a union's first member. Mirrors
          # <tt>SpecConfigType::simplified</tt>
          # (<tt>src/spec/config_type.rs:105-116</tt>).
          def simplified
            Native.config_type_simplified(self)
          end

          # Whether a value may be absent with nothing standing in. Mirrors
          # <tt>SpecConfigType::is_optional</tt>
          # (<tt>src/spec/config_type.rs:117-121</tt>).
          def is_optional
            Native.config_type_is_optional(self)
          end

          # The type +text+ writes, or Error::UsageErr::InvalidInput for text
          # that is not one. Mirrors its +FromStr+
          # (<tt>src/spec/config_type.rs:139-145</tt>).
          #
          # [text] String.
          def self.from_str(text)
            Arguments.settle(Native.config_type_from_str(Arguments.string(text)))
          end

          # usage's +Default+, a +string+. Mirrors <tt>impl Default for
          # SpecConfigType</tt> (<tt>src/spec/config_type.rs:98-102</tt>).
          def self.default
            Native.config_type_default
          end

          # A base type.
          class Base
            include SpecConfigType

            # [base] ConfigType::Base.
            def initialize(base)
              hold(ConfigType.__send__(:base!, base))
            end
          end

          # <tt>list<T></tt>: ordered, duplicates kept.
          class List
            include SpecConfigType

            # [inner] SpecConfigType.
            def initialize(inner)
              hold(ConfigType.__send__(:type!, inner))
            end
          end

          # <tt>set<T></tt>: deduplicated.
          class Set
            include SpecConfigType

            # [inner] SpecConfigType.
            def initialize(inner)
              hold(ConfigType.__send__(:type!, inner))
            end
          end

          # <tt>map<K, V></tt>: the key is always a base type.
          class Map
            include SpecConfigType

            # [key] ConfigType::Base.
            # [value] SpecConfigType.
            def initialize(key, value)
              hold(ConfigType.__send__(:base!, key), ConfigType.__send__(:type!, value))
            end
          end

          # <tt>option<T></tt>: may be absent, with no default standing in.
          class Option
            include SpecConfigType

            # [inner] SpecConfigType.
            def initialize(inner)
              hold(ConfigType.__send__(:type!, inner))
            end
          end

          # <tt>a|b</tt>: one of several.
          class Union
            include SpecConfigType

            # [members] Array of SpecConfigType.
            def initialize(members)
              hold(Arguments.array(members).map { |member| ConfigType.__send__(:type!, member) }.freeze)
            end
          end
        end

        # +value+, which must be a Base, or +TypeError+.
        private_class_method def self.base!(value)
          raise TypeError, "wrong argument type #{value.class} (expected Ferro::Usage::Spec::ConfigType::Base)" unless value.is_a?(Base)

          _ = value
        end

        # +value+, which must be a SpecConfigType, or +TypeError+.
        private_class_method def self.type!(value)
          raise TypeError, "wrong argument type #{value.class} (expected Ferro::Usage::Spec::ConfigType::SpecConfigType)" unless
            value.is_a?(SpecConfigType)

          _ = value
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
