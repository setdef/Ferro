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

      INTEGERS = %i[i8 i16 i32 i64 i128 u8 u16 u32 u64 u128].freeze
      MEMBERS = Ractor.make_shareable(::Data.instance_method(:to_h))

      def self.typed(value, nodes, classes)
        # @type var pending: Array[Object?]
        pending = [0, value]
        context = Context.new([], ::Hash.new.compare_by_identity, pending, classes, [])
        until pending.empty?
          item = pending.pop
          if LEAVE.equal?(item)
            # @type var left: container
            left = _ = pending.pop
            context.path.delete(left)
          else
            # @type var index: Integer
            index = _ = pending.pop
            node = nodes.fetch(index)
            pass(item, index, nodes, context)
            place(item, node, context)
          end
        end
        context.tokens
      end

      Context = ::Data.define(:tokens, :path, :pending, :classes, :passing) # :nodoc:

      def self.pass(value, index, nodes, context)
        # An option that holds a value and a newtype struct hand the same
        # value to the type they hold, so the walk goes on with no part of
        # the value used up. The walk of a type and a value is the same
        # each time, so a type it reaches a second time this way, with the
        # same value, would be reached again without end.
        passing = context.passing
        kind, = nodes.fetch(index)
        handed_on = (kind == :newtype_struct) || (kind == :option && !value.nil?)
        return passing.clear unless handed_on

        if passing.include?(index)
          held = [*passing.drop(passing.index(index) || 0), index].map { |each| Model.named(nodes.fetch(each)) }
          raise ArgumentError, "cycle: #{held.join(' holds ')}"
        end

        passing << index
      end

      def self.place(value, node, context)
        kind, *parts = node
        tokens = context.tokens
        case kind
        when :any then any_into(value, context)
        when :bool then tokens << Arguments.boolean(value)
        when *INTEGERS then tokens << Arguments.typed(::Integer, value)
        when :f32, :f64 then tokens << Arguments.typed(::Float, value)
        when :char, :string then tokens << Arguments.typed(::String, value)
        when :bytes then tokens << Arguments.typed(::String, value).bytes
        when :unit then nothing(value)
        when :option then option(value, (_ = parts.fetch(0)), context)
        when :newtype_struct then context.pending << (_ = parts.fetch(1)) << value
        when :seq then sequence(value, (_ = parts.fetch(0)), context)
        when :tuple then items(value, (_ = parts.fetch(0)), "a tuple", context)
        when :tuple_struct then items(value, (_ = parts.fetch(1)), "tuple struct #{(_ = parts.fetch(0))}", context)
        when :map then map(value, (_ = parts.fetch(0)), (_ = parts.fetch(1)), context)
        when :unit_struct then instance(value, context.classes.fetch((_ = parts.fetch(1))))
        when :struct then fields(value, context.classes.fetch((_ = parts.fetch(1))), (_ = parts.fetch(3)), context)
        when :enum then variant(value, (_ = parts.fetch(0)), (_ = parts.fetch(1)), (_ = parts.fetch(2)), context)
        end
      end

      def self.any_into(value, context)
        # @type var pending: Array[top]
        pending = [value]
        until pending.empty?
          item = pending.pop
          if LEAVE.equal?(item)
            # @type var left: container
            left = _ = pending.pop
            context.path.delete(left)
          else
            walk(item, context.tokens, context.path, pending)
          end
        end
      end

      def self.nothing(value)
        return if value.nil?

        raise TypeError, "no implicit conversion of #{Arguments.shown(value)} into unit; give nil"
      end

      def self.option(value, inner, context)
        return context.tokens << false if value.nil?

        context.tokens << true
        context.pending << inner << value
      end

      def self.sequence(value, inner, context)
        array = Arguments.typed(::Array, value)
        items = ITEMS.bind_call(array)
        enter(array, context.path, context.pending)
        context.tokens << items.size
        items.reverse_each { |item| context.pending << inner << item }
      end

      def self.items(value, types, what, context)
        array = Arguments.typed(::Array, value)
        items = ITEMS.bind_call(array)
        unless items.size == types.size
          raise ArgumentError, "#{what} of #{types.size} takes an Array of #{types.size}, not #{items.size}"
        end

        enter(array, context.path, context.pending)
        items.zip(types).reverse_each { |item, type| context.pending << type << item }
      end

      def self.map(value, key, inner, context)
        hash = Arguments.typed(::Hash, value)
        pairs = PAIRS.bind_call(hash)
        enter(hash, context.path, context.pending)
        context.tokens << pairs.size
        pairs.reverse_each { |name, held| context.pending << inner << held << key << name }
      end

      def self.instance(value, klass)
        return _ = value if klass === value

        raise TypeError, "no implicit conversion of #{Arguments.shown(value)} into #{klass}"
      end

      def self.fields(value, klass, types, context)
        object = instance(value, klass)
        # @type var members: Hash[Symbol, Object?]
        members = MEMBERS.bind_call(object)
        enter(object, context.path, context.pending)
        klass.members.zip(types).reverse_each { |member, type| context.pending << type << members.fetch(member) }
      end

      def self.variant(value, name, names, kinds, context)
        case value
        when ::Symbol
          index = variant_index(value, name, names)
          raise ArgumentError, "#{name}::#{value} holds a value: give {#{value}: value}" unless kinds[index] == [:unit]

          context.tokens << index
        when ::Hash then held_variant(value, name, names, kinds, context)
        else raise TypeError, "no implicit conversion of #{Arguments.shown(value)} into enum #{name}"
        end
      end

      def self.held_variant(value, name, names, kinds, context)
        raise ArgumentError, "a variant that holds a value is a Hash of one pair, not #{value.size}" unless value.size == 1

        key, held = PAIRS.bind_call(value).fetch(0)
        index = variant_index(Arguments.typed(::Symbol, key), name, names)
        kind, *parts = kinds.fetch(index)
        raise ArgumentError, "#{name}::#{key} holds nothing: give :#{key}" if kind == :unit

        context.tokens << index
        enter(value, context.path, context.pending)
        case kind
        when :newtype then context.pending << (_ = parts.fetch(0)) << held
        when :tuple then items(held, (_ = parts.fetch(0)), "tuple variant #{name}::#{key}", context)
        else fields(held, context.classes.fetch((_ = parts.fetch(0))), (_ = parts.fetch(2)), context)
        end
      end

      def self.variant_index(symbol, name, names)
        names.index(symbol.name) or raise ArgumentError, "no variant #{symbol} in enum #{name}: #{names.join(', ')}"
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

      private_class_method :walk, :enter, :cycle, :pass, :place, :any_into, :nothing, :option, :sequence, :items, :map,
        :instance, :fields, :variant, :held_variant, :variant_index
    end
    private_constant :Tokens
  end
end
