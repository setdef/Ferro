# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module UsageLib
    module Parse
      module ValueOrigin
        class Unrecognized # :nodoc:
          include Model::Frozen
          include ValueOrigin

          attr_reader :debug

          def initialize(debug)
            @debug = debug.freeze
            freeze
          end

          def name
            @debug[/\A\w+/].to_s
          end

          def ==(other)
            other.instance_of?(self.class) && other.debug == @debug
          end
          alias_method :eql?, :==

          def hash
            [self.class, @debug].hash
          end
        end
        private_constant :Unrecognized
      end
    end
  end
end
