# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "internal/variants"
require_relative "internal/instants"

module Ferro
  module Tao
    module StartCause
      require_relative "internal/start_cause/value"

      Poll = Value.__send__(:new, :Poll)

      Init = Value.__send__(:new, :Init)

      class ResumeTimeReached
        include Variants::Fields
        include StartCause

        private_class_method :new

        def initialize(start, requested_resume, debug, kept) # :nodoc:
          @debug = debug
          @kept = kept
          hold({ start:, requested_resume: })
        end

        def start
          @fields.fetch(:start)
        end

        def requested_resume
          @fields.fetch(:requested_resume)
        end

        def deconstruct_keys(keys)
          keys ? @fields.slice(*keys) : @fields
        end

        def ==(other)
          other.instance_of?(self.class) && other.deconstruct_keys(nil) == @fields
        end

        private attr_reader :kept # :nodoc:
      end

      class WaitCancelled
        include Variants::Fields
        include StartCause

        private_class_method :new

        def initialize(start, requested_resume, debug, kept) # :nodoc:
          @debug = debug
          @kept = kept
          hold({ start:, requested_resume: })
        end

        def start
          @fields.fetch(:start)
        end

        def requested_resume
          @fields.fetch(:requested_resume)
        end

        def deconstruct_keys(keys)
          keys ? @fields.slice(*keys) : @fields
        end

        def ==(other)
          other.instance_of?(self.class) && other.deconstruct_keys(nil) == @fields
        end

        private attr_reader :kept # :nodoc:
      end

      def debug
        @debug || @name.to_s
      end

      def dup
        self
      end

      def clone(freeze: nil)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      def self.from_native(raw) # :nodoc:
        name, start, resume, debug, kept = raw
        case name
        when :Poll then Poll
        when :Init then Init
        when :ResumeTimeReached
          ResumeTimeReached.__send__(:new, Instants.from_offset(start), Instants.from_offset(resume || 0), debug.freeze, kept)
        when :WaitCancelled
          WaitCancelled.__send__(:new, Instants.from_offset(start), resume && Instants.from_offset(resume), debug.freeze, kept)
        else raise ArgumentError, "no StartCause variant #{name}"
        end
      end

      def self.to_native(cause) # :nodoc:
        case cause
        when Value then [cause.__send__(:name)]
        when ResumeTimeReached, WaitCancelled then [:Kept, cause.__send__(:kept)]
        else raise Variants.refusal(cause, self)
        end
      end
      private_class_method :from_native, :to_native
    end
  end
end
