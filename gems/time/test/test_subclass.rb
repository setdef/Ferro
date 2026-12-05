# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A class method that makes a new value answers an instance of its receiver,
# as Class#new does, and one that looks up a predefined value answers that
# value (docs/contributors/design/translation.md, "A class method that makes
# a value").
class TestSubclass < Minitest::Test
  include TimeSuite

  # The value classes that hold a time value and the class methods that
  # make one, each as the lambda that calls it on the class it is given.
  CONSTRUCTORS = {
    T::Date => {
      from_calendar_date: -> (k) { k.from_calendar_date(2024, Month::January, 2) },
      from_ordinal_date: -> (k) { k.from_ordinal_date(2024, 5) },
      from_iso_week_date: -> (k) { k.from_iso_week_date(2024, 1, Weekday::Monday) },
      from_julian_day: -> (k) { k.from_julian_day(2_460_000) },
      parse: -> (k) { k.parse("2024-01-02", fd("[year]-[month]-[day]")) },
      parse_with_defaults: -> (k) { k.parse_with_defaults("2024", fd("[year]"), parsed(month: 1, day: 1)) },
      try_from: -> (k) { k.try_from(parsed(year: 2024, month: 1, day: 1)) },
    },
    T::Time => {
      from_hms: -> (k) { k.from_hms(1, 2, 3) },
      from_hms_milli: -> (k) { k.from_hms_milli(1, 2, 3, 4) },
      from_hms_micro: -> (k) { k.from_hms_micro(1, 2, 3, 4) },
      from_hms_nano: -> (k) { k.from_hms_nano(1, 2, 3, 4) },
      parse: -> (k) { k.parse("01:02:03", fd("[hour]:[minute]:[second]")) },
      parse_with_defaults: -> (k) { k.parse_with_defaults("01", fd("[hour]"), parsed(minute: 0, second: 0)) },
      try_from: -> (k) { k.try_from(parsed(hour_24: 1, minute: 2, second: 3)) },
    },
    T::PlainDateTime => {
      new: -> (k) { k.new(a_date, a_time) },
      parse: -> (k) { k.parse(DATE_TIME, fd(DATE_TIME_FORMAT)) },
      parse_with_defaults: -> (k) { k.parse_with_defaults("2024-01-02", fd("[year]-[month]-[day]"), parsed(**CLOCK)) },
      try_from: -> (k) { k.try_from(parsed(year: 2024, month: 1, day: 1, **CLOCK_123)) },
    },
    T::UtcDateTime => {
      new: -> (k) { k.new(a_date, a_time) },
      now: :now,
      from_unix_timestamp: -> (k) { k.from_unix_timestamp(0) },
      from_unix_timestamp_nanos: -> (k) { k.from_unix_timestamp_nanos(0) },
      from: -> (k) { k.from(T::Timestamp.new(1, 2)) },
      parse: -> (k) { k.parse(DATE_TIME, fd(DATE_TIME_FORMAT)) },
      parse_with_defaults: -> (k) { k.parse_with_defaults("2024-01-02", fd("[year]-[month]-[day]"), parsed(**CLOCK)) },
      try_from: -> (k) { k.try_from(parsed(year: 2024, month: 1, day: 1, **CLOCK_123)) },
    },
    T::OffsetDateTime => {
      new_utc: -> (k) { k.new_utc(a_date, a_time) },
      new_in_offset: -> (k) { k.new_in_offset(a_date, a_time, T::UtcOffset.from_hms(1, 0, 0)) },
      now_utc: :now_utc,
      now_local: :now_local,
      from_unix_timestamp: -> (k) { k.from_unix_timestamp(0) },
      from_unix_timestamp_nanos: -> (k) { k.from_unix_timestamp_nanos(0) },
      from: -> (k) { k.from(T::Timestamp.new(1, 2)) },
      parse: -> (k) { k.parse("#{DATE_TIME} +01", fd("#{DATE_TIME_FORMAT} [offset_hour]")) },
      parse_with_defaults: lambda { |k|
        k.parse_with_defaults("2024-01-02 +01", fd("[year]-[month]-[day] [offset_hour]"), parsed(**CLOCK))
      },
      try_from: -> (k) { k.try_from(parsed(year: 2024, month: 1, day: 1, **CLOCK_123, offset_hour: 1)) },
    },
    T::Timestamp => {
      new: -> (k) { k.new(1, 2) },
      now: :now,
      from_seconds: -> (k) { k.from_seconds(1) },
      from_milliseconds: -> (k) { k.from_milliseconds(1) },
      from_microseconds: -> (k) { k.from_microseconds(1) },
      from_nanoseconds: -> (k) { k.from_nanoseconds(1) },
      from: -> (k) { k.from(T::UtcDateTime.from_unix_timestamp(5)) },
      parse: -> (k) { k.parse("1", fd("[unix_timestamp]")) },
      parse_with_defaults: -> (k) { k.parse_with_defaults("1", fd("[unix_timestamp]"), parsed) },
      try_from: -> (k) { k.try_from(parsed(unix_timestamp_nanos: 5)) },
    },
    T::UtcOffset => {
      from_hms: -> (k) { k.from_hms(1, 2, 3) },
      from_whole_seconds: -> (k) { k.from_whole_seconds(3600) },
      current_local_offset: :current_local_offset,
      local_offset_at: -> (k) { k.local_offset_at(T::OffsetDateTime.from_unix_timestamp(0)) },
      parse: -> (k) { k.parse("+01", fd("[offset_hour]")) },
      parse_with_defaults: -> (k) { k.parse_with_defaults("+01", fd("[offset_hour]"), parsed) },
      try_from: -> (k) { k.try_from(parsed(offset_hour: 1)) },
    },
    T::SignedDuration => {
      new: -> (k) { k.new(1, 2) },
      default: :default,
      weeks: -> (k) { k.weeks(1) },
      days: -> (k) { k.days(1) },
      hours: -> (k) { k.hours(1) },
      minutes: -> (k) { k.minutes(1) },
      seconds: -> (k) { k.seconds(1) },
      milliseconds: -> (k) { k.milliseconds(1) },
      microseconds: -> (k) { k.microseconds(1) },
      nanoseconds: -> (k) { k.nanoseconds(1) },
      nanoseconds_i128: -> (k) { k.nanoseconds_i128(1) },
      seconds_f32: -> (k) { k.seconds_f32(1.5) },
      seconds_f64: -> (k) { k.seconds_f64(1.5) },
      checked_seconds_f32: -> (k) { k.checked_seconds_f32(1.5) },
      checked_seconds_f64: -> (k) { k.checked_seconds_f64(1.5) },
      saturating_seconds_f32: -> (k) { k.saturating_seconds_f32(1.5) },
      saturating_seconds_f64: -> (k) { k.saturating_seconds_f64(1.5) },
      try_from: -> (k) { k.try_from(1.5) },
    },
  }.freeze

  DATE_TIME = "2024-01-02 01:02:03"
  DATE_TIME_FORMAT = "[year]-[month]-[day] [hour]:[minute]:[second]"
  CLOCK = { hour_24: 0, minute: 0, second: 0 }.freeze
  CLOCK_123 = { hour_24: 1, minute: 2, second: 3 }.freeze

  # Each value class, with a subclass of it that has a name, as one written
  # in a program has, and the anonymous one Class.new makes.
  NAMED = CONSTRUCTORS.keys.to_h do |klass|
    [klass, const_set(:"Named#{klass.name.split('::').last}", Class.new(klass))]
  end.freeze

  private def a_date = T::Date.from_calendar_date(2024, Month::January, 2)

  private def a_time = T::Time.from_hms(1, 2, 3)

  # A Parsed with the components given set, by name, as +set_name+ takes them.
  private def parsed(**components)
    parsed = T::Parsing::Parsed.default
    components.each do |name, value|
      parsed.public_send(:"set_#{name}", (name == :month) ? Month.try_from(value) : value)
    end
    parsed
  end

  # The value classes' own class, then a named subclass, then an anonymous
  # one, for each class method.
  private def each_constructor
    CONSTRUCTORS.each do |klass, methods|
      methods.each do |name, call|
        yield klass, name, call, [NAMED.fetch(klass), Class.new(klass)]
      end
    end
  end

  def test_a_class_method_that_makes_a_value_answers_an_instance_of_its_receiver
    each_constructor do |klass, name, call, subclasses|
      subclasses.each do |subclass|
        made = instance_exec(subclass, &call)

        assert_instance_of subclass, made, "#{subclass.superclass}.#{name} on #{subclass.name || 'an anonymous subclass'}"
      end
      assert_instance_of klass, instance_exec(klass, &call), "#{klass}.#{name}"
    end
  end

  def test_a_subclass_answers_what_its_superclass_answers
    each_constructor do |klass, name, call, subclasses|
      next if %i[now now_utc now_local].include?(name)

      subclasses.each do |subclass|
        assert_equal instance_exec(klass, &call), instance_exec(subclass, &call), "#{klass}.#{name}"
      end
    end
  end

  def test_a_value_of_a_subclass_is_frozen_and_shareable
    each_constructor do |klass, name, call, subclasses|
      subclasses.each do |subclass|
        made = instance_exec(subclass, &call)

        assert_predicate made, :frozen?, "#{klass}.#{name}"
        assert Ractor.shareable?(made), "#{klass}.#{name}"
      end
    end
  end

  def test_a_class_method_that_may_answer_nothing_still_does
    subclass = Class.new(T::SignedDuration)

    assert_nil subclass.checked_seconds_f64(Float::NAN)
    assert_nil subclass.checked_seconds_f32(Float::NAN)
    assert_instance_of subclass, subclass.checked_seconds_f64(1.5)
  end

  # Month and Weekday are closed enums in Rust, so a lookup answers the
  # variant itself, as Encoding.find answers the Encoding, whatever the
  # receiver.
  def test_a_lookup_of_a_closed_enums_value_answers_that_value
    [[Month, "January", 1, Month::January], [Weekday, "Monday", nil, Weekday::Monday]].each do |klass, text, number, value|
      [Class.new(klass), klass].each do |receiver|
        assert_same value, receiver.from_str(text)
        assert_same value, receiver.try_from(number) if number
      end
    end
  end

  FD = T::FormatDescription
  M = FD::Modifier

  # A component's class and its modifier's share a name, Day for Day, in
  # the gem's registries, which the tests read as the gem does.
  COMPONENTS = FD::Component.const_get(:CLASSES)
  MODIFIERS = M.const_get(:CLASSES)

  NAMED_COMPONENTS = COMPONENTS.to_h do |key, klass|
    [key, const_set(:"Named#{key}Component", Class.new(klass))]
  end.freeze

  NAMED_MODIFIERS = MODIFIERS.to_h do |key, klass|
    [key, const_set(:"Named#{key}Modifier", Class.new(klass))]
  end.freeze

  # The modifier a component of +key+ takes: its default, or for Ignore, which
  # time gives no default, a count.
  private def modifier_for(key)
    klass = MODIFIERS.fetch(key)
    klass.respond_to?(:default) ? klass.default : klass.count(1)
  end

  # time's Component variants hold a modifier, and Component::Day.new(modifier)
  # makes a variant, so on a subclass it answers a variant of that subclass
  # whatever name the subclass has.
  def test_a_component_variant_built_on_a_subclass_is_an_instance_of_it
    COMPONENTS.each do |key, klass|
      modifier = modifier_for(key)
      [NAMED_COMPONENTS.fetch(key), Class.new(klass)].each do |subclass|
        made = subclass.new(modifier)

        assert_instance_of subclass, made, key
        assert_equal klass.new(modifier).debug, made.debug, key
      end
    end
  end

  def test_a_component_variant_of_a_subclass_still_refuses_another_variants_modifier
    subclass = Class.new(FD::Component::Day)

    error = assert_raises(TypeError) { subclass.new(M::Hour.default) }
    assert_equal "no implicit conversion of #{M::Hour} into #{M::Day}", error.message
  end

  # Day::default() is a Day, so Sub.default is a Sub, holding the fields the
  # default holds.
  def test_default_of_a_modifier_that_holds_fields_answers_an_instance_of_its_receiver
    MODIFIERS.each do |key, klass|
      next unless klass.respond_to?(:default)

      [NAMED_MODIFIERS.fetch(key), Class.new(klass)].each do |subclass|
        made = subclass.default

        assert_instance_of subclass, made, key
        assert_equal klass.default.to_h, made.to_h, key
        assert_equal klass.default.debug, made.debug, key
      end
      assert_same klass.default, klass.default, key
    end
  end

  def test_count_on_a_subclass_of_ignore_answers_an_instance_of_it
    subclass = Class.new(M::Ignore)

    assert_instance_of subclass, subclass.count(2)
    assert_equal M::Ignore.count(2).debug, subclass.count(2).debug
  end

  # Padding, MonthRepr, and the other modifier enums are closed enums in
  # Rust, so default answers their variant whatever the receiver.
  def test_default_of_a_modifier_enum_answers_its_variant
    enums = M.constants.map { |name| M.const_get(name) }.select do |klass|
      klass.is_a?(Class) && !(klass < Data) && klass.respond_to?(:default)
    end

    refute_empty enums
    enums.each do |klass|
      assert_same klass.default, Class.new(klass).default, klass
    end
  end

  E = T::Error

  ERROR_STRUCTS = {
    E::ConversionRange => -> { E::ConversionRange.new("out of range") },
    E::IndeterminateOffset => -> { E::IndeterminateOffset.new },
    E::DifferentVariant => -> { E::DifferentVariant.new },
    E::InvalidVariant => -> { E::InvalidVariant.new },
    E::ComponentRange => -> { E::ComponentRange.new("year", true) },
  }.freeze

  NAMED_ERRORS = ERROR_STRUCTS.keys.to_h do |klass|
    [klass, const_set(:"Named#{klass.name.split('::').last}Error", Class.new(klass))]
  end.freeze

  # An error type that is a struct in time, not an enum, converts from the
  # error that holds it as TryFrom<Error> does: into a value of the type the
  # call names, so on a subclass into an instance of the subclass, with what
  # the error held.
  def test_try_from_on_a_subclass_of_a_struct_error_answers_an_instance_of_it
    ERROR_STRUCTS.each do |klass, make|
      [NAMED_ERRORS.fetch(klass), Class.new(klass)].each do |subclass|
        made = subclass.try_from(make.call)

        assert_instance_of subclass, made, klass
        assert_equal make.call.message, made.message, klass
        assert_equal make.call.debug, made.debug, klass
        assert_same made, subclass.try_from(made), klass
      end
      error = make.call

      assert_same error, klass.try_from(error), klass
    end
  end

  def test_try_from_on_a_subclass_of_component_range_reads_the_variants_that_hold_one
    subclass = Class.new(E::ComponentRange)

    from_format = subclass.try_from(E::Format::ComponentRange.new("year", false))

    assert_instance_of subclass, from_format
    assert_equal "year", from_format.name
    refute from_format.is_conditional
    assert_instance_of subclass, subclass.try_from(E::TryFromParsed::ComponentRange.new("day", true))
  end

  def test_try_from_on_a_subclass_of_a_struct_error_still_refuses_another_variant
    subclass = Class.new(E::ConversionRange)

    assert_raises(E::DifferentVariant) { subclass.try_from(E::InvalidVariant.new) }
    assert_raises(TypeError) { subclass.try_from("x") }
  end
