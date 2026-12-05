# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    module Se
      def self.to_string(*arguments)
        nodes, tokens = tokens(arguments)
        settle(Native.se_to_string(nodes, tokens))
      end

      def self.to_document(*arguments)
        nodes, tokens = tokens(arguments)
        KdlDocument.__send__(:wrap, settle(Native.se_to_document(nodes, tokens)))
      end

      def self.tokens(arguments)
        case arguments
        in [value] then [nil, Tokens.of(value)]
        in [:any, value] then [nil, Tokens.of(value)]
        in [type, value]
          nodes, classes = Model.compile(type, reading: false)
          [nodes, Tokens.typed(value, nodes, classes)]
        else raise ArgumentError, "wrong number of arguments (given #{arguments.size}, expected 1..2)"
        end
      end

      def self.settle(result)
        answer = _ = result
        raise Error, answer.first if answer.is_a?(::Array)

        answer
      end
      private_class_method :settle, :tokens

      class Error < StandardError
        def debug
          Native.se_error_debug(message)
        end

        def description
          warn("#{self.class}#description is deprecated: use the Display impl or to_string()", uplevel: 1, category: :deprecated)
          std_answers.first
        end

        def source
          std_answers[1]
        end

        private def std_answers
          Native.se_error_std(message)
        end
      end
    end
  end
end
