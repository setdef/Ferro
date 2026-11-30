# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module NotifyRust
    module UnitVariant # :nodoc:
      def ==(other)
        other.instance_of?(self.class) && (_ = other).__send__(:to_native) == __send__(:to_native)
      end

      def eql?(other)
        self == other
      end

      def hash
        [self.class, __send__(:to_native)].hash
      end

      def marshal_dump
        instance_variable_get(:@name)
      end

      def marshal_load(name)
        instance_variable_set(:@name, name)
        freeze
      end

      private def initialize_copy(original)
        super
        freeze
      end
    end

    private_constant :UnitVariant
  end
end
