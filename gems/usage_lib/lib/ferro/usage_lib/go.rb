# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module UsageLib
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: usage-lib 7.5.0's go, src/go/mod.rs:1-100, :1786-1796,
    #   and src/go/types.rs:1-45
    #++

    module Go
      class GoOptions < Data.define(:package)
        include Model::ByIdentity

        def self.default
          new(package: Native.go_options_default)
        end

        def debug
          Native.go_options_debug(package && Arguments.string(package))
        end
      end

      class ValueType
        extend Model::FieldlessEnum
        include Model::Variant

        variants :Int, :Int64, :Uint64, :Float64, :Bool, :Duration

        def self.from_str(text)
          name, message = Native.go_value_type_from_str(Arguments.string(text))
          raise message.to_s unless name

          _ = const_get(name, false)
        end

        def debug
          Native.go_value_type_debug(name)
        end
      end

      def self.generate(spec, opts)
        Native.go_generate(spec, Go.__send__(:package_of, opts))
      end

      def self.generate_with_types(spec, opts, field_types)
        types = Hash.try_convert(field_types)
        raise TypeError, "no implicit conversion of #{field_types.class} into Hash" unless types

        pairs = types.map do |key, type|
          raise TypeError, "wrong argument type #{type.class} (expected #{ValueType})" unless type.is_a?(ValueType)

          [Arguments.string(key), type.name] #: [String, String]
        end
        source, message = Native.go_generate_with_types(spec, Go.__send__(:package_of, opts), pairs)
        raise message.to_s unless source

        source
      end

      def self.is_valid_package(name)
        Native.go_is_valid_package(Arguments.string(name))
      end

      private_class_method def self.package_of(opts)
        raise TypeError, "wrong argument type #{opts.class} (expected #{GoOptions})" unless opts.is_a?(GoOptions)

        opts.package && Arguments.string(opts.package)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
