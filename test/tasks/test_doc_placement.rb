# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "tmpdir"
require_relative "../../tasks/doc_placement"

# Tests the check that keeps a gem's documentation on its signatures
# (docs/contributors/design/gate.md, "Doc comments in sig/"): what it
# refuses in lib/, what it refuses in sig/, and what it leaves alone.
class TestDocPlacement < Minitest::Test
  def test_a_comment_directly_above_a_definition_is_documentation
    source = <<~RUBY
      # frozen_string_literal: true

      module Ferro
        # A thing.
        class Thing
          # Runs.
          def run
          end

          # The limit.
          LIMIT = 3

          # The name.
          attr_reader :name

          # Also runs.
          alias_method :go, :run
        end
      end
    RUBY

    assert_equal [
      "x.rb:4: a comment directly above class Thing",
      "x.rb:6: a comment directly above def run",
      "x.rb:10: a comment directly above the constant LIMIT",
      "x.rb:13: a comment directly above attr_reader",
      "x.rb:16: a comment directly above alias_method",
    ], DocPlacement.ruby("x.rb", source)
  end

  def test_a_comment_above_a_private_definition_counts_too
    source = "class A\n  # Helps.\n  private def help\n  end\n\n  # Mod.\n  module B; end\nend\n"

    assert_equal ["x.rb:2: a comment directly above def help", "x.rb:6: a comment directly above module B"],
      DocPlacement.ruby("x.rb", source)
  end

  # A comment a blank line away, a trailing comment such as +:nodoc:+, and
  # a why-comment inside a body are not RDoc's.
  def test_comments_that_rdoc_does_not_attach_pass
    source = <<~RUBY
      # frozen_string_literal: true

      #--
      # SPDX-SnippetBegin
      #++

      class Thing
        def run # :nodoc:
          # The crate panics on an empty string, so refuse it here.
          nil
        end
      end
    RUBY

    assert_empty DocPlacement.ruby("x.rb", source)
  end

  def test_an_rdoc_directive_is_documentation_wherever_it_is
    source = "class Thing < Data.define(:width)\n  ##\n  # :attr_reader: width\n  # The width.\n\n  #\n  # :method: go\nend\n"

    assert_equal ["x.rb:3: an RDoc directive", "x.rb:7: an RDoc directive"], DocPlacement.ruby("x.rb", source)
  end

  # RDoc 8.1 ignores a private line in a signature file, so the members
  # after it would be published as public.
  def test_a_private_or_public_line_in_a_signature_is_refused
    source = "module A\n  class B\n    def a: () -> void\n\n    private\n\n    def b: () -> void\n    public\n  end\nend\n"

    assert_equal [
      "a.rbs:5: a private line; mark each member instead, as in `private def name: ...`",
      "a.rbs:8: a public line; mark each member instead, as in `private def name: ...`",
    ], DocPlacement.sig("a.rbs", source)
  end

  def test_inline_visibility_passes
    assert_empty DocPlacement.sig("a.rbs", "class A\n  private def b: () -> void\n  private attr_reader c: Integer\nend\n")
  end

  def test_the_native_module_belongs_in_a_native_file
    source = "module Ferro\n  module Url\n    module Native\n      def self.parse: (String) -> String\n    end\n  end\nend\n"

    assert_equal [
      "sig/ferro/url.rbs:3: the Native module; " \
        "move it to native.rbs (or native_<platform>.rbs), which RDoc does not read",
    ],
      DocPlacement.sig("sig/ferro/url.rbs", source)
    assert_empty DocPlacement.sig("sig/ferro/url/native.rbs", source)
    assert_empty DocPlacement.sig("sig/ferro/url/native_linux.rbs", source)
  end

  def test_violations_reads_every_file_under_lib_and_sig
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "lib/ferro"))
      FileUtils.mkdir_p(File.join(dir, "sig/ferro"))
      File.write(File.join(dir, "lib/ferro/a.rb"), "# A.\nmodule A; end\n")
      File.write(File.join(dir, "sig/ferro/a.rbs"), "module A\n  private\nend\n")

      assert_equal [
        "#{dir}/lib/ferro/a.rb:1: a comment directly above module A",
        "#{dir}/sig/ferro/a.rbs:2: a private line; mark each member instead, as in `private def name: ...`",
      ], DocPlacement.violations(lib: File.join(dir, "lib"), sig: File.join(dir, "sig"))
    end
  end
end
