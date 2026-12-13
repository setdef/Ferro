# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "error"
require_relative "hint"
require_relative "server_information"
require_relative "action_response"
require_relative "builder"
require_relative "notification"
require_relative "notification_handle"

# notify-rust compiles these only for its XDG platforms, all(unix,
# not(target_os = "macos")), and the native extension reports which
# platform it was built for.
return unless Ferro::NotifyRust.const_get(:PLATFORM) == :linux

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: the XDG API and its documentation from
    #   notify-rust 4.19.0 src/xdg/mod.rs, src/image.rs, src/hints.rs:53-55,
    #   src/notification.rs:178-183, 214-223, 304-347, 415-419,
    #   547-565, src/lib.rs:237-244, and src/miniver.rs:4-45
    #++

    class Error
      if NotifyRust::FEATURES.intersect?(%w[d d_vendored])
        class Dbus < Error
        end
      end

      class Image < Error
      end
    end

    class ImageError < StandardError
      def debug
        @debug
      end

      def description
        warn "use the Display impl or to_string()", category: :deprecated, uplevel: 1
        Native.image_error_std.first
      end

      def source
        nil
      end

      class TooBig < ImageError
        def debug
          @debug || Native.image_error_debug(:TooBig)
        end
      end

      class WrongDataSize < ImageError
        def debug
          @debug || Native.image_error_debug(:WrongDataSize)
        end
      end

      class CantOpen < ImageError
        def source
          case @source
          in [:io, Integer => code, _] then SystemCallError.new(nil, code)
          in [:io, nil, String => text] then IOError.new(text)
          in [:text, String => text] then RuntimeError.new(text)
          else nil
          end
        end
      end

      class CantConvert < ImageError
        def debug
          @debug || Native.image_error_debug(:CantConvert)
        end
      end
    end

    class Image
      private_class_method :new, :native_from_rgb, :native_from_rgba, :native_open

      def self.from_rgb(width, height, data)
        native_from_rgb(width, height, data).freeze
      end

      def self.from_rgba(width, height, data)
        native_from_rgba(width, height, data).freeze
      end

      def self.open(path)
        native_open(File.path(path)).freeze
      end

      def ==(other)
        native_equal(other)
      end

      alias eql? ==

      def hash
        native_hash
      end

      def dup
        native_clone.freeze
      end

      def clone(freeze: nil)
        raise ArgumentError, "unexpected value for freeze: #{freeze.class}" unless freeze.nil? || true.equal?(freeze) || false.equal?(freeze)

        dup
      end

      def debug
        native_debug
      end
    end

    module Hint
      class ImageData
        include TupleVariant
        include Hint

        def initialize(value)
          hold(Field.of(Image, value))
        end
      end
    end

    class DbusStack
      include CopyValue

      private_class_method :new

      def initialize(name) # :nodoc:
        @name = name
        freeze
      end

      def debug
        Native.dbus_stack_debug(@name)
      end

      Dbus = new(:Dbus)

      Zbus = new(:Zbus)
    end

    module Builder
      def hint(hint)
        raise TypeError, "no implicit conversion of #{hint.class} into Ferro::NotifyRust::Hint" unless hint.is_a?(Hint)

        __send__(:native_hint, (_ = hint).__send__(:to_native))
        self
      end

      def hints
        Set.new(__send__(:native_field, :hints).map { |tag| Hint.__send__(:from_native, tag) }).freeze
      end

      def hints=(hints)
        argument = _ = hints
        raise TypeError, "no implicit conversion of #{argument.nil? ? 'nil' : argument.class} into Enumerable" unless argument.respond_to?(:map)

        __send__(:native_set_field, :hints, hints.map do |hint|
          raise TypeError, "no implicit conversion of #{hint.class} into Ferro::NotifyRust::Hint" unless hint.is_a?(Hint)

          (_ = hint).__send__(:to_native)
        end)
      end

      def image_data(image)
        __send__(:native_image_data, image)
        self
      end

      def image(path)
        __send__(:native_image, File.path(path))
        self
      end

      def show_debug(&)
        warn "this was never meant to be public API", category: :deprecated, uplevel: 1
        NotificationHandle.__send__(:scope, __send__(:native_show_debug), :show_debug, &)
      end
    end

    class NotificationHandle
      def id
        native_handle_id
      end

      def close
        native_close
        nil
      end

      def update
        native_update
        nil
      end
    end

    class Version < Data.define(:major, :minor)
      include Comparable
      include HashByIdentity

      private_class_method :new, :[]

      def self.from_str(string)
        major, minor = Native.version_from_str(string)
        new(major, minor)
      end

      def <=>(other)
        return unless other.is_a?(Version)

        [major, minor] <=> [other.major, other.minor]
      end

      def max(other)
        Ordering.greater?(self, other, Version) ? self : other
      end

      def min(other)
        Ordering.greater?(self, other, Version) ? other : self
      end

      def debug
        Native.version_debug(major, minor)
      end
    end

    # SPEC_VERSION asks the server the first time it is named, so it
    # loads then, as notify-rust's lazy static does.
    autoload :SPEC_VERSION, "ferro/notify_rust/spec_version"

    def self.get_capabilities
      Native.get_capabilities
    end

    def self.get_server_information
      name, vendor, version, spec_version = Native.get_server_information
      ServerInformation.new(name:, vendor:, version:, spec_version:)
    end

    def self.handle_action(id)
      raise ArgumentError, "no block given; handle_action calls it with the response" unless block_given?

      tag = Native.handle_action(id)
      yield ActionResponse.__send__(:from_native, tag) unless tag.nil?
      nil
    end

    def self.dbus_stack
      DbusStack.const_get(Native.dbus_stack, false)
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
