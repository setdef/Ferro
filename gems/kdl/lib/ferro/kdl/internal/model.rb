# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    module Model # :nodoc:
      SCALARS = %i[
        any bool i8 i16 i32 i64 i128 u8 u16 u32 u64 u128 f32 f64 char string bytes unit ignored_any
      ].freeze
      MOST_TUPLE = 16
      READING_ONLY = :ignored_any
      WRITING_ONLY = :bytes

      def self.compile(type, reading:)
        # @type var nodes: Array[node]
        nodes = []
        # @type var classes: Array[data_class]
        classes = []
        # @type var seen: Hash[Object, Integer]
        seen = ::Hash.new.compare_by_identity
        # @type var pending: Array[Object]
        pending = []
        index_of(type, seen, pending)
        until pending.empty?
          described = pending.shift
          nodes[seen.fetch(described)] = node(described, reading, seen, pending, classes)
        end
        cycle = Cycle.find(nodes, reading)
        raise ArgumentError, "cycle: #{cycle}" if cycle

        [nodes, classes]
      end

      def self.index_of(described, seen, pending)
        seen.fetch(described) do
          seen[described] = seen.size
          pending << described
          seen.size - 1
        end
      end

      def self.node(described, reading, seen, pending, classes)
        case described
        when ::Symbol then scalar(described, reading)
        when ::Array then composite(described, seen, pending, classes)
        else raise TypeError, "no implicit conversion of #{Arguments.shown(described)} into a serde type"
        end
      end

      def self.scalar(kind, reading)
        raise ArgumentError, "no serde type :#{kind}" unless SCALARS.include?(kind)
        raise ArgumentError, ":#{kind} has no Deserialize in serde, so De takes none" if reading && kind == WRITING_ONLY
        raise ArgumentError, ":#{kind} has no Serialize in serde, so Se takes none" if !reading && kind == READING_ONLY

        [kind]
      end

      def self.composite(described, seen, pending, classes)
        kind, *parts = described
        refer = -> (part) { index_of(part, seen, pending) }
        case kind
        when :option then [:option, refer.(arity(described, parts, 1).fetch(0))]
        when :seq then [:seq, refer.(arity(described, parts, 1).fetch(0))]
        when :map then [:map, *arity(described, parts, 2).map(&refer)]
        when :tuple then [:tuple, tuple(described, parts).map(&refer)]
        when :unit_struct then unit_struct(described, parts, classes)
        when :newtype_struct
          name_and_inner = arity(described, parts, 2)
          [:newtype_struct, text(name_and_inner.fetch(0)), refer.(name_and_inner.fetch(1))]
        when :tuple_struct
          raise ArgumentError, "#{described.inspect} has no name" if parts.empty?

          [:tuple_struct, text(parts.fetch(0)), parts.drop(1).map(&refer)]
        when :struct then structure(described, parts, classes, refer)
        when :enum then enumeration(described, parts, classes, refer)
        else raise ArgumentError, "no serde type #{kind.inspect} for #{described.inspect}"
        end
      end

      def self.arity(described, parts, count)
        return parts if parts.size == count

        raise ArgumentError, "#{described.inspect} takes #{count} parts after its kind, not #{parts.size}"
      end

      def self.tuple(described, items)
        return items if (1..MOST_TUPLE).cover?(items.size)

        raise ArgumentError, "a tuple takes 1 to #{MOST_TUPLE} types, as serde's impls do, not #{items.size}: " \
          "#{described.inspect}"
      end

      def self.unit_struct(described, parts, classes)
        data = data_class(arity(described, parts, 1).fetch(0))
        raise ArgumentError, "a unit struct's class has no members, and #{data} has #{data.members}" unless data.members.empty?

        [:unit_struct, struct_name(data), class_index(data, classes)]
      end

      def self.structure(described, parts, classes, refer)
        class_and_fields = arity(described, parts, 2)
        data = data_class(class_and_fields.fetch(0))
        names, types = fields_of(data, class_and_fields.fetch(1))
        [:struct, struct_name(data), class_index(data, classes), names, types.map(&refer)]
      end

      def self.enumeration(described, parts, classes, refer)
        name_and_variants = arity(described, parts, 2)
        # @type var variants: Hash[Object, Object]
        variants = Arguments.typed(::Hash, name_and_variants.fetch(1))
        name = name_and_variants.fetch(0)
        names = variants.keys.map { |variant| whole(Arguments.typed(::Symbol, variant).name) }
        kinds = variants.values.map { |variant| variant(variant, classes, refer) }
        [:enum, text(name), names, kinds]
      end

      def self.variant(described, classes, refer)
        return [:unit] if described == :unit

        # @type var parts: Array[Object]
        kind, *parts = described.is_a?(::Symbol) ? [described] : Arguments.typed(::Array, described)
        case kind
        when :newtype then [:newtype, refer.(arity(described, parts, 1).fetch(0))]
        when :tuple then [:tuple, parts.map(&refer)]
        when :struct
          class_and_fields = arity(described, parts, 2)
          data = data_class(class_and_fields.fetch(0))
          names, types = fields_of(data, class_and_fields.fetch(1))
          [:struct, class_index(data, classes), names, types.map(&refer)]
        else raise ArgumentError, "no variant #{kind.inspect}: a variant is :unit, [:newtype, type], " \
          "[:tuple, *types], or [:struct, Data class, fields]"
        end
      end

      def self.fields_of(data, fields)
        # @type var fields: Hash[Object, Object]
        fields = Arguments.typed(::Hash, fields)
        members = data.members
        unless fields.size == members.size && members.all? { |member| fields.key?(member) }
          raise ArgumentError, "the fields of #{data} are #{members}, not #{fields.keys}"
        end

        [members.map { |member| whole(member.name) }, members.map { |member| fields.fetch(member) }]
      end

      def self.data_class(klass)
        return _ = klass if klass.is_a?(::Class) && klass < ::Data

        raise TypeError, "no implicit conversion of #{Arguments.shown(klass)} into a Data class"
      end

      def self.struct_name(data)
        name = data.name or raise ArgumentError, "an anonymous Data class has no name for serde"
        name.split("::").last || name
      end

      def self.class_index(data, classes)
        classes.index(data) || ((classes << data).size - 1)
      end

      def self.text(name)
        whole(Arguments.typed(::String, name))
      end

      def self.whole(name)
        # The native layer reads each name through Ruby's symbol table as a
        # C string, which ends at a NUL byte, so a name that holds one would
        # reach serde cut short.
        raise ArgumentError, "#{name.inspect} holds a NUL byte, which the gem cannot pass to serde" if name.include?("\0")

        name
      end

      private_class_method :index_of, :node, :scalar, :composite, :arity, :tuple, :unit_struct, :structure,
        :enumeration, :variant, :fields_of, :data_class, :struct_name, :class_index, :text, :whole

      module Cycle # :nodoc:
        def self.find(nodes, reading)
          # @type var done: Hash[state, true]
          done = {}
          nodes.each_index do |start|
            path = walk([start, nil], nodes, reading, done)
            return path if path
          end
          nil
        end

        def self.walk(start, nodes, reading, done)
          # @type var stack: Array[[state, Array[state]]]
          stack = [[start, steps(start, nodes, reading)]]
          # @type var on_path: Hash[state, true]
          on_path = { start => true }
          until stack.empty?
            state, next_states = stack.fetch(-1)
            following = next_states.shift
            if following.nil?
              stack.pop
              on_path.delete(state)
              done[state] = true
            elsif on_path.key?(following)
              return shown([*stack.map(&:first).drop_while { |each| each != following }, following], nodes)
            elsif !done.key?(following)
              on_path[following] = true
              stack << [following, steps(following, nodes, reading)]
            end
          end
          nil
        end

        def self.steps(state, nodes, reading)
          index, variant = state
          kind, *parts = nodes.fetch(index)
          case kind
          when :option then [[_ = parts.fetch(0), variant]]
          when :newtype_struct then [[_ = parts.fetch(1), variant]]
          when :enum then reading ? variant_steps(parts, variant) : []
          else []
          end
        end

        def self.variant_steps(parts, variant)
          # @type var names: Array[String]
          names = _ = parts.fetch(1)
          # @type var kinds: Array[Array[Symbol | Integer]]
          kinds = _ = parts.fetch(2)
          names.zip(kinds).filter_map do |name, kind|
            held, = kind&.drop(1)
            [_ = held, name] if kind&.first == :newtype && (variant.nil? || variant == name)
          end
        end

        def self.shown(states, nodes)
          states.map do |index, variant|
            kind, *parts = nodes.fetch(index)
            named = (kind == :option) ? "option" : "#{kind} #{parts.first}"
            (variant && kind == :enum) ? "#{named}::#{variant}" : named
          end.join(" holds ")
        end

        private_class_method :walk, :steps, :variant_steps, :shown
      end
      private_constant :Cycle
    end
    private_constant :Model
  end
end
