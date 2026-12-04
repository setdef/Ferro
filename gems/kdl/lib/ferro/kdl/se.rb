# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    module Se
      def self.to_string(value)
        settle(Native.se_to_string(Tokens.of(value)))
      end

      def self.to_document(value)
        KdlDocument.__send__(:wrap, settle(Native.se_to_document(Tokens.of(value))))
      end

      def self.settle(result)
        answer = _ = result
        raise Error, answer.first if answer.is_a?(::Array)

        answer
      end
      private_class_method :settle

      class Error < StandardError
        def debug
          Native.se_error_debug(message)
        end
      end
    end
  end
end
