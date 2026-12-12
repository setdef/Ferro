# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# tao's dpi module, the dpi 0.1.2 crate tao re-exports (tao 0.38.0
# src/lib.rs:170). Most tests port dpi's own (dpi 0.1.2 src/lib.rs:943-1343).
class TestDpi < Minitest::Test
  Dpi = Ferro::Tao::Dpi
  Pixel = Dpi::Pixel
  LogicalUnit = Dpi::LogicalUnit
  PhysicalUnit = Dpi::PhysicalUnit
  LogicalPosition = Dpi::LogicalPosition
  PhysicalPosition = Dpi::PhysicalPosition
  LogicalSize = Dpi::LogicalSize
  PhysicalSize = Dpi::PhysicalSize
  LogicalInsets = Dpi::LogicalInsets
  PhysicalInsets = Dpi::PhysicalInsets
  Size = Dpi::Size
  Position = Dpi::Position
  Insets = Dpi::Insets
  PixelUnit = Dpi::PixelUnit

  INTEGER_PIXELS = %i[u8 u16 u32 i8 i16 i32].freeze

  def test_an_integer_pixel_rounds_half_away_from_zero
    INTEGER_PIXELS.each do |pixel|
      assert_equal [37, 37, 38, 38], [37.0, 37.4, 37.5, 37.9].map { |value| Pixel.from_f64(pixel, value) }, pixel
      assert_equal 38, Pixel.cast(pixel, 37.5)
    end
    assert_equal(-38, Pixel.from_f64(:i8, -37.5))
  end

  def test_an_integer_pixel_saturates_as_rusts_as_does
    assert_equal 255, Pixel.from_f64(:u8, 300.0)
    assert_equal 0, Pixel.from_f64(:u32, -5.0)
    assert_equal(-128, Pixel.from_f64(:i8, -1e9))
    assert_equal 0, Pixel.from_f64(:i32, Float::NAN)
  end

  def test_a_float_pixel_keeps_the_fraction
    assert_in_delta 37.4, Pixel.from_f64(:f32, 37.4), 1e-5
    assert_equal 1.100000023841858, Pixel.from_f64(:f32, 1.1)
    assert_equal 37.4, Pixel.from_f64(:f64, 37.4)
    assert_equal 37.0, Pixel.cast(:f64, 37)
  end

  def test_a_pixel_type_is_one_dpi_implements_pixel_for
    assert_raises(ArgumentError) { Pixel.from_f64(:u64, 1.0) }
    assert_raises(TypeError) { Pixel.from_f64("u8", 1.0) }
    assert_raises(TypeError) { Pixel.cast(:u8, "1") }
  end

  def test_validate_scale_factor
    [1.0, 2.0, 3.0, 1.5, 0.5].each { |factor| assert Dpi.validate_scale_factor(factor), factor }
    [0.0, -1.0, Float::INFINITY, Float::NAN, -Float::INFINITY].each do |factor|
      refute Dpi.validate_scale_factor(factor), factor
    end
  end

  def test_logical_unit
    unit = LogicalUnit.new(1.0)
    assert_equal PhysicalUnit.new(1), unit.to_physical(:u32, 1.0)
    assert_equal PhysicalUnit.new(2), unit.to_physical(:u32, 2.0)
    assert_equal LogicalUnit.new(1), unit.cast(:u32)
    assert_equal unit, LogicalUnit.from_physical(:f64, PhysicalUnit.new(2.0), 2.0)
    assert_equal unit, LogicalUnit.from_physical(:f64, 1, 1.0)
    assert_equal LogicalUnit.new(2.0), LogicalUnit.from(:f64, 2.0)
    assert_equal 1.0, unit.to_f(:f64)
    assert_equal 1, unit.to_i(:u8)
    assert_equal [1.0], unit.to_a
    assert_raises(ArgumentError) { unit.to_i(:f64) }
    assert_raises(ArgumentError) { unit.to_f(:u8) }
  end

  def test_physical_unit
    assert_equal PhysicalUnit.new(1), PhysicalUnit.from_logical(:u32, LogicalUnit.new(2.0), 0.5)
    assert_equal PhysicalUnit.new(2.0), PhysicalUnit.from(:f64, 2.0)
    assert_equal 1.0, PhysicalUnit.new(1).to_f(:f64)
    case PhysicalUnit.new(3)
    in PhysicalUnit[value] then assert_equal 3, value
    end
  end

  def test_the_units_constants_are_dpis_and_the_physical_ones_are_logical_units
    assert_equal LogicalUnit.new(Float::MAX), LogicalUnit::MAX
    assert_equal LogicalUnit.new(-Float::MAX), LogicalUnit::MIN
    assert_equal LogicalUnit.new(0.0), LogicalUnit::ZERO
    assert_instance_of LogicalUnit, PhysicalUnit::MAX
    assert_equal PixelUnit::Logical.new(LogicalUnit::MAX), PixelUnit::MAX
    assert_equal PixelUnit::Logical.new(LogicalUnit::ZERO), PixelUnit::ZERO
  end

  def test_logical_position
    position = LogicalPosition.new(1.0, 2.0)
    assert_equal PhysicalPosition.new(1, 2), position.to_physical(:u32, 1.0)
    assert_equal PhysicalPosition.new(2, 4), position.to_physical(:u32, 2.0)
    assert_equal LogicalPosition.new(1, 2), position.cast(:u32)
    assert_equal position, LogicalPosition.from_physical(:f64, PhysicalPosition.new(2.0, 4.0), 2.0)
    assert_equal LogicalPosition.new(2.0, 2.0), LogicalPosition.from(:f64, [2.0, 2.0])
    assert_equal LogicalPosition.new(2.0, 3.0), LogicalPosition.from(:f64, [2, 3])
    assert_equal [1.0, 2.0], position.to_a(:f64)
    assert_equal [1, 2], position.to_a(:i32)
    assert_equal [1.0, 2.0], position.to_a
  end

  def test_physical_position
    assert_equal PhysicalPosition.new(1, 2), PhysicalPosition.from_logical(:i32, LogicalPosition.new(1.0, 2.0), 1.0)
    assert_equal PhysicalPosition.new(1, 2), PhysicalPosition.from_logical(:i32, [2.0, 4.0], 0.5)
    assert_equal PhysicalPosition.new(2.0, 3.0), PhysicalPosition.from(:f64, [2.0, 3.0])
    assert_equal [1.0, 2.0], PhysicalPosition.new(1, 2).to_a(:f64)
  end

  def test_logical_size
    size = LogicalSize.new(1.0, 2.0)
    assert_equal PhysicalSize.new(2, 4), size.to_physical(:u32, 2.0)
    assert_equal LogicalSize.new(1, 2), size.cast(:u32)
    assert_equal size, LogicalSize.from_physical(:f64, PhysicalSize.new(2.0, 4.0), 2.0)
    assert_equal LogicalSize.new(2.0, 3.0), LogicalSize.from(:f64, [2.0, 3.0])
    assert_equal [1.0, 2.0], size.to_a(:f64)
  end

  def test_physical_size
    assert_equal PhysicalSize.new(1, 2), PhysicalSize.from_logical(:u32, LogicalSize.new(2.0, 4.0), 0.5)
    assert_equal PhysicalSize.new(2.0, 2.0), PhysicalSize.from(:f64, [2.0, 2.0])
    assert_equal [1.0, 2.0], PhysicalSize.new(1, 2).to_a(:f64)
  end

  def test_insets
    insets = LogicalInsets.new(1.0, 2.0, 3.0, 4.0)
    assert_equal PhysicalInsets.new(2, 4, 6, 8), insets.to_physical(:u32, 2.0)
    assert_equal insets, LogicalInsets.from_physical(:f64, PhysicalInsets.new(2, 4, 6, 8), 2.0)
    assert_equal PhysicalInsets.new(1, 2, 3, 4), PhysicalInsets.from_logical(:u32, insets, 1.0)
    assert_raises(TypeError) { LogicalInsets.from_physical(:f64, [1, 2, 3, 4], 1.0) }
    refute_respond_to LogicalInsets, :from
  end

  def test_a_scale_factor_dpi_would_panic_on_raises_argument_error_with_dpis_text
    error = assert_raises(ArgumentError) { LogicalSize.new(1.0, 2.0).to_physical(:u32, 0.0) }
    assert_equal "assertion failed: validate_scale_factor(scale_factor)", error.message
    assert_raises(ArgumentError) { PhysicalUnit.new(1).to_logical(:f64, Float::NAN) }
    assert_raises(TypeError) { PhysicalUnit.new(1).to_logical(:f64, "2") }
  end

  def test_a_struct_holds_integers_or_floats_of_one_type
    assert_raises(TypeError) { LogicalPosition.new(1, 2.0) }
    assert_raises(TypeError) { LogicalPosition.new("1", "2") }
    assert_raises(TypeError) { LogicalUnit.new(nil) }
    assert_raises(RangeError) { PhysicalSize.new(2 ** 32, 1) }
    assert_raises(RangeError) { PhysicalSize.new(-(2 ** 31) - 1, 1) }
    assert_raises(TypeError) { PhysicalSize.new(1, 2).with(width: 1.5) }
    assert_equal PhysicalSize.new(2, 2), PhysicalSize.new(1, 2).with(width: 2)
  end

  def test_default_is_zero_of_the_pixel_type
    assert_equal PhysicalSize.new(0, 0), PhysicalSize.default(:u32)
    assert_equal LogicalInsets.new(0.0, 0.0, 0.0, 0.0), LogicalInsets.default(:f64)
    assert_equal LogicalUnit.new(0), LogicalUnit.default(:i8)
  end

  def test_values_of_other_pixel_types_differ_as_rust_types_do
    refute_equal PhysicalSize.new(1, 2), PhysicalSize.new(1.0, 2.0)
    assert_nil PhysicalSize.new(1, 2) <=> PhysicalSize.new(1.0, 2.0)
    refute_equal PhysicalSize.new(1, 2), LogicalSize.new(1, 2)
  end

  def test_integer_values_have_eq_hash_and_ord
    assert PhysicalPosition.new(1, 2).eql?(PhysicalPosition.new(1, 2))
    assert_equal 1, { PhysicalPosition.new(1, 2) => 1 }[PhysicalPosition.new(1, 2)]
    assert_operator PhysicalPosition.new(1, 2), :<, PhysicalPosition.new(1, 3)
    assert_operator PhysicalPosition.new(2, 0), :>, PhysicalPosition.new(1, 9)
    small, large = PhysicalPosition.new(0, 9), PhysicalPosition.new(1, 2)
    assert_same large, large.max(small)
    assert_same small, large.min(small)
    tie = PhysicalPosition.new(1, 2)
    assert_same tie, large.max(tie)
    assert_same large, large.min(tie)
    assert_same small, PhysicalPosition.new(0, 0).clamp(small, large)
    assert_same large, PhysicalPosition.new(5, 0).clamp(small, large)
    error = assert_raises(ArgumentError) { tie.clamp(large, small) }
    assert_equal "assertion failed: min <= max", error.message
    assert_raises(TypeError) { large.max(PhysicalPosition.new(1.0, 2.0)) }
  end

  def test_float_values_have_partial_eq_and_partial_ord_only
    value = LogicalPosition.new(1.0, 2.0)
    refute value.eql?(LogicalPosition.new(1.0, 2.0))
    assert value.eql?(value)
    refute_equal LogicalPosition.new(Float::NAN, 1.0), LogicalPosition.new(Float::NAN, 1.0)
    assert_nil LogicalPosition.new(Float::NAN, 1.0) <=> LogicalPosition.new(0.0, 1.0)
    refute_operator LogicalPosition.new(Float::NAN, 1.0), :<, LogicalPosition.new(0.0, 1.0)
    assert_operator value, :<=, LogicalPosition.new(1.0, 2.0)
    refute_respond_to value, :max
    assert_raises(NoMethodError) { value.max(value) }
    assert_raises(ArgumentError) { value < LogicalSize.new(1.0, 2.0) }
  end

  def test_debug_is_dpis_derived_text
    assert_equal "LogicalPosition { x: 1.5, y: 2.0 }", LogicalPosition.new(1.5, 2.0).debug
    assert_equal "PhysicalSize { width: 800, height: 600 }", PhysicalSize.new(800, 600).debug
    assert_equal "PhysicalInsets { top: 1, left: 2, bottom: 3, right: 4 }", PhysicalInsets.new(1, 2, 3, 4).debug
    assert_equal "LogicalUnit(1e20)", LogicalUnit.new(1e20).debug
    assert_equal "Physical(PhysicalSize { width: 1, height: 2 })", Size.new(PhysicalSize.new(1, 2)).debug
  end

  def test_size
    assert_equal Size::Physical.new(PhysicalSize.new(1, 2)), Size.new(PhysicalSize.new(1, 2))
    assert_equal Size::Logical.new(LogicalSize.new(1.0, 2.0)), Size.new(LogicalSize.new(1, 2))
    assert_equal LogicalSize.new(0.5, 1.0), Size.new(PhysicalSize.new(1, 2)).to_logical(:f64, 2.0)
    assert_equal LogicalSize.new(1.0, 2.0), Size.new(LogicalSize.new(1.0, 2.0)).to_logical(:f64, 1.0)
    assert_equal PhysicalSize.new(1, 2), Size.new(PhysicalSize.new(1, 2)).to_physical(:u32, 2.0)
    assert_equal PhysicalSize.new(2, 4), Size.new(LogicalSize.new(1.0, 2.0)).to_physical(:u32, 2.0)
    assert_equal Size::Physical.new(PhysicalSize.new(0, 3)), Size.new(PhysicalSize.new(-1.6, 2.5))
  end

  def test_size_clamp
    small = Size::Physical.new(PhysicalSize.from(:u32, [1, 2]))
    medium = Size::Logical.new(LogicalSize.from(:f64, [3, 4]))
    medium_physical = Size.new(medium.to_physical(:u32, 1.0))
    large = Size::Physical.new(PhysicalSize.from(:u32, [5, 6]))
    assert_equal medium_physical, Size.clamp(medium, small, large, 1.0)
    assert_equal medium_physical, Size.clamp(small, medium, large, 1.0)
    assert_equal medium_physical, Size.clamp(large, small, medium, 1.0)
    assert_equal medium_physical, Size.clamp(LogicalSize.new(3.0, 4.0), PhysicalSize.new(1, 2), PhysicalSize.new(5, 6), 1.0)
  end

  def test_size_clamp_refuses_what_rusts_clamp_panics_on
    error = assert_raises(ArgumentError) do
      Size.clamp(PhysicalSize.new(5, 5), PhysicalSize.new(9, 1), PhysicalSize.new(2, 5), 1.0)
    end
    assert_equal "min > max, or either was NaN. min = 9.0, max = 2.0", error.message
    assert_raises(ArgumentError) { Size.clamp(PhysicalSize.new(5, 5), PhysicalSize.new(1, 1), PhysicalSize.new(2, 5), -1.0) }
    assert_raises(TypeError) { Size.clamp(PhysicalPosition.new(5, 5), PhysicalSize.new(1, 1), PhysicalSize.new(2, 5), 1.0) }
  end

  def test_position_insets_and_pixel_unit
    assert_equal Position::Physical.new(PhysicalPosition.new(1, 2)), Position.new(PhysicalPosition.new(1, 2))
    assert_equal LogicalPosition.new(0.5, 1.0), Position.new(PhysicalPosition.new(1, 2)).to_logical(:f64, 2.0)
    assert_equal Insets::Physical.new(PhysicalInsets.new(1, 2, 3, 4)), Insets.new(PhysicalInsets.new(1, 2, 3, 4))
    assert_equal PhysicalUnit.new(2), PixelUnit.new(LogicalUnit.new(1.0)).to_physical(:i32, 2.0)
    assert_equal Position::Physical.new(PhysicalPosition.new(-3, 0)), Position.new(PhysicalPosition.new(-3, 0))
  end

  def test_a_variant_holds_its_rust_type
    assert_raises(TypeError) { Size::Physical.new(PhysicalSize.new(1.0, 2.0)) }
    assert_raises(TypeError) { Size::Physical.new(PhysicalSize.new(-1, 2)) }
    assert_raises(TypeError) { Size::Logical.new(LogicalSize.new(1, 2)) }
    assert_raises(TypeError) { Size::Logical.new(PhysicalSize.new(1, 2)) }
    assert_raises(TypeError) { Size.new([1, 2]) }
    assert Size::Logical.new(LogicalSize.new(Float::NAN, 1.0))
    case Size.new(PhysicalSize.new(1, 2))
    in Size::Physical[PhysicalSize[width:, height:]] then assert_equal [1, 2], [width, height]
    end
  end

  def test_every_value_is_frozen_and_copy
    [LogicalUnit.new(1), PhysicalSize.new(1, 2), Size.new(PhysicalSize.new(1, 2))].each do |value|
      assert_predicate value, :frozen?
      assert Ractor.shareable?(value)
    end
    unit = LogicalUnit.new(1)
    assert_same unit, unit.dup
    assert_raises(ArgumentError) { unit.clone(freeze: false) }
  end
end
