# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require_relative "error_variant"

module Ferro
  module Usage
    class Error < StandardError
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: MIT
      # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
      # SPDX-SnippetComment: EnumParseError, UsageErr, and their Display texts,
      #   from usage-lib 7.4.1 src/error.rs:6-169
      #++

      class EnumParseError < StandardError
        extend ErrorVariant
        include ErrorVariant::Methods

        tuple_fields :text

        def initialize(text)
          build({ field0: text })
        end
      end

      class UsageErr < StandardError
        extend ErrorVariant
        include ErrorVariant::Methods

        class InvalidFlag < UsageErr
          struct_fields token: :text, reason: :text, span: :span, input: :text

          def initialize(token:, reason:, span:, input:)
            build({ token:, reason:, span:, input: })
          end
        end

        class MissingFlag < UsageErr
          tuple_fields :text

          def initialize(text)
            build({ field0: text })
          end
        end

        class DuplicateFlag < UsageErr
          tuple_fields :text

          def initialize(text)
            build({ field0: text })
          end
        end

        class MissingGroup < UsageErr
          struct_fields group: :text, members: :text

          def initialize(group:, members:)
            build({ group:, members: })
          end
        end

        class InvalidInput < UsageErr
          tuple_fields :text, :span, :named

          def initialize(text, span, source)
            build({ field0: text, field1: span, field2: source })
          end
        end

        class InvalidSpec < UsageErr
          tuple_fields :text

          def initialize(text)
            build({ field0: text })
          end
        end

        class MissingArg < UsageErr
          tuple_fields :text

          def initialize(text)
            build({ field0: text })
          end
        end

        class MissingClauseArg < UsageErr
          struct_fields clause: :text, instance: :int, arg: :text

          def initialize(clause:, instance:, arg:)
            build({ clause:, instance:, arg: })
          end
        end

        class MissingSubcommand < UsageErr
          tuple_fields :text, :text

          def initialize(text, text2)
            build({ field0: text, field1: text2 })
          end
        end

        class ArgRequiresDoubleDash < UsageErr
          tuple_fields :text

          def initialize(text)
            build({ field0: text })
          end
        end

        class Help < UsageErr
          tuple_fields :text

          def initialize(text)
            build({ field0: text })
          end
        end

        class Version < UsageErr
          tuple_fields :text

          def initialize(text)
            build({ field0: text })
          end
        end

        class Miette < UsageErr
          tuple_fields :miette

          def initialize(error)
            build({ field0: error })
          end
        end

        class IO < UsageErr
          tuple_fields :io

          def initialize(io_error)
            build({ field0: io_error })
          end
        end

        class Strum < UsageErr
          tuple_fields :enum_parse

          def initialize(error)
            build({ field0: error })
          end
        end

        class FromUtf8Error < UsageErr
          tuple_fields :bytes

          def initialize(bytes)
            build({ field0: bytes })
          end
        end

        class TeraError < UsageErr
          tuple_fields :none

          def initialize(error)
            build({ field0: error })
          end
        end

        class KdlError < UsageErr
          tuple_fields :none

          def initialize(error)
            build({ field0: error })
          end
        end

        class FileError < UsageErr
          tuple_fields :io, :text

          def initialize(io_error, text)
            build({ field0: io_error, field1: text })
          end
        end

        class ShellError < UsageErr
          tuple_fields :text

          def initialize(text)
            build({ field0: text })
          end
        end

        class VarArgTooFew < UsageErr
          struct_fields name: :text, min: :int, got: :int

          def initialize(name:, min:, got:)
            build({ name:, min:, got: })
          end
        end

        class VarArgTooMany < UsageErr
          struct_fields name: :text, max: :int, got: :int

          def initialize(name:, max:, got:)
            build({ name:, max:, got: })
          end
        end

        class VarFlagTooFew < UsageErr
          struct_fields name: :text, min: :int, got: :int

          def initialize(name:, min:, got:)
            build({ name:, min:, got: })
          end
        end

        class VarFlagTooMany < UsageErr
          struct_fields name: :text, max: :int, got: :int

          def initialize(name:, max:, got:)
            build({ name:, max:, got: })
          end
        end

        class InvalidPath < UsageErr
          tuple_fields :text

          def initialize(text)
            build({ field0: text })
          end
        end

        class InvalidView < UsageErr
          tuple_fields :text

          def initialize(text)
            build({ field0: text })
          end
        end

        class InvalidOutput < UsageErr
          tuple_fields :text

          def initialize(text)
            build({ field0: text })
          end
        end

        class InvalidValue < UsageErr
          struct_fields name: :text, value: :text, reason: :text

          def initialize(name:, value:, reason:)
            build({ name:, value:, reason: })
          end
        end

        class UnsupportedShell < UsageErr
          tuple_fields :text

          def initialize(text)
            build({ field0: text })
          end
        end

        class MissingMountOutput < UsageErr
          tuple_fields :text

          def initialize(text)
            build({ field0: text })
          end
        end

        class UnknownEnv < UsageErr
          struct_fields prefix: :text, names: :names

          def initialize(prefix:, names:)
            build({ prefix:, names: })
          end
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
