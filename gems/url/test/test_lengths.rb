# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "objspace"

# The lengths magnus reads from a String or an Array. On Ruby 4.1 the copy
# of magnus every gem carries reads them from Ruby's structures, as
# Ruby's inline RSTRING_LEN and RARRAY_LEN do, rather than through
# rb-sys's compiled C, which returns them as a long, 32 bits on Windows
# (doc/contributors/design/repository.md, "magnus and rb-sys on Ruby 4.1").
# These check that read on every system, on Strings and Arrays in each
# layout Ruby keeps them in, which ObjectSpace.dump reports: inside the
# object (embedded), in a buffer of their own, and, for an Array, in a
# buffer shared with another. A String or an Array long enough to tell
# the two reads apart costs gigabytes, which ferro-arboard's Windows tests
# spend (test/desktop/test_windows.rb).
#
# The private Native hooks string_len, string_bytes, array_len, and
# array_values exist only in the repository's build (the test-hooks
# feature, .agents/skills/bind-crate/SKILL.md, Test hooks).
class TestLengths < Minitest::Test
  NATIVE = Ferro::Url.const_get(:Native)

  LONG = 4096

  STRINGS = {
    "empty" => ["".b, :embedded],
    "short" => ["abc".b, :embedded],
    "multibyte" => ["caf\u00E9 \u{1F980}", :embedded],
    "long" => ["0123456789abcdef".b * LONG, :own],
  }.freeze

  ARRAYS = {
    "empty" => [[], :embedded],
    "short" => [[1, 2, 3], :embedded],
    "long" => [(0...LONG).to_a, :own],
    "sliced from another" => [(0...LONG).to_a[1, LONG - 2], :shared],
  }.freeze

  # Where Ruby keeps +object+'s contents, as ObjectSpace.dump reports it.
  private def layout(object)
    dump = JSON.parse(ObjectSpace.dump(object))
    if dump["embedded"] then :embedded
    elsif dump["shared"] then :shared
    else :own
    end
  end

  STRINGS.each do |shape, (string, kept)|
    define_method("test_a_#{shape}_string_reports_its_bytesize") do
      assert_equal kept, layout(string), "the fixture's layout"
      assert_equal string.bytesize, NATIVE.__send__(:string_len, string)
      assert_equal string.b, NATIVE.__send__(:string_bytes, string)
    end
  end

  ARRAYS.each do |shape, (array, kept)|
    define_method("test_a_#{shape.tr(' ', '_')}_array_reports_its_size") do
      assert_equal kept, layout(array), "the fixture's layout"
      assert_equal array.size, NATIVE.__send__(:array_len, array)
      assert_equal array, NATIVE.__send__(:array_values, array)
    end
  end
end
