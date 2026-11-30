# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    module FormatDescription
      module TupleVariant # :nodoc:
        def initialize(field)
          @field = __send__(:check, field)
          freeze
        end

        def deconstruct
          [@field]
        end

        def to_a
          deconstruct
        end

        def ==(other)
          other.instance_of?(self.class) && (_ = other).deconstruct == deconstruct
        end

        def eql?(other)
          other.instance_of?(self.class) && (_ = other).deconstruct.eql?(deconstruct)
        end

        def hash
          [self.class, @field].hash
        end

        private def initialize_copy(original)
          super
          freeze
        end
      end
      private_constant :TupleVariant
    end
  end
end
