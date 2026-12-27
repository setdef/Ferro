# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Every name the gem adds to a program is under Ferro, so none can collide
# with one of the program's.
class TestTopLevelConstants < Minitest::Test
  include TimeSuite

  def test_requiring_ferro_time_defines_no_constant_outside_ferro
    script = <<~RUBY
      before = Object.constants
      require "ferro/time"
      print (Object.constants - before - [:Ferro]).sort.join(" ")
    RUBY
    printed, errors, status = Open3.capture3(UNBUNDLED, RbConfig.ruby, *INCLUDES, "-", stdin_data: script)

    assert_predicate status, :success?, errors
    assert_empty printed
  end
end
