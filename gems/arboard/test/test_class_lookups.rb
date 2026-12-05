# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "bounded_child"
require "rbconfig"
require "tmpdir"

# magnus finds the Ruby class of each wrapped type the first time Ruby wraps
# one, by walking <tt>Module#const_get</tt>, under a OnceLock. Ractors that
# wrap their first object at once make one the winner and the rest wait in
# the lock without joining a GC barrier that the winner's allocation may
# start, so the barrier never ends and the process hangs
# (gems/arboard/docs/contributors/design.md, "Ractors"). So <tt>Init_</tt>
# finds every class, and wrapping an object after it looks nothing up.
class TestClassLookups < Minitest::Test
  # Each wrapped type that needs no clipboard to make, and the Ruby that
  # makes one.
  WRAPPERS = { "NoClone" => "native.no_clone" }.freeze

  WRAPPERS.each do |name, make|
    define_method(:"test_wrapping_the_first_#{name}_looks_no_constant_up") do
      Dir.mktmpdir("ferro-class-lookups") do |dir|
        path = File.join(dir, "child.rb")
        File.write(path, <<~RUBY)
          require "ferro/arboard"
          native = Ferro::Arboard.const_get(:Native)
          lookups = []
          TracePoint.new(:c_call) { |trace| lookups << trace.method_id if trace.method_id == :const_get }.enable do
            #{make}
          end
          puts lookups.size
        RUBY
        status, output = BoundedChild.run(RbConfig.ruby, "-I", File.expand_path("../lib", __dir__), path, limit: 30)

        assert_predicate status, :success?, output
        assert_equal "0\n", output
      end
    end
  end
end
