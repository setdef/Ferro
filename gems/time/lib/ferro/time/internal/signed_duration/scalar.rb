# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    class SignedDuration
      class Scalar # :nodoc:
        def initialize(number)
          @number = number
          freeze
        end

        def *(other)
          case (number = @number)
          when Integer, Float then other * number
          else method_missing(:*, other)
          end
        end

        def +(other)
          other + @number
        end

        def -(other)
          Native.duration_std(other, :rsub, Arguments.std_duration(@number))
        end

        def /(other)
          Native.std_duration_ratio(Arguments.std_duration(@number), other)
        end

        def <=>(other)
          std = Arguments.std_duration_or_nil(@number)
          Native.std_duration_cmp(std, other) unless std.nil?
        end

        def <(other)
          (self <=> other)&.negative?
        end

        def <=(other)
          order = self <=> other
          order <= 0 unless order.nil?
        end

        def >(other)
          (self <=> other)&.positive?
        end

        def >=(other)
          order = self <=> other
          order >= 0 unless order.nil?
        end

        def method_missing(_name, *_args)
          raise TypeError, "Ferro::Time::SignedDuration can't be coerced into #{@number.class}"
        end

        def respond_to_missing?(_name, _include_private) # :nodoc:
          false
        end
      end
      private_constant :Scalar
    end
  end
end
