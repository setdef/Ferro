# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Url
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    # SPDX-SnippetComment: PathSegmentsMut, its methods, and their docs from
    #   url 2.5.9 src/path_segments.rs:14-267
    #++

    class PathSegmentsMut
      private_class_method :new

      def initialize(url) # :nodoc:
        @url = url
        @start = Native.url_clone(Arguments.native(url))
        @operations = []
        @dropped = false
        @no_clone = Native.no_clone
      end

      def clear
        run([:clear])
      end

      def pop_if_empty
        run([:pop_if_empty])
      end

      def pop
        run([:pop])
      end

      def push(segment)
        run([:push, segment])
      end

      def extend(segments)
        run([:extend, Arguments.as_ref_strs(segments, "segments")])
      end

      def debug
        open!
        Native.path_segments_mut_debug(@start, @operations)
      end

      private def run(operation)
        open!
        @url.__send__(:writable!)
        Native.url_path_segments_mut(Arguments.native(@url), operation)
        @operations << record(operation)
        self
      end

      private def record(operation)
        operation.map do |part|
          case part
          when Symbol then part
          when Array then part.map { |segment| frozen_copy(segment) }.freeze
          else frozen_copy(part)
          end
        end.freeze
      end

      private def frozen_copy(segment)
        # Ruby 4.0 on Windows, where a C long is 32 bits, raises ArgumentError
        # in String#freeze of a String of 2**31 - 1 bytes, its longest, since
        # it resizes the buffer. Kernel#freeze freezes the copy without that.
        Kernel.instance_method(:freeze).bind_call(Arguments.copy(String(segment)))
      end

      private def drop
        @dropped = true
      end

      private def initialize_copy(_source)
        raise TypeError, "can't copy #{self.class}: url's PathSegmentsMut is not Clone"
      end

      private def open!
        raise IOError, "PathSegmentsMut dropped at the end of Url#path_segments_mut's block" if @dropped
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
