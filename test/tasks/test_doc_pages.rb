# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "tmpdir"
require_relative "../../tasks/doc_pages"

# Tests the check that a gem's RDoc, built as RubyGems builds it, has no
# page for a constant Ruby keeps private (docs/contributors/design/gate.md,
# "Doc comments in sig/"): RubyGems' hook renders every class and module it
# reads, +:nodoc:+ ones too, and each page's constant is looked up in the
# loaded gem.
class TestDocPages < Minitest::Test
  GEMSPEC = <<~RUBY
    Gem::Specification.new do |spec|
      spec.name = "demo"
      spec.version = "0.1.0"
      spec.summary = "A demo"
      spec.authors = ["Nobody"]
      spec.files = Dir.glob("{lib,sig}/**/*", base: __dir__) + ["README.rdoc"]
      spec.require_paths = ["lib"]
      spec.rdoc_options = ["--main", "README.rdoc"%<options>s]
      spec.extra_rdoc_files = ["README.rdoc"]
    end
  RUBY

  LIB = <<~RUBY
    # frozen_string_literal: true

    # The demo.
    module Demo
      require_relative "demo/internal/secret"
      require_relative "demo/hidden"

      # Public.
      class Shown
      end

      # Defined in this file, and private.
      class Inline # :nodoc:
      end
      private_constant :Inline
    end
  RUBY

  SECRET = <<~RUBY
    # frozen_string_literal: true

    module Demo
      module Secret # :nodoc:
      end
      private_constant :Secret
    end
  RUBY

  HIDDEN = <<~RUBY
    # frozen_string_literal: true

    module Demo
      # Not private.
      module Named # :nodoc:
      end
    end
  RUBY

  def test_each_page_for_a_private_constant_is_named
    with_gem do |dir|
      assert_equal [
        "Demo::Inline (lib/demo.rb): RubyGems' RDoc builds a page for it, and Ruby makes its constant private",
        "Demo::Secret (lib/demo/internal/secret.rb): RubyGems' RDoc builds a page for it, and Ruby makes its constant private",
      ], DocPages.violations(dir, requires: ["demo"])
    end
  end

  # The gemspec's +rdoc_options+ leave out the folder that holds the
  # private constants. A public +:nodoc:+ module is no private constant,
  # and the check does not name it.
  def test_a_gem_whose_gemspec_excludes_its_internal_folder_passes
    with_gem(options: ', "--exclude", "\\\\Alib/demo/internal/"', inline: false) do |dir|
      assert_empty DocPages.violations(dir, requires: ["demo"])
    end
  end

  def test_a_gem_that_fails_to_load_fails_the_check
    with_gem do |dir|
      File.write(File.join(dir, "lib/demo.rb"), "raise 'broken'\n")

      error = assert_raises(RuntimeError) { DocPages.violations(dir, requires: ["demo"]) }
      assert_match(/broken/, error.message)
    end
  end

  private def with_gem(options: "", inline: true)
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "lib/demo/internal"))
      File.write(File.join(dir, "demo.gemspec"), format(GEMSPEC, options:))
      File.write(File.join(dir, "README.rdoc"), "= Demo\n")
      lib = inline ? LIB : LIB.sub(/^\n *# Defined in this file.*?private_constant :Inline\n/m, "")
      File.write(File.join(dir, "lib/demo.rb"), lib)
      File.write(File.join(dir, "lib/demo/internal/secret.rb"), SECRET)
      File.write(File.join(dir, "lib/demo/hidden.rb"), HIDDEN)
      yield dir
    end
  end
end
