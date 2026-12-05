# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The gem's Ruby makes the deny list constants while it loads, so the suite
# never sees the first wrap of a deny list look a class up. A Ractor could
# still wrap the first one before that load ends, so <tt>Init_</tt> finds
# the class itself (gems/idna/docs/contributors/design.md, "The GVL and
# Ractors"). This loads the extension alone, and wraps the first deny list
# after it.
class TestClassLookups < Minitest::Test
  include IdnaSuite

  # The repository's root, which holds tasks/class_lookups.rb.
  REPOSITORY = File.expand_path("../..", ROOT)

  def test_wrapping_the_first_deny_list_looks_no_class_up
    child = <<~RUBY
      $LOAD_PATH.unshift(#{REPOSITORY.dump}, #{LIB.dump})
      require "tasks/class_lookups"
      ClassLookups.watch
      require "ferro/idna/version"
      require "ferro/idna/ferro_idna"
      ClassLookups.take
      Ferro::Idna.const_get(:Native).ascii_deny_list_constant(:URL)
      puts ClassLookups.take.size
    RUBY
    output, errors, status = Open3.capture3(UNBUNDLED, RbConfig.ruby, "-", stdin_data: child)

    assert_predicate status, :success?, errors
    assert_equal "0\n", output
  end
end
