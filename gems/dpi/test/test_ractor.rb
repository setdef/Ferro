# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# Every value is a frozen object of numbers, so Ractors share it, and the
# extension is marked Ractor-safe. On Windows the script runs in a child
# process, because of the Ruby 4.0 barrier bug that
# docs/contributors/design/translation.md describes ("Ruby 4.0's Ractor
# barrier on Windows").
class TestRactor < Minitest::Test
  include DpiSuite

  SCRIPT = <<~RUBY
    d = Ferro::Dpi
    shared = [d::LogicalSize.new(1.0, 2.0), d::PhysicalUnit.new(3), d::Size.new(d::PhysicalSize.new(1, 2)), d::PixelUnit::ZERO]
    [shared.all? { |value| Ractor.shareable?(value) }] +
      Ractor.new(shared.freeze) do |size, unit, variant, zero|
        dpi = Ferro::Dpi
        [
          size.to_physical(:u32, 2.0).debug,
          unit.to_logical(:f64, 2.0).debug,
          dpi::Size.clamp(variant, variant, variant, 1.0).debug,
          zero.debug,
          dpi::LogicalPosition.new(1.0, 2.0).cast(:i32).debug,
        ]
      end.value
  RUBY

  def test_another_ractor_reads_a_shared_value_and_converts_its_own
    answers = (PLATFORM == :windows) ? in_child(SCRIPT) : quietly { eval(SCRIPT, TOPLEVEL_BINDING) }

    assert_equal [
      true,
      "PhysicalSize { width: 2, height: 4 }",
      "LogicalUnit(1.5)",
      "Physical(PhysicalSize { width: 1, height: 2 })",
      "Logical(LogicalUnit(0.0))",
      "LogicalPosition { x: 1, y: 2 }",
    ], answers
  end

  private def quietly
    before = Warning[:experimental]
    Warning[:experimental] = false
    yield
  ensure
    Warning[:experimental] = before
  end
end
