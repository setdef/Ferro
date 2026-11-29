# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Usage
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: usage-lib 7.4.1's sdk, src/sdk/mod.rs:1-44,
    #   src/sdk/python/mod.rs:1-49, and src/sdk/typescript/mod.rs:1-45
    #++

    # Client libraries for a spec's program, which run the program and
    # read what it prints: Rust's module <tt>usage::sdk</tt>, which the
    # usage CLI's <tt>usage generate sdk</tt> runs.
    #
    # Sdk.generate answers an SdkOutput, whose files a caller writes under
    # a directory of its choosing.
    #
    # === Example
    #
    #   options = Ferro::Usage::Sdk::SdkOptions.new(Ferro::Usage::Sdk::SdkLanguage::Python, nil, nil)
    #   Ferro::Usage::Sdk.generate(spec, options).files.each do |file|
    #     File.write(File.join("sdk", file.path), file.content)
    #   end
    module Sdk
      # The language of a client library: TypeScript or Python. Mirrors
      # usage's +SdkLanguage+ (<tt>src/sdk/mod.rs:15-19</tt>).
      class SdkLanguage
        extend Model::FieldlessEnum
        include Model::Variant

        variants :TypeScript, :Python

        # usage's derived +Debug+ text for the variant: its name.
        def debug
          Native.sdk_language_debug(name)
        end
      end

      # What to generate. Mirrors usage's +SdkOptions+ (<tt>src/sdk/mod.rs:21-26</tt>),
      # a struct of public fields, so a +Data+ value.
      #
      # [language] SdkLanguage.
      # [package_name] String, the library's name, or +nil+ for the spec's
      #   +bin+.
      # [source_file] String for the files' <tt>@generated</tt> comment,
      #   or +nil+.
      class SdkOptions < Data.define(:language, :package_name, :source_file)
        ##
        # usage's derived +Debug+ text, formatted by Rust.
        def debug
          Native.sdk_options_debug(Sdk.__send__(:members_of, self))
        end
      end

      # One file of a client library. Mirrors usage's +SdkFile+
      # (<tt>src/sdk/mod.rs:33-37</tt>).
      #
      # [path] String, relative to the library's directory, such as
      #   <tt>"client.py"</tt>.
      # [content] String.
      class SdkFile < Data.define(:path, :content)
        ##
        # usage's derived +Debug+ text, formatted by Rust.
        def debug
          Native.sdk_file_debug(Arguments.path(path), Arguments.string(content))
        end
      end

      # The files of a client library. Mirrors usage's +SdkOutput+
      # (<tt>src/sdk/mod.rs:28-31</tt>).
      #
      # [files] Array of SdkFile.
      class SdkOutput < Data.define(:files)
        ##
        # usage's derived +Debug+ text, formatted by Rust.
        def debug
          Native.sdk_output_debug(files.map { |file| [Arguments.path(file.path), Arguments.string(file.content)] })
        end
      end

      # The client library for +spec+'s program in <tt>opts.language</tt>.
      # Mirrors <tt>sdk::generate</tt> (<tt>src/sdk/mod.rs:39-44</tt>).
      #
      # [spec] Spec.
      # [opts] SdkOptions.
      def self.generate(spec, opts)
        Sdk.__send__(:output, Native.sdk_generate(spec, Sdk.__send__(:members_of, opts)))
      end

      # The Python client: <tt>types.py</tt>, <tt>client.py</tt>,
      # <tt>runtime.py</tt>, and <tt>__init__.py</tt>.
      module Python
        # The Python client library for +spec+'s program, whatever
        # <tt>opts.language</tt> says. Mirrors <tt>sdk::python::generate</tt>
        # (<tt>src/sdk/python/mod.rs:23-49</tt>).
        #
        # [spec] Spec.
        # [opts] SdkOptions.
        def self.generate(spec, opts)
          Sdk.__send__(:output, Native.sdk_python_generate(spec, Sdk.__send__(:members_of, opts)))
        end
      end

      # The TypeScript client: <tt>types.ts</tt>, <tt>client.ts</tt>,
      # <tt>runtime.ts</tt>, and <tt>index.ts</tt>.
      module Typescript
        # The TypeScript client library for +spec+'s program, whatever
        # <tt>opts.language</tt> says. Mirrors <tt>sdk::typescript::generate</tt>
        # (<tt>src/sdk/typescript/mod.rs:10-35</tt>).
        #
        # [spec] Spec.
        # [opts] SdkOptions.
        def self.generate(spec, opts)
          Sdk.__send__(:output, Native.sdk_typescript_generate(spec, Sdk.__send__(:members_of, opts)))
        end
      end

      # The members of +opts+, an SdkOptions, as the native layer takes
      # them.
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

      # The SdkOutput of the native layer's files, each a path and its
      # content.
      private_class_method def self.output(files)
        SdkOutput.new(files.map { |path, content| SdkFile.new(path.freeze, content.freeze) }.freeze)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
