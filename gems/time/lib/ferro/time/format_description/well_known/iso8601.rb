# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    module FormatDescription
      module WellKnown
        #--
        # SPDX-SnippetBegin
        # SPDX-License-Identifier: MIT OR Apache-2.0
        # SPDX-SnippetCopyrightText: Jacob Pratt et al.
        # SPDX-SnippetComment: Iso8601, its configuration, and their docs from
        #   time 0.3.55 src/format_description/well_known/iso8601.rs and
        #   iso8601/adt_hack.rs
        #++

        class Iso8601
          def self.dup
            self
          end

          def self.clone(freeze: true)
            raise ArgumentError, "can't unfreeze #{name}" if freeze == false

            self
          end

          def initialize(config)
            raise TypeError, "no implicit conversion of #{config.class} into #{Config}" unless config.is_a?(Config)

            @config = config
            freeze
          end

          def ==(other)
            other.is_a?(Iso8601) && other.config.__send__(:settings) == @config.__send__(:settings)
          end

          def debug
            Native.iso8601_debug(@config.__send__(:settings))
          end

          def dup
            self
          end

          def clone(freeze: true)
            raise ArgumentError, "can't unfreeze #{self.class.name}" if freeze == false

            self
          end

          protected attr_reader :config # :nodoc:

          DEFAULT = new(Config::DEFAULT)

          PARSING = new(Config.__send__(:with, [0, false, false, 0, 0, 0, 0]))

          DATE = new(Config::DEFAULT.set_formatted_components(FormattedComponents::Date))

          TIME = new(Config::DEFAULT.set_formatted_components(FormattedComponents::Time))

          OFFSET = new(Config::DEFAULT.set_formatted_components(FormattedComponents::Offset))

          DATE_TIME = new(Config::DEFAULT.set_formatted_components(FormattedComponents::DateTime))

          DATE_TIME_OFFSET = new(Config::DEFAULT)

          TIME_OFFSET = new(Config::DEFAULT.set_formatted_components(FormattedComponents::TimeOffset))
        end

        #--
        # SPDX-SnippetEnd
        #++
      end
    end
  end
end
