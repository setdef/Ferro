# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"
require "dependent_extension"

# Another Ferro gem's extension loads once ferro-dpi is loaded and fails
# without it, takes each of dpi's values from Ruby as dpi's own, makes one
# for Ruby, and raises dpi's panics, with no conversion of its own
# (gems/dpi/docs/contributors/design.md, "A gem that uses ferro-dpi").
class TestSharing < Minitest::Test
  include DpiSuite

  private def with_dependent(script)
    in_child("require #{DependentExtension.path.dump}\nD = FerroDpiDependent\nP = Ferro::Dpi\n#{script}")
  end

  # What the message of the exception +script+ raises in the child is, with
  # its class's name, for each of +scripts+.
  private def refusals(*scripts)
    with_dependent(<<~RUBY)
      #{scripts.inspect}.map do |script|
        eval(script)
      rescue StandardError => e
        [e.class.name, e.message]
      end
    RUBY
  end

  def test_the_extension_loads_only_once_ferro_dpi_is_loaded
    includes = LIBS.drop(1).flat_map { |lib| ["-I", lib] }
    _, errors, status = Open3.capture3(UNBUNDLED.merge("PATH" => DpiSuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: %(require "ferro/magnus"\nrequire #{DependentExtension.path.dump}))

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  def test_the_extension_imports_the_library_ferro_dpi_carries
    assert_includes File.binread(DependentExtension.path), DpiSuite.dylib
  end

  def test_every_struct_crosses_with_every_field_and_each_pixel_type
    mismatched = with_dependent(<<~RUBY)
      integers = %i[u8 u16 u32 i8 i16 i32]
      made = { "LogicalUnit" => 1, "PhysicalUnit" => 1, "LogicalPosition" => 2, "PhysicalPosition" => 2,
               "LogicalSize" => 2, "PhysicalSize" => 2, "LogicalInsets" => 4, "PhysicalInsets" => 4 }
      pixels = integers.to_h { |pixel| [pixel, [3, 4, 5, 6]] }.merge(f32: [1.5, 2.25, 3.0, 4.5], f64: [1.1, 2.2, 3.3, 4.4])
      made.flat_map do |name, size|
        pixels.filter_map do |pixel, numbers|
          value = P.const_get(name).new(*numbers.first(size))
          text, back = D.cross_struct(name, pixel, value)
          next if text == value.debug && back == value && back.class == value.class && back.debug == text

          [name, pixel, text, back.inspect]
        end
      end
    RUBY

    assert_empty mismatched
  end

  def test_a_struct_holds_the_extremes_of_its_integer_pixel_type
    texts = with_dependent(<<~RUBY)
      { u32: [0, 4_294_967_295], i32: [-2_147_483_648, 2_147_483_647], i8: [-128, 127] }.map do |pixel, numbers|
        D.cross_struct("PhysicalPosition", pixel, P::PhysicalPosition.new(*numbers)).first
      end
    RUBY

    assert_equal [
      "PhysicalPosition { x: 0, y: 4294967295 }",
      "PhysicalPosition { x: -2147483648, y: 2147483647 }",
      "PhysicalPosition { x: -128, y: 127 }",
    ], texts
  end

  # The pixel type is the class of the fields, and a number the type can't
  # hold is refused as Ruby refuses it.
  def test_a_struct_of_the_wrong_pixel_type_is_refused
    floats, integers, big, negative = refusals(
      "D.cross_struct('LogicalSize', :u32, P::LogicalSize.new(1.0, 2.0))",
      "D.cross_struct('LogicalSize', :f64, P::LogicalSize.new(1, 2))",
      "D.cross_struct('PhysicalSize', :u8, P::PhysicalSize.new(256, 1))",
      "D.cross_struct('PhysicalSize', :u32, P::PhysicalSize.new(-1, 1))"
    )

    assert_equal ["TypeError", "wrong argument type Ferro::Dpi::LogicalSize with Float fields (expected Ferro::Dpi::LogicalSize<u32>)"], floats
    assert_equal ["TypeError", "wrong argument type Ferro::Dpi::LogicalSize with Integer fields (expected Ferro::Dpi::LogicalSize<f64>)"], integers
    assert_equal "RangeError", big.first
    assert_equal "RangeError", negative.first
  end

  def test_an_object_of_another_class_is_refused_as_a_wrong_argument
    messages = refusals(
      "D.cross_struct('LogicalSize', :f64, P::LogicalPosition.new(1.0, 2.0))",
      "D.cross_enum('Size', P::PhysicalSize.new(1, 2))",
      "D.into_enum('Size', P::PhysicalPosition.new(1, 2))"
    )

    assert_equal [
      ["TypeError", "wrong argument type Ferro::Dpi::LogicalPosition (expected Ferro::Dpi::LogicalSize)"],
      ["TypeError", "wrong argument type Ferro::Dpi::PhysicalSize (expected Ferro::Dpi::Size)"],
      ["TypeError", "wrong argument type Ferro::Dpi::PhysicalPosition (expected Ferro::Dpi::Size, Ferro::Dpi::PhysicalSize, or Ferro::Dpi::LogicalSize)"],
    ], messages
  end

  # An instance of a subclass stands for what its class does.
  def test_an_instance_of_a_subclass_crosses_as_its_class_does
    text = with_dependent(<<~RUBY)
      D.cross_struct("LogicalSize", :f64, Class.new(P::LogicalSize).new(1.0, 2.0)).first
    RUBY

    assert_equal "LogicalSize { width: 1.0, height: 2.0 }", text
  end

  def test_every_variant_of_every_enum_crosses_and_comes_back
    mismatched = with_dependent(<<~RUBY)
      {
        "PixelUnit" => [P::PhysicalUnit.new(-3), P::LogicalUnit.new(1.5)],
        "Position" => [P::PhysicalPosition.new(-3, 4), P::LogicalPosition.new(1.5, 2.0)],
        "Size" => [P::PhysicalSize.new(3, 4), P::LogicalSize.new(1.5, 2.0)],
        "Insets" => [P::PhysicalInsets.new(1, 2, 3, 4), P::LogicalInsets.new(1.5, 2.0, 3.0, 4.0)],
      }.flat_map do |name, structs|
        structs.filter_map do |struct|
          value = P.const_get(name).new(struct)
          text, back = D.cross_enum(name, value)
          [name, text, back.inspect] unless text == value.debug && back == value && back.class == value.class
        end
      end
    RUBY

    assert_empty mismatched
  end

  def test_a_parameter_that_takes_what_dpi_converts_takes_each_struct_too
    texts = with_dependent(<<~RUBY)
      [
        D.into_enum("Size", P::PhysicalSize.new(1.4, 2.5)),
        D.into_enum("Size", P::LogicalSize.new(1, 2)),
        D.into_enum("Size", P::Size.new(P::PhysicalSize.new(5, 6))),
        D.into_enum("Position", P::PhysicalPosition.new(-1, 2)),
        D.into_enum("Insets", P::LogicalInsets.new(1, 2, 3, 4)),
        D.into_enum("PixelUnit", P::PhysicalUnit.new(2.6)),
      ]
    RUBY

    assert_equal [
      "Physical(PhysicalSize { width: 1, height: 3 })",
      "Logical(LogicalSize { width: 1.0, height: 2.0 })",
      "Physical(PhysicalSize { width: 5, height: 6 })",
      "Physical(PhysicalPosition { x: -1, y: 2 })",
      "Logical(LogicalInsets { top: 1.0, left: 2.0, bottom: 3.0, right: 4.0 })",
      "Physical(PhysicalUnit(3))",
    ], texts
  end

  def test_a_panic_in_dpi_raises_the_exception_ferro_dpi_raises
    converted, refused, other = refusals(
      "D.to_physical(P::LogicalSize.new(1.0, 2.0), 2.0).debug",
      "D.to_physical(P::LogicalSize.new(1.0, 2.0), 0.0)",
      "D.panics('boom')"
    )
    own = assert_raises(ArgumentError) { Ferro::Dpi::LogicalSize.new(1.0, 2.0).to_physical(:u32, 0.0) }

    assert_equal "PhysicalSize { width: 2, height: 4 }", converted
    assert_equal [own.class.name, own.message], refused
    assert_equal ["RuntimeError", "dpi panicked: boom"], other
  end
end
