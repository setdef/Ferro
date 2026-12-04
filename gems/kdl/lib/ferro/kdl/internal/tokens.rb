# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    module Tokens # :nodoc:
      LEAVE = Object.new.freeze

      PAIRS = Ractor.make_shareable(::Hash.instance_method(:to_a))
      ITEMS = Ractor.make_shareable(::Array.instance_method(:to_a))

      def self.of(value)
        # @type var tokens: Array[Native::se_token]
        tokens = []
        # @type var path: Hash[container, true]
        path = ::Hash.new.compare_by_identity
        pending = [value]
        until pending.empty?
          item = pending.pop
          if LEAVE.equal?(item)
            # @type var left: container
            left = _ = pending.pop
            path.delete(left)
          else
            walk(item, tokens, path, pending)
          end
        end
        tokens
      end

      def self.walk(item, tokens, path, pending)
        case item
        when ::Hash
          pairs = PAIRS.bind_call(item)
          enter(item, path, pending)
          tokens << :hash << pairs.size
          pairs.reverse_each { |key, value| pending << value << key }
        when ::Array
          items = ITEMS.bind_call(item)
          enter(item, path, pending)
          tokens << :array << items.size
          pending.concat(items.reverse)
        when ::String, ::Integer, ::Float, true, false, nil then tokens << (_ = item)
        else
          object = _ = item
          raise TypeError,
            "wrong argument type #{object.class} (expected Hash, Array, String, Integer, Float, true, false, or nil)"
        end
      end

      def self.enter(container, path, pending)
        raise ArgumentError, cycle(container, path) if path.key?(container)

        path[container] = true
        pending << container << LEAVE
      end

      def self.cycle(container, path)
        held = path.keys
        start = held.index { |each| each.equal?(container) } || 0
        "cycle: #{[*held.drop(start), container].map(&:class).join(' holds ')}"
      end

      private_class_method :walk, :enter, :cycle
    end
    private_constant :Tokens
  end
end
