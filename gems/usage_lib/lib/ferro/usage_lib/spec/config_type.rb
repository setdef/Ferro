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
    # SPDX-SnippetComment: Base and SpecConfigType, usage-lib 7.4.1
    #   src/spec/config_type.rs:1-160, their doc comments
    #++

    class Spec
      module ConfigType
        module Base
          def to_s
            Native.config_base_text(self, false)
          end

          def debug
            Native.config_base_text(self, true)
          end

          def self.from(name)
            Native.config_base_from(Arguments.string(name))
          end

          class Unit # :nodoc:
            include Model::Frozen
            include Base

            attr_reader :name

            private_class_method :new

            def initialize(name)
              @name = name
              freeze
            end
          end
          private_constant :Unit

          Bool = Unit.__send__(:new, "Bool")
          String = Unit.__send__(:new, "String")
          Int = Unit.__send__(:new, "Int")
          Uint = Unit.__send__(:new, "Uint")
          Float = Unit.__send__(:new, "Float")
          Path = Unit.__send__(:new, "Path")
          Url = Unit.__send__(:new, "Url")
          Duration = Unit.__send__(:new, "Duration")
          Object = Unit.__send__(:new, "Object")

          class Custom
            include Model::Positional
            include Base

            def initialize(name)
              hold(Arguments.string(name).freeze)
            end
          end
        end

        module SpecConfigType
          include Model::Positional

          def to_s
            Native.config_type_text(self, false)
          end

          def debug
            Native.config_type_text(self, true)
          end

          def simplified
            Native.config_type_simplified(self)
          end

          def is_optional
            Native.config_type_is_optional(self)
          end

          def self.from_str(text)
            Arguments.settle(Native.config_type_from_str(Arguments.string(text)))
          end

          def self.default
            Native.config_type_default
          end

          class Base
            include SpecConfigType

            def initialize(base)
              hold(ConfigType.__send__(:base!, base))
            end
          end

          class List
            include SpecConfigType

            def initialize(inner)
              hold(ConfigType.__send__(:type!, inner))
            end
          end

          class Set
            include SpecConfigType

            def initialize(inner)
              hold(ConfigType.__send__(:type!, inner))
            end
          end

          class Map
            include SpecConfigType

            def initialize(key, value)
              hold(ConfigType.__send__(:base!, key), ConfigType.__send__(:type!, value))
            end
          end

          class Option
            include SpecConfigType

            def initialize(inner)
              hold(ConfigType.__send__(:type!, inner))
            end
          end

          class Union
            include SpecConfigType

            def initialize(members)
              hold(Arguments.array(members).map { |member| ConfigType.__send__(:type!, member) }.freeze)
            end
          end
        end

        private_class_method def self.base!(value)
          raise TypeError, "wrong argument type #{value.class} (expected Ferro::UsageLib::Spec::ConfigType::Base)" unless value.is_a?(Base)

          _ = value
        end

        private_class_method def self.type!(value)
          raise TypeError, "wrong argument type #{value.class} (expected Ferro::UsageLib::Spec::ConfigType::SpecConfigType)" unless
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
