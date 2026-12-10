# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Every error time raises is a class under Ferro::Time::Error, nested as
# Rust nests its enums, with time's Display text as the message and time's
# fields as readers (gems/time/docs/contributors/design.md, "Errors").
# The texts are time's own; failure::tests in
# the extension pins each against the crate.
class TestErrors < Minitest::Test
  include TimeSuite

  E = Ferro::Time::Error

  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT OR Apache-2.0
  # SPDX-SnippetCopyrightText: Jacob Pratt et al.
  # SPDX-SnippetComment: the failures time 0.3.55's tests/integration/error.rs
  #   builds, and the Display texts of src/error/*.rs
  #++

  def test_a_component_out_of_range
    error = assert_raises(E::ComponentRange) { T::Date.from_ordinal_date(0, 367) }
    assert_equal "ordinal was not in range", error.message
    assert_equal "ordinal", error.name
    assert error.is_conditional
    error = assert_raises(E::ComponentRange) { T::Time.from_hms(24, 0, 0) }
    assert_equal ["hour", false], [error.name, error.is_conditional]
  end

  def test_insufficient_type_information
    error = assert_raises(E::Format::InsufficientTypeInformation) { T::Time::MIDNIGHT.format(fd("[year]")) }
    assert_equal "The type being formatted does not contain sufficient information to format a component.",
      error.message
  end

  def test_unexpected_trailing_characters
    error = assert_raises(E::Parse::ParseFromDescription::UnexpectedTrailingCharacters) do
      T::Time.parse("a", fd(""))
    end
    assert_equal "unexpected trailing characters; the end of input was expected", error.message
  end

  def test_an_invalid_format_description
    error = assert_raises(E::InvalidFormatDescription::MissingComponentName) do
      T::FormatDescription.parse_borrowed(3, "[")
    end
    assert_equal "missing component name at byte index 0", error.message
    assert_equal 0, error.index
  end

  def test_an_invalid_literal
    error = assert_raises(E::Parse::ParseFromDescription::InvalidLiteral) { T::Time.parse("12x30", fd("[hour]:[minute]")) }
    assert_equal "a character literal was not valid", error.message
  end

  def test_an_invalid_component
    error = assert_raises(E::Parse::ParseFromDescription::InvalidComponent) do
      T::OffsetDateTime.parse("x", WellKnown::Rfc3339)
    end
    assert_equal ["year", "the 'year' component could not be parsed"], [error.to_a.first.to_a.first, error.message]
  end

  # A tuple variant's field is positional, as Rust leaves it: a pattern
  # reads it, and no reader names what the crate does not
  # (docs/contributors/design/translation.md).
  def test_a_tuple_variants_field_is_positional
    [E::ParseFromDescription::InvalidComponent.new("year"), E::Format::InvalidComponent.new("year")].each do |error|
      name = case error
             in E::ParseFromDescription::InvalidComponent[name] then name
             in E::Format::InvalidComponent[name] then name
      end
      assert_equal "year", name
      assert_equal ["year"], error.to_a
      refute_respond_to error, :name
      refute_respond_to error, :component
    end
  end

  # Format::ComponentRange(Box<ComponentRange>) and
  # TryFromParsed::ComponentRange(ComponentRange) hold an
  # Error::ComponentRange, the value source answers, and name no reader
  # of their own (error/format.rs:21, error/try_from_parsed.rs:16).
  def test_a_held_component_range_is_positional
    [E::Format::ComponentRange.new("hour", false), E::TryFromParsed::ComponentRange.new("hour", false)].each do |error|
      range = case error
              in E::Format::ComponentRange[E::ComponentRange => range] then range
              in E::TryFromParsed::ComponentRange[E::ComponentRange => range] then range
      end
      assert_equal ["hour", false], [range.name, range.is_conditional]
      assert_equal [E::ComponentRange], error.to_a.map(&:class)
      assert_equal ["hour"], error.to_a.map(&:name)
      refute_respond_to error, :name
      refute_respond_to error, :is_conditional
    end
  end

  # Parse::TryFromParsed(TryFromParsed) and
  # Parse::ParseFromDescription(ParseFromDescription) hold their twin,
  # so a nested pattern reads as Rust's does (error/parse.rs:14-16).
  def test_a_parse_error_holds_its_twin_positionally
    error = assert_raises(E::Parse) { T::Date.parse("2019-02-30", Iso8601::DATE) }
    range = case error
            in E::Parse::TryFromParsed[E::TryFromParsed::ComponentRange[range]] then range
    end
    assert_equal ["day", true], [range.name, range.is_conditional]
    refute_respond_to error, :name
    refute_respond_to error, :is_conditional

    error = assert_raises(E::Parse) { T::OffsetDateTime.parse("x", WellKnown::Rfc3339) }
    name = case error
           in E::Parse::ParseFromDescription[E::ParseFromDescription::InvalidComponent[name]] then name
    end
    assert_equal "year", name
    refute_respond_to error, :name

    insufficient = E::Parse::TryFromParsed::InsufficientInformation.new
    assert_equal [E::TryFromParsed::InsufficientInformation], insufficient.to_a.map(&:class)
    assert_equal [E::ParseFromDescription::InvalidLiteral], E::Parse::ParseFromDescription::InvalidLiteral.new.deconstruct.map(&:class)
  end

  # Format::StdIo(io::Error) holds one of Ruby's I/O errors, which stand
  # for Rust's io::Error (docs/contributors/design/translation.md).
  def test_an_io_error_holds_rubys_io_error
    pipe = Errno::EPIPE.new
    error = E::Format::StdIo.new(pipe)
    assert_equal [pipe], error.to_a
    assert_equal [pipe], error.deconstruct
    assert_same pipe, error.source
    assert_equal pipe.message, error.message
    closed = IOError.new("closed stream")
    assert_same closed, E::Format::StdIo.new(closed).source
    held = E::Format::StdIo.new("broken pipe").source
    assert_instance_of IOError, held
    assert_equal "broken pipe", held.message
    assert_raises(TypeError) { E::Format::StdIo.new(RuntimeError.new) }
    raised = assert_raises(E::Format::StdIo) { raise E::Format::StdIo, "broken pipe" }
    assert_equal "broken pipe", raised.message
  end

  def test_format_from_an_io_error_holds_it
    pipe = Errno::EPIPE.new
    error = E::Format.from(pipe)
    assert_instance_of E::Format::StdIo, error
    assert_same pipe, error.source
    assert_same IOError, E::Format.from(IOError.new).source.class
    assert_raises(TypeError) { E::Format.from(RuntimeError.new) }
  end

  def test_insufficient_information
    error = assert_raises(E::Parse::TryFromParsed::InsufficientInformation) { T::Date.parse("2020", fd("[year]")) }
    assert_equal "the `Parsed` struct did not include enough information to construct the type", error.message
  end

  def test_a_component_out_of_range_while_parsing
    error = assert_raises(E::Parse::TryFromParsed::ComponentRange) do
      T::Date.parse("2019-02-30", Iso8601::DATE)
    end
    assert_equal ["day", true, "day was not in range"], [error.source.source.name, error.source.source.is_conditional, error.message]
  end

  def test_an_invalid_variant
    error = assert_raises(E::InvalidVariant) { Month.from_str("Smarch") }
    assert_equal "value was not a valid variant", error.message
  end

  def test_an_invalid_component_while_formatting
    error = assert_raises(E::Format::InvalidComponent) { T::OffsetDateTime::UNIX_EPOCH.replace_year(1800).format(WellKnown::Rfc2822) }
    assert_equal ["year", "The year component cannot be formatted into the requested format."],
      [error.to_a.first, error.message]
  end

  def test_each_messages_default_is_times_text
    assert_equal "Source value is out of range for the target type", E::ConversionRange.new.message
    assert_equal "The system's UTC offset could not be determined", E::IndeterminateOffset.new.message
    assert_equal "value was of a different variant than required", E::DifferentVariant.new.message
    assert_equal "day was not in range", E::Format::ComponentRange.new("day", true).message
    assert_equal "hour was not in range", E::TryFromParsed::ComponentRange.new("hour", false).message
    assert_equal "a character literal was not valid", E::ParseFromDescription::InvalidLiteral.new.message
    assert_equal "the 'x' component could not be parsed", E::ParseFromDescription::InvalidComponent.new("x").message
    assert_equal "unexpected trailing characters; the end of input was expected",
      E::ParseFromDescription::UnexpectedTrailingCharacters.new.message
    assert_equal "the `Parsed` struct did not include enough information to construct the type",
      E::TryFromParsed::InsufficientInformation.new.message
  end

  # time's InvalidFormatDescription Display (src/error/invalid_format_description.rs:105-161),
  # by variant, through version 3 descriptions and time's own error-display
  # cases (tests/integration/parse_format_description.rs:931-945).
  def test_each_invalid_format_description
    [
      [
        "[foo",
        E::InvalidFormatDescription::UnclosedOpeningBracket,
        "unclosed opening bracket at byte index 0",
        { index: 0 },
],
      [
        "[foo]",
        E::InvalidFormatDescription::InvalidComponentName,
        "invalid component name `foo` at byte index 1",
        { name: "foo", index: 1 },
],
      [
        "[day bar]",
        E::InvalidFormatDescription::InvalidModifier,
        "invalid modifier `bar` at byte index 5",
        { value: "bar", index: 5 },
],
      [
        "[]",
        E::InvalidFormatDescription::MissingComponentName,
        "missing component name at byte index 0",
        { index: 0 },
],
      [
        "[ignore]",
        E::InvalidFormatDescription::MissingRequiredModifier,
        "missing required modifier `count` for component at byte index 1",
        { name: "count", index: 1 },
],
      [
        "[optional]",
        E::InvalidFormatDescription::Expected,
        "expected nested format description at byte index 9",
        { what: "nested format description", index: 9 },
],
      [
        "[day padding:zero padding:zero]",
        E::InvalidFormatDescription::DuplicateModifier,
        "duplicate modifier `padding` at byte index 18",
        { name: "padding", index: 18 },
],
      [
        "[month repr:numerical case_sensitive:false]",
        E::InvalidFormatDescription::InvalidModifierCombination,
        "the `case_sensitive` modifier is not valid at byte index 22 for numerical month",
        { modifier: "case_sensitive", context: "for numerical month", index: 22 },
],
    ].each do |description, klass, message, fields|
      error = assert_raises(klass, description) { T::FormatDescription.parse_owned(3, description) }
      assert_equal message, error.message, description
      fields.each { |name, value| assert_equal value, error.public_send(name), "#{description} #{name}" }
    end
  end

  # NotSupported has no version 3 input that raises it; its Display has two
  # forms.
  def test_not_supported_reads_as_time_writes_it
    assert_equal "x is not supported at byte index 0",
      E::InvalidFormatDescription::NotSupported.new("x", "", 0).message
    assert_equal "x is not supported in y at byte index 3",
      E::InvalidFormatDescription::NotSupported.new("x", "y", 3).message
  end

  #--
  # SPDX-SnippetEnd
  #++

  # rescue Error catches all of them, and each variant is a subclass of
  # the enum it sits in, as Rust's matches! on the outer enum would match.
  def test_the_classes_nest_as_rust_nests_the_enums
    leaves = [
      E::Parse::ParseFromDescription::InvalidLiteral,
      E::Parse::ParseFromDescription::InvalidComponent,
      E::Parse::ParseFromDescription::UnexpectedTrailingCharacters,
      E::Parse::TryFromParsed::InsufficientInformation,
      E::Parse::TryFromParsed::ComponentRange,
    ]
    leaves.each do |leaf|
      assert_operator leaf, :<, E::Parse
      assert_operator leaf, :<, E
    end
    assert_operator E::Parse::TryFromParsed::ComponentRange, :<, E::Parse::TryFromParsed
    assert_operator E::Format::ComponentRange, :<, E::Format
    assert_operator E, :<, StandardError
    refute_operator E::Parse::TryFromParsed::ComponentRange, :<, E::ComponentRange
  end

  # Every error answers time's Debug text for the value it stands for,
  # formatted by Rust: the type's own, as #source answers it
  # (docs/contributors/design/translation.md). failure-side Rust tests
  # pin each text against the value time returns.
  def test_a_raised_error_answers_times_debug
    iso = T::FormatDescription::WellKnown::Iso8601::DATE
    [
      [-> { T::Date.from_calendar_date(2019, T::Month::February, 29) }, 'ComponentRange { name: "day", is_conditional: true }'],
      [-> { T::Date.parse("2019-02-30", iso) }, 'TryFromParsed(ComponentRange(ComponentRange { name: "day", is_conditional: true }))'],
      [-> { T::Date.parse("x", iso) }, 'ParseFromDescription(InvalidComponent("year"))'],
      [-> { T::Date.parse("2020", fd("[year]")) }, "TryFromParsed(InsufficientInformation)"],
      [-> { T::Date.parse("2020x", fd("[year]")) }, "ParseFromDescription(UnexpectedTrailingCharacters)"],
      [-> { T::Date.parse("2020x01", fd("[year]-[month]")) }, "ParseFromDescription(InvalidLiteral)"],
      [-> { T::Time::MIDNIGHT.format(fd("[year]")) }, "InsufficientTypeInformation"],
      [
        -> { T::Date.from_calendar_date(-1, Month::January, 1).format(T::FormatDescription::WellKnown::Iso8601::DATE) },
        'InvalidComponent("year")',
],
      [-> { T::Parsing::Parsed.parse_literal("a", "b") }, "InvalidLiteral"],
      [-> { T::Date.try_from(T::Parsing::Parsed.new) }, "InsufficientInformation"],
      [-> { fd("[foo") }, "UnclosedOpeningBracket { index: 0 }"],
      [-> { fd("[foo]") }, 'InvalidComponentName { name: "foo", index: 1 }'],
      [-> { fd("[day bar]") }, 'InvalidModifier { value: "bar", index: 5 }'],
      [-> { fd("[]") }, "MissingComponentName { index: 0 }"],
      [-> { fd("[ignore]") }, 'MissingRequiredModifier { name: "count", index: 1 }'],
      [-> { fd("[optional]") }, 'Expected { what: "nested format description", index: 9 }'],
      [-> { fd("[day padding:zero padding:zero]") }, 'DuplicateModifier { name: "padding", index: 18 }'],
      [
        -> { fd("[month repr:numerical case_sensitive:false]") },
        'InvalidModifierCombination { modifier: "case_sensitive", context: "for numerical month", index: 22 }',
],
      [-> { Month.from_str("Smarch") }, "InvalidVariant"],
      [-> { (-T::Duration::SECOND).to_r }, "ConversionRange"],
      [
        -> { T::FormatDescription::Component.try_from(T::FormatDescription::BorrowedFormatItem::StringLiteral.new("-")) },
        "DifferentVariant",
],
    ].each do |call, expected|
      error = assert_raises(E, expected, &call)
      assert_equal expected, error.debug
    end
  end

  # A class and its fields name one time value, so an error built in Ruby,
  # or derived through #source or the conversions, answers as a raised one.
  def test_an_error_built_in_ruby_answers_the_same_debug
    assert_equal 'ComponentRange { name: "day", is_conditional: true }', E::ComponentRange.new("day", true).debug
    assert_equal 'ComponentRange(ComponentRange { name: "year", is_conditional: false })',
      E::Format::ComponentRange.new("year", false).debug
    assert_equal 'ComponentRange { name: "year", is_conditional: false }', E::Format::ComponentRange.new("year", false).source.debug
    assert_equal "InvalidLiteral", E::ParseFromDescription::InvalidLiteral.new("not time's message").debug
    assert_equal "IndeterminateOffset", E::IndeterminateOffset.new.debug
    assert_equal 'NotSupported { what: "x", context: "", index: 0 }', E::InvalidFormatDescription::NotSupported.new("x", "", 0).debug
    raised = assert_raises(E::Parse) { T::Date.parse("2019-02-30", T::FormatDescription::WellKnown::Iso8601::DATE) }
    assert_equal 'ComponentRange(ComponentRange { name: "day", is_conditional: true })', raised.source.debug
    assert_equal raised.debug, E::Parse.from(raised.source).debug
  end

  # An error with no time value behind it answers nil: a panic, a variant
  # this gem predates, or a std::io::Error.
  def test_an_error_with_no_time_value_answers_nil
    assert_nil E.new("time panicked: x").debug
    assert_nil E::Format.new("a variant time adds later").debug
    assert_nil E::Parse::ParseFromDescription.new("a variant time adds later").debug
    assert_nil E::Format::StdIo.new("broken pipe").debug
    assert_nil E::Format::StdIo.new(Errno::EPIPE.new).debug
    assert_equal 'ComponentRange { name: "day", is_conditional: true }', Class.new(E::ComponentRange).new("day", true).debug
  end

  # time derives PartialEq on every error type but Error and Format, so two
  # errors of one such type with the same value are equal wherever they
  # were raised, though their backtraces differ; ComponentRange alone
  # derives Hash, so it alone is eql? and hashes alike.
  def test_errors_of_a_type_time_compares_are_equal_by_value
    raise_day = -> { T::Date.from_calendar_date(2019, T::Month::February, 29) }
    first = assert_raises(E::ComponentRange, &raise_day)
    second = assert_raises(E::ComponentRange) { T::Date.from_calendar_date(2021, T::Month::February, 30) }
    refute_equal first.backtrace, second.backtrace
    assert_equal first, second
    assert_equal E::ComponentRange.new("day", true), first
    refute_equal E::ComponentRange.new("day", false), first
    refute_equal E::ComponentRange.new("month", true), first
    refute_equal E::TryFromParsed::ComponentRange.new("day", true), first, "another time type"
    refute_equal first, "day was not in range"
    assert first.eql?(E::ComponentRange.new("day", true))
    assert_equal first.hash, E::ComponentRange.new("day", true).hash
    assert_equal({ first => 1 }, { E::ComponentRange.new("day", true) => 1 })

    assert_equal E::TryFromParsed::ComponentRange.new("day", true), E::TryFromParsed::ComponentRange.new("day", true)
    refute E::TryFromParsed::ComponentRange.new("day", true).eql?(E::TryFromParsed::ComponentRange.new("day", true)),
      "TryFromParsed derives no Hash"
    assert_equal E::ConversionRange.new, E::ConversionRange.new("another message")
    assert_equal E::Parse::TryFromParsed::InsufficientInformation.new,
      E::Parse.from(E::TryFromParsed::InsufficientInformation.new)
    refute_equal E::Parse::TryFromParsed::InsufficientInformation.new, E::TryFromParsed::InsufficientInformation.new
    one = assert_raises(E::InvalidFormatDescription::InvalidModifier) { T::FormatDescription.parse_owned(3, "[day bar]") }
    assert_equal E::InvalidFormatDescription::InvalidModifier.new("bar", 5), one
    refute_equal E::InvalidFormatDescription::InvalidModifier.new("bar", 6), one
  end

  # Error and Format derive no PartialEq, and an error with no time value
  # behind it has none to compare, so each keeps Ruby's Exception#==:
  # the same class, message, and backtrace.
  def test_other_errors_keep_rubys_equality
    stamp = -> { T::Time::MIDNIGHT.format(T::FormatDescription.parse_owned(3, "[year]")) }
    first = assert_raises(E::Format::InsufficientTypeInformation, &stamp)
    second = assert_raises(E::Format::InsufficientTypeInformation, &stamp)
    refute_equal first, second, "different backtraces"
    assert_equal E::Format::ComponentRange.new("day", true), E::Format::ComponentRange.new("day", true)
    refute_equal E.new("time panicked: x"), E.new("time panicked: y")
    assert_equal E::Parse::ParseFromDescription.new("a"), E::Parse::ParseFromDescription.new("a")
    refute_equal E::Parse::ParseFromDescription.new("a"), E::Parse::ParseFromDescription.new("b")
  end

  # With large-dates, time 0.3.55 gives every version 3 year a range of its
  # own making (src/format_description/parse/format_item.rs:203-210), then
  # refuses any range beside repr:last_two (:579-582, :591-594), so it
  # refuses [year repr:last_two] at a byte index it never had. The gem
  # answers as time does; a time release that changes it fails here.
  def test_version_3_last_two_years_parse_as_time_parses_them
    ["[year repr:last_two]", "[year base:iso_week repr:last_two]"].each do |description|
      if LARGE_DATES
        error = assert_raises(E::InvalidFormatDescription::InvalidModifierCombination, description) do
          T::FormatDescription.parse_owned(3, description)
        end
        assert_equal "the `range` modifier is not valid at byte index 4294967295 when `repr:last_two` is used",
          error.message
      else
        assert_equal "26", date(2026, 10, 26).format(T::FormatDescription.parse_owned(3, description)), description
      end
    end
  end

  def test_a_wrong_version_is_refused
    [0, 4].each do |version|
      error = assert_raises(TypeError) { T::FormatDescription.parse_owned(version, "[year]") }
      assert_equal "invalid version provided", error.message
      error = assert_raises(TypeError) { T::FormatDescription.parse_borrowed(version, "[year]") }
      assert_equal "invalid version provided", error.message
    end
  end

  # An error's arguments are made one after another and then passed to
  # Class#new, which allocates the exception before initialize reads them.
  # With GC.stress on, Ruby makes a full collection at each allocation, so
  # arguments held where the collector cannot see them, such as a
  # Vec<Value>, are freed and their slots reused: initialize then gets
  # another object, such as a Class or the second String, or the child
  # crashes. The error has two Strings because the first is held only by
  # the arguments while the second is allocated. With a Vec, an error with
  # one String still passed on Ruby 4.0.10 on Linux, where this one failed.
  # GC.stress stays on the one call the test checks, and goes off before
  # anything else is raised, since every collection it adds costs many
  # times more on a loaded machine (docs/contributors/design/gate.md,
  # "Tests under the hook's load").
  def test_an_error_keeps_its_arguments_through_a_collection
    fields = in_child(<<~RUBY)
      t = Ferro::Time
      begin
        GC.stress = true
        t::FormatDescription.parse_owned(3, "[month repr:numerical case_sensitive:false]")
      rescue t::Error::InvalidFormatDescription::InvalidModifierCombination => e
        [e.modifier, e.context, e.index]
      ensure
        GC.stress = false
      end
    RUBY

    assert_equal ["case_sensitive", "for numerical month", 22], fields
  end
end
