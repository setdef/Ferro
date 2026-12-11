# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "tmpdir"
require_relative "../../tasks/doc_entries"

# Tests the check that every public method a gem's public classes and
# modules answer has an entry in ri and the HTML reference
# (docs/contributors/design/gate.md, "Doc comments in sig/"): RDoc 8.1 runs
# over the files the gemspec gives it, as RubyGems runs it, and each method
# Ruby answers is looked for where ri looks for it.
class TestDocEntries < Minitest::Test
  GEMSPEC = <<~RUBY
    Gem::Specification.new do |spec|
      spec.name = "demo"
      spec.version = "0.1.0"
      spec.summary = "A demo"
      spec.authors = ["Nobody"]
      spec.files = Dir.glob("{lib,sig}/**/*", base: __dir__) + ["README.rdoc"]
      spec.require_paths = ["lib"]
      spec.rdoc_options = ["--main", "README.rdoc", "--exclude", "\\\\Alib/demo/internal/"]
      spec.extra_rdoc_files = ["README.rdoc"] + spec.files.grep(%r{\\Asig/.*\\.rbs\\z}).grep_v(%r{/internal\\.rbs\\z})
    end
  RUBY

  # A private mixin, a public base class, a Data class, and a module of
  # functions, as a gem's lib/ defines them.
  LIB = <<~RUBY
    # frozen_string_literal: true

    require_relative "demo/internal/frozen"

    module Demo
      class Base
        def self.from(value)
          new
        end

        def shared
          1
        end
      end

      module Shown
        def shown
          3
        end
      end

      class Cmd < Base
        include Frozen
        include Comparable
        include Shown

        def <=>(other)
          0
        end
      end

      Point = Data.define(:x)

      module Functions
        module_function

        def parse(text)
          text
        end
      end

      class Hidden
        include Frozen
      end
      private_constant :Hidden
    end
  RUBY

  FROZEN = <<~RUBY
    # frozen_string_literal: true

    module Demo
      module Frozen
        def dup
          self
        end
      end
      private_constant :Frozen
    end
  RUBY

  SIG = <<~RBS
    # A demo.
    module Demo
      # A base.
      class Base
        # Makes one.
        def self.from: (untyped value) -> Base

        # Shares.
        def shared: () -> Integer
      end

      # Shows.
      module Shown
        # Shows it.
        def shown: () -> Integer
      end

      # A command.
      class Cmd < Base
        include Comparable
        include Shown

        # Compares.
        def <=>: (untyped other) -> Integer
      end

      # A point.
      class Point < Data
        # Makes one.
        def self.new: (Integer x) -> Point

        # The x.
        attr_reader x: Integer
      end

      # Functions.
      module Functions
        # Parses.
        def self.parse: (String text) -> String
      end
    end
  RBS

  # SIG, with Cmd declaring the copy of Frozen's method it defines.
  DECLARED = SIG.sub("    # Compares.\n", "    # Copies.\n    def dup: () -> self\n\n    # Compares.\n")

  INTERNAL = <<~RBS
    module Demo
      module Frozen
        def dup: () -> self
      end

      class Cmd
        include Frozen
      end

      class Hidden
        include Frozen
      end
    end
  RBS

  # Cmd#dup comes from a module RDoc never reads, so ri finds it nowhere.
  # What Ruby defines (Comparable#between?, Object#frozen?), what Cmd takes
  # from Base, whose page lists it, Data's readers, and a module's
  # functions are all where ri looks; a private class is no caller's.
  def test_each_public_method_from_a_module_rdoc_never_reads_is_named
    with_gem(sig: SIG) do |dir|
      assert_equal ["Demo::Cmd#dup (from Demo::Frozen): neither ri nor the HTML reference has an entry for it"],
        DocEntries.violations(dir, namespace: "Demo", requires: ["demo"])
    end
  end

  # ri looks a method up through the ancestors RDoc read, so a public
  # module that neither lib/ nor sig/ says the class includes hides what
  # the class takes from it.
  def test_a_method_from_a_module_rdoc_does_not_know_the_class_includes_is_named
    with_gem(sig: DECLARED.sub("    include Shown\n", ""), copy: true, dynamic: true) do |dir|
      assert_equal ["Demo::Cmd#shown (from Demo::Shown): neither ri nor the HTML reference has an entry for it"],
        DocEntries.violations(dir, namespace: "Demo", requires: ["demo"])
    end
  end

  def test_a_gem_whose_classes_declare_what_they_answer_passes
    with_gem(sig: DECLARED, copy: true) do |dir|
      assert_empty DocEntries.violations(dir, namespace: "Demo", requires: ["demo"])
    end
  end

  def test_a_gem_that_fails_to_load_fails_the_check
    with_gem(sig: SIG) do |dir|
      File.write(File.join(dir, "lib/demo.rb"), "raise 'broken'\n")

      error = assert_raises(RuntimeError) { DocEntries.violations(dir, namespace: "Demo", requires: ["demo"]) }
      assert_match(/broken/, error.message)
    end
  end

  # With +copy+, Cmd defines its own copy of Frozen's methods, which its
  # signature then declares, instead of including the module. With
  # +dynamic+, Cmd includes Shown in a way RDoc cannot read.
  private def with_gem(sig:, copy: false, dynamic: false)
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "lib/demo/internal"))
      FileUtils.mkdir_p(File.join(dir, "sig"))
      File.write(File.join(dir, "demo.gemspec"), GEMSPEC)
      File.write(File.join(dir, "README.rdoc"), "= Demo\n")
      lib = copy ? LIB.sub("    include Frozen\n    include Comparable", "    define_method(:dup, Frozen.instance_method(:dup))\n    include Comparable") : LIB
      lib = lib.sub("    include Shown\n", "    [Shown].each { |mod| include mod }\n") if dynamic
      File.write(File.join(dir, "lib/demo.rb"), lib)
      File.write(File.join(dir, "lib/demo/internal/frozen.rb"), FROZEN)
      File.write(File.join(dir, "sig/demo.rbs"), sig)
      File.write(File.join(dir, "sig/internal.rbs"), INTERNAL)
      yield dir
    end
  end
end
