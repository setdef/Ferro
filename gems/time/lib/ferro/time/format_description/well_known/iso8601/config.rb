# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    module FormatDescription
      module WellKnown
        class Iso8601
          #--
          # SPDX-SnippetBegin
          # SPDX-License-Identifier: MIT OR Apache-2.0
          # SPDX-SnippetCopyrightText: Jacob Pratt et al.
          # SPDX-SnippetComment: Iso8601's Config, its enums, and their docs
          #   from time 0.3.55 src/format_description/well_known/iso8601.rs:92-264
          #   and iso8601/adt_hack.rs:11-62
          #++

          class FormattedComponents
            private_class_method :new

            def initialize(index, name) # :nodoc:
              @index = index
              @name = name
              freeze
            end

            def debug
              Native.iso8601_enum_debug(:FormattedComponents, @index, 0)
            end

            def to_i
              Native.iso8601_enum_to_i(:FormattedComponents, @index)
            end

            def dup
              self
            end

            def clone(freeze: true)
              raise ArgumentError, "can't unfreeze #{self.class.name}" if freeze == false

              self
            end

            private attr_reader :index # :nodoc:

            None = new(0, :None)
            Date = new(1, :Date)
            Time = new(2, :Time)
            Offset = new(3, :Offset)
            DateTime = new(4, :DateTime)
            DateTimeOffset = new(5, :DateTimeOffset)
            TimeOffset = new(6, :TimeOffset)
          end

          class DateKind
            private_class_method :new

            def initialize(index, name) # :nodoc:
              @index = index
              @name = name
              freeze
            end

            def debug
              Native.iso8601_enum_debug(:DateKind, @index, 0)
            end

            def to_i
              Native.iso8601_enum_to_i(:DateKind, @index)
            end

            def dup
              self
            end

            def clone(freeze: true)
              raise ArgumentError, "can't unfreeze #{self.class.name}" if freeze == false

              self
            end

            private attr_reader :index # :nodoc:

            Calendar = new(0, :Calendar)
            Week = new(1, :Week)
            Ordinal = new(2, :Ordinal)
          end

          module TimePrecision
            class Hour < Data.define(:decimal_digits)
              include HashByIdentity

              def initialize(decimal_digits:) # steep:ignore MethodParameterMismatch
                Arguments.nonzero_u8_option(decimal_digits)
                super
              end

              def debug
                Native.iso8601_enum_debug(:TimePrecision, 0, decimal_digits || 0)
              end
            end

            class Minute < Data.define(:decimal_digits)
              include HashByIdentity

              def initialize(decimal_digits:) # steep:ignore MethodParameterMismatch
                Arguments.nonzero_u8_option(decimal_digits)
                super
              end

              def debug
                Native.iso8601_enum_debug(:TimePrecision, 1, decimal_digits || 0)
              end
            end

            class Second < Data.define(:decimal_digits)
              include HashByIdentity

              def initialize(decimal_digits:) # steep:ignore MethodParameterMismatch
                Arguments.nonzero_u8_option(decimal_digits)
                super
              end

              def debug
                Native.iso8601_enum_debug(:TimePrecision, 2, decimal_digits || 0)
              end
            end
          end

          class OffsetPrecision
            private_class_method :new

            def initialize(index, name) # :nodoc:
              @index = index
              @name = name
              freeze
            end

            def debug
              Native.iso8601_enum_debug(:OffsetPrecision, @index, 0)
            end

            def to_i
              Native.iso8601_enum_to_i(:OffsetPrecision, @index)
            end

            def dup
              self
            end

            def clone(freeze: true)
              raise ArgumentError, "can't unfreeze #{self.class.name}" if freeze == false

              self
            end

            private attr_reader :index # :nodoc:

            Hour = new(0, :Hour)
            Minute = new(1, :Minute)
          end

          class Config
            private_class_method :new

            def self.with(settings)
              new(settings)
            end
            private_class_method :with

            def initialize(settings) # :nodoc:
              @settings = settings.freeze
              freeze
            end

            def set_formatted_components(formatted_components)
              replace(0, variant(formatted_components, FormattedComponents))
            end

            def set_use_separators(use_separators)
              replace(1, boolean(use_separators))
            end

            def set_year_is_six_digits(year_is_six_digits)
              replace(2, boolean(year_is_six_digits))
            end

            def set_date_kind(date_kind)
              replace(3, variant(date_kind, DateKind))
            end

            def set_time_precision(time_precision)
              index = [TimePrecision::Hour, TimePrecision::Minute, TimePrecision::Second]
                .index { |kind| time_precision.instance_of?(kind) }
              unless index
                raise TypeError, "no implicit conversion of #{time_precision.class} into #{TimePrecision}"
              end

              replace(4, index).__send__(:replace, 5, time_precision.decimal_digits || 0)
            end

            def set_offset_precision(offset_precision)
              replace(6, variant(offset_precision, OffsetPrecision))
            end

            def encode
              Native.iso8601_encode(@settings)
            end

            def debug
              Native.iso8601_config_debug(@settings)
            end

            private attr_reader :settings # :nodoc:

            private def initialize_copy(_source)
              raise TypeError, "can't copy #{self.class}: time's iso8601::Config is not Clone"
            end

            private def replace(index, value)
              settings = @settings.dup
              settings[index] = value
              Config.__send__(:with, settings)
            end

            private def variant(value, enum)
              raise TypeError, "no implicit conversion of #{value.class} into #{enum}" unless value.is_a?(enum)

              value.__send__(:index)
            end

            private def boolean(value)
              raise TypeError, "no implicit conversion of #{value.class} into true or false" unless [true, false].include?(value)

              value
            end

            DEFAULT = with([5, true, false, 0, 2, 9, 1])
          end

          #--
          # SPDX-SnippetEnd
          #++
        end
      end
    end
  end
end
