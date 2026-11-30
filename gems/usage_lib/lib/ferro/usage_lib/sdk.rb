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
    # SPDX-SnippetComment: usage-lib 7.4.1's sdk, src/sdk/mod.rs:1-44,
    #   src/sdk/python/mod.rs:1-49, and src/sdk/typescript/mod.rs:1-45
    #++

    module Sdk
      class SdkLanguage
        extend Model::FieldlessEnum
        include Model::Variant

        variants :TypeScript, :Python

        def debug
          Native.sdk_language_debug(name)
        end
      end

      class SdkOptions < Data.define(:language, :package_name, :source_file)
        include Model::ByIdentity

        def debug
          Native.sdk_options_debug(Sdk.__send__(:members_of, self))
        end
      end

      class SdkFile < Data.define(:path, :content)
        include Model::ByIdentity

        def debug
          Native.sdk_file_debug(Arguments.path(path), Arguments.string(content))
        end
      end

      class SdkOutput < Data.define(:files)
        include Model::ByIdentity

        def debug
          Native.sdk_output_debug(files.map { |file| [Arguments.path(file.path), Arguments.string(file.content)] })
        end
      end

      def self.generate(spec, opts)
        Sdk.__send__(:output, Native.sdk_generate(spec, Sdk.__send__(:members_of, opts)))
      end

      module Python
        def self.generate(spec, opts)
          Sdk.__send__(:output, Native.sdk_python_generate(spec, Sdk.__send__(:members_of, opts)))
        end
      end

      module Typescript
        def self.generate(spec, opts)
          Sdk.__send__(:output, Native.sdk_typescript_generate(spec, Sdk.__send__(:members_of, opts)))
        end
      end

      private_class_method def self.members_of(opts)
        raise TypeError, "wrong argument type #{opts.class} (expected #{SdkOptions})" unless opts.is_a?(SdkOptions)

        language = opts.language
        raise TypeError, "wrong argument type #{language.class} (expected #{SdkLanguage})" unless language.is_a?(SdkLanguage)

        [
          language.name,
          opts.package_name && Arguments.string(opts.package_name),
          opts.source_file && Arguments.string(opts.source_file),
]
      end

      private_class_method def self.output(files)
        SdkOutput.new(files.map { |path, content| SdkFile.new(path.freeze, content.freeze) }.freeze)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
