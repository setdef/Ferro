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
    # SPDX-SnippetComment: the config model of usage-lib 7.4.1 src/spec/config.rs,
    #   its doc comments
    #++

    class Spec
      module Config
        class SpecConfig
          include Model::Owned
          private_class_method :allocate
        end

        class SpecConfigSource
          include Model::Owned
          private_class_method :new, :allocate
        end

        class SpecConfigFile
          include Model::Owned
          private_class_method :new, :allocate
        end

        class SpecConfigChoice
          include Model::Owned
          private_class_method :new, :allocate
        end

        class SpecConfigProp
          include Model::Owned
          private_class_method :allocate
        end

        class SpecConfigFileScope
          extend Model::FieldlessEnum
          include Model::Variant

          variants :Project, :Global, :System

          def self.default
            _ = native_default
          end

          def self.from_str(text)
            _ = native_from_str(text)
          end

          def to_s
            native(:to_s)
          end
        end

        class SpecConfigMerge
          extend Model::FieldlessEnum
          include Model::Variant

          variants :Replace, :Union, :Deep

          def self.default
            _ = native_default
          end

          def self.from_str(text)
            _ = native_from_str(text)
          end

          def to_s
            native(:to_s)
          end
        end

        class SpecConfigScope
          extend Model::FieldlessEnum
          include Model::Variant

          variants :Any, :Global, :Env

          def self.default
            _ = native_default
          end

          def self.from_str(text)
            _ = native_from_str(text)
          end

          def to_s
            native(:to_s)
          end
        end

        module SpecConfigValue
          include Model::Positional

          def display
            Native.config_value_text(_ = self, false)
          end

          def debug
            Native.config_value_text(_ = self, true)
          end

          def self.from(value)
            Native.config_value_from(value)
          end

          class Bool
            include SpecConfigValue

            def initialize(value)
              raise TypeError, "wrong argument type #{value.class} (expected true or false)" unless [true, false].include?(value)

              hold(value)
            end
          end

          class Int
            include SpecConfigValue

            def initialize(value)
              number = Integer(value)
              raise RangeError, "integer #{number} out of range of i64" unless number.bit_length < 64

              hold(number)
            end
          end

          class Float
            include SpecConfigValue

            def initialize(value)
              raise TypeError, "wrong argument type #{value.class} (expected Float)" unless value.is_a?(::Float)

              hold(value)
            end
          end

          class String
            include SpecConfigValue

            def initialize(value)
              hold(Arguments.string(value).freeze)
            end
          end
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