end

# An instance of a subclass goes where the class's own instance goes as an
# argument, as a Ruby method that takes a Data value accepts its subclasses.
class TestSubclassArguments < Minitest::Test
  include TimeSuite

  FD = T::FormatDescription
  ISO = FD::WellKnown::Iso8601

  def test_a_component_variant_takes_a_subclass_instance_of_its_modifier
    [Class.new(FD::Modifier::Day), Class.new(FD::Modifier::Day) { def self.name = "NamedDay" }].each do |subclass|
      modifier = subclass.default
      made = FD::Component::Day.new(modifier)

      assert_equal FD::Component::Day.new(FD::Modifier::Day.default).debug, made.debug
    end
  end

  def test_a_time_precision_setter_takes_a_subclass_instance_of_a_precision
    [ISO::TimePrecision::Hour, ISO::TimePrecision::Minute, ISO::TimePrecision::Second].each do |klass|
      [Class.new(klass), Class.new(klass) { def self.name = "NamedPrecision" }].each do |subclass|
        config = ISO::Config::DEFAULT.set_time_precision(subclass.new(decimal_digits: 3))

        assert_equal ISO::Config::DEFAULT.set_time_precision(klass.new(decimal_digits: 3)).debug, config.debug
      end
    end
  end
end

# The native helper that holds a value again as an instance of a class the
# caller gives is reachable from Ruby through const_get, so it refuses a
# class that is not the value's own or a subclass of it: a T_DATA object of
# Integer or String would crash the VM when Ruby called a method on it.
class TestWrapAsReceivers < Minitest::Test
  include TimeSuite

  private def a_date = T::Date.from_calendar_date(2024, Month::January, 2)

  private def a_time = T::Time.from_hms(1, 2, 3)

  def samples
    [
      T::Date.from_ordinal_date(2024, 5),
      T::Time.from_hms(1, 2, 3),
      T::PlainDateTime.new(a_date, a_time),
      T::UtcDateTime.new(a_date, a_time),
      T::Timestamp.new(1, 2),
      T::OffsetDateTime.new_utc(a_date, a_time),
      T::UtcOffset.from_hms(1, 0, 0),
      T::Duration.new(1, 2),
    ]
  end

  def test_a_class_that_is_not_the_values_class_or_a_subclass_raises_type_error
    native = T.const_get(:Native)
    samples.each do |value|
      unrelated = samples.map(&:class).find { |klass| klass != value.class }
      [Integer, String, Object, unrelated].each do |klass|
        assert_raises(TypeError, "#{value.class} as #{klass}") { native.wrap_as(value, klass) }
      end
    end
  end

  def test_a_subclass_still_wraps
    native = T.const_get(:Native)
    samples.each do |value|
      subclass = Class.new(value.class)
      wrapped = native.wrap_as(value, subclass)

      assert_instance_of subclass, wrapped
      assert_equal value, wrapped
      assert_predicate wrapped, :frozen?
    end
  end
end
