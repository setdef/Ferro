# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "socket"

# notify-rust's enums and their conversions, which every platform has. The
# Urgency tests port notify-rust 4.19.0's tests/conversion.rs, and the
# Timeout ones its doc tests (src/timeout.rs:5-12, :28-33,
# src/notification.rs:370-384).
class TestValues < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  def test_urgency_has_three_frozen_constants
    assert_equal %w[Low Normal Critical], [urgency::Low, urgency::Normal, urgency::Critical].map(&:debug)
    assert [urgency::Low, urgency::Normal, urgency::Critical].all?(&:frozen?)
    assert_raises(NoMethodError) { urgency.new(:Low) }
  end

  # notify-rust derives Debug for each value (src/urgency.rs:27,
  # src/timeout.rs:13, src/response.rs:21, :63, :110, src/hints.rs:39,
  # src/notification_id.rs:19, src/lib.rs:247), and Rust formats the text
  # from the value the Ruby one stands for, quotes and escapes included.
  def test_values_debug_as_notify_rust_derives
    response = NotifyRust::NotificationResponse
    close = NotifyRust::CloseReason

    assert_equal %w[Default Never Milliseconds(6000)],
      [NotifyRust::Timeout::Default, NotifyRust::Timeout::Never, NotifyRust::Timeout::Milliseconds.new(6000)].map(&:debug)
    assert_equal %w[Expired Dismissed CloseAction Other(7)],
      [close::Expired, close::Dismissed, close::CloseAction, close::Other.new(7)].map(&:debug)
    assert_equal ["Default", 'Action("ok")', 'Reply("On \\"my\\" way")', "Closed(Other(4))"],
      [
        response::Default,
        response::Action.new("ok"),
        response::Reply.new('On "my" way'),
        response::Closed.new(close::Other.new(4)),
].map(&:debug)
    assert_equal ['Custom("clicked_a")', "Closed(Expired)"],
      [NotifyRust::ActionResponse::Custom.new("clicked_a"), NotifyRust::ActionResponse::Closed.new(close::Expired)]
        .map(&:debug)
    assert_equal ["Xdg(42)", 'Mac("my-app.status")'],
      [NotifyRust::NotificationId::Xdg.new(42), NotifyRust::NotificationId::Mac.new("my-app.status")].map(&:debug)
    assert_equal 'ServerInformation { name: "dunst", vendor: "knopwob", version: "1.12", spec_version: "1.2" }',
      NotifyRust::ServerInformation.new(name: "dunst", vendor: "knopwob", version: "1.12", spec_version: "1.2").debug
  end

  def test_hints_debug_as_notify_rust_derives
    hint = NotifyRust::Hint

    assert_equal [
      "ActionIcons(true)",
      'Category("email")',
      "X(-12)",
      "Urgency(Critical)",
      'Custom("x-dunst-stack-tag", "volume")',
      'CustomInt("value", 40)',
      "Invalid",
],
      [
        hint::ActionIcons.new(true),
        hint::Category.new("email"),
        hint::X.new(-12),
        hint::Urgency.new(urgency::Critical),
        hint::Custom.new("x-dunst-stack-tag", "volume"),
        hint::CustomInt.new("value", 40),
        hint::Invalid,
].map(&:debug)
  end

  # A variant refuses, where it is built, a field Rust's type checker
  # would refuse, and holds what Rust would: magnus converts an integer
  # field to its Rust type, as it converts any argument.
  def test_a_variant_refuses_a_field_rust_would_refuse
    close = NotifyRust::CloseReason
    hint = NotifyRust::Hint

    assert_raises(TypeError) { NotifyRust::NotificationResponse::Action.new(:ok) }
    assert_raises(TypeError) { hint::Category.new(nil) }
    assert_equal "no implicit conversion of String into true or false",
      assert_raises(TypeError) { hint::Resident.new("yes") }.message
    assert_raises(TypeError) { hint::Custom.new("k", 1) }
    assert_raises(TypeError) { hint::CustomInt.new("k", "1") }
    assert_equal "no implicit conversion of Symbol into Ferro::NotifyRust::Urgency",
      assert_raises(TypeError) { hint::Urgency.new(:Low) }.message
    assert_raises(TypeError) { NotifyRust::NotificationResponse::Closed.new(:Expired) }
    assert_raises(TypeError) { NotifyRust::ActionResponse::Closed.new(nil) }
    assert_raises(RangeError) { close::Other.new(-1) }
    assert_raises(RangeError) { NotifyRust::Timeout::Milliseconds.new(2 ** 32) }
    assert_raises(RangeError) { hint::X.new(2 ** 31) }
    assert_raises(RangeError) { NotifyRust::NotificationId::Xdg.new(-1) }
    assert_equal [1], hint::X.new(1.5).to_a
    assert_equal "X(1)", hint::X.new(1.5).debug
  end

  def test_inspect_stays_rubys
    assert_match(/\A#<Ferro::NotifyRust::Urgency:0x\h+ @name=:Low>\z/, urgency::Low.inspect)
    assert_match(/\A#<Ferro::NotifyRust::CloseReason::Unit:0x\h+ @name=:Expired>\z/, NotifyRust::CloseReason::Expired.inspect)
    assert_match(/\A#<Ferro::NotifyRust::Timeout::Milliseconds:0x\h+ @fields=\[6000\]>\z/,
      NotifyRust::Timeout::Milliseconds.new(6000).inspect)
    assert_match(/\A#<Ferro::NotifyRust::Hint::Category:0x\h+ @fields=\["email"\]>\z/,
      NotifyRust::Hint::Category.new("email").inspect)
  end

  # Rust reads a tuple variant by position
  # (docs/contributors/design/translation.md), and deconstruct and to_a give
  # the fields in Rust order.
  def test_tuple_variants_are_positional_through_deconstruct_and_to_a
    close = NotifyRust::CloseReason
    hint = NotifyRust::Hint
    {
      NotifyRust::Timeout::Milliseconds.new(6000) => [6000],
      hint::Category.new("email") => ["email"],
      hint::Resident.new(true) => [true],
      hint::X.new(-12) => [-12],
      hint::Urgency.new(urgency::Critical) => [urgency::Critical],
      hint::Custom.new("k", "v") => %w[k v],
      hint::CustomInt.new("n", 40) => ["n", 40],
      close::Other.new(7) => [7],
      NotifyRust::NotificationResponse::Action.new("ok") => ["ok"],
      NotifyRust::NotificationResponse::Closed.new(close::Expired) => [close::Expired],
      NotifyRust::NotificationId::Xdg.new(42) => [42],
      NotifyRust::NotificationId::Mac.new("my-app.status") => ["my-app.status"],
      NotifyRust::NotificationResponse::Reply.new("On my way") => ["On my way"],
    }.each do |variant, fields|
      assert_equal fields, variant.to_a, variant.inspect
      assert_equal variant.deconstruct, variant.to_a
      assert_predicate variant, :frozen?
      assert_predicate variant.to_a, :frozen?
      assert_equal variant, variant.dup
      assert_predicate variant.dup, :frozen?
      assert_predicate variant.clone, :frozen?
      copy = Marshal.load(Marshal.dump(variant))
      assert_equal variant.to_a.map(&:class), copy.to_a.map(&:class), variant.inspect
      assert_equal variant, copy, variant.inspect
      assert_predicate copy, :frozen?
      # notify-rust names no field, so no reader, keyword, or Hash names one.
      %i[value key text reason raw_reason to_h with members deconstruct_keys].each do |name|
        refute_respond_to variant, name, variant.inspect
      end
    end
    assert_raises(TypeError) { NotifyRust::Timeout::Milliseconds.new(value: 6000) }

    case NotifyRust::Timeout::Milliseconds.new(6000)
    in NotifyRust::Timeout::Milliseconds[milliseconds] then assert_equal 6000, milliseconds
    end
    ms, = NotifyRust::Timeout::Milliseconds.new(9).to_a
    assert_equal 9, ms
  end

  # notify-rust derives Copy and Clone for Urgency (src/urgency.rs:27),
  # Timeout (src/timeout.rs:13), and CloseReason (src/response.rs:21), so a
  # Rust copy is the value itself, as the Copy row of
  # docs/contributors/design/translation.md has it. A tuple variant's field
  # is a number, so its copy is the variant itself too.
  def test_a_copy_of_a_copy_value_is_the_value
    [
      urgency::Low,
      urgency::Critical,
      NotifyRust::Timeout::Default,
      NotifyRust::Timeout::Never,
      NotifyRust::Timeout::Milliseconds.new(6000),
      NotifyRust::CloseReason::Expired,
      NotifyRust::CloseReason::Other.new(7),
    ].each { |value| assert_a_copy_is_the_value(value) }
  end

  # Hint and the responses derive Clone but not Copy, so a copy is a
  # frozen value equal to the original, not the original.
  def test_a_copy_of_a_clone_only_value_is_an_equal_frozen_value
    [NotifyRust::Hint::Invalid, NotifyRust::NotificationResponse::Default].each do |value|
      refute_same value, value.dup
      assert_equal value, value.dup
      assert_predicate value.dup, :frozen?
    end
  end

  # Rust gives each variant the discriminant src/urgency.rs:27-35 declares,
  # and the gem asks Rust for it.
  def test_urgency_to_i_is_the_discriminant
    assert_equal [0, 1, 2], [urgency::Low, urgency::Normal, urgency::Critical].map(&:to_i)
    assert_equal [urgency::Low, urgency::Normal, urgency::Critical], (0..2).map { |n| urgency.from(n) }
  end

  def test_urgency_from_int
    assert_equal urgency::Low, urgency.from(0)
    assert_equal urgency::Normal, urgency.from(1)
    assert_equal urgency::Critical, urgency.from(2)
    assert_equal urgency::Critical, urgency.from(900)
    assert_equal urgency::Critical, urgency.from((2 ** 64) - 1)
    assert_raises(RangeError) { urgency.from(-1) }
  end

  def test_urgency_from_option_int
    assert_equal urgency::Normal, urgency.from(nil)
  end

  def test_urgency_from_str
    assert_equal urgency::Low, urgency.try_from("low")
    assert_equal urgency::Low, urgency.try_from("lo")
    assert_equal urgency::Normal, urgency.try_from("medium")
    assert_equal urgency::Normal, urgency.try_from("Normal")
    assert_equal urgency::Normal, urgency.try_from("NoRmaL")
    assert_equal urgency::Critical, urgency.try_from("High")
    assert_equal urgency::Critical, urgency.try_from("Hi")
    assert_equal urgency::Critical, urgency.try_from("Critical")
  end

  def test_an_unknown_urgency_raises_notify_rusts_conversion_error
    error = assert_raises(NotifyRust::Error::Conversion) { urgency.try_from("urgent") }

    assert_equal 'Conversion Error: invalid input "urgent"', error.message
    assert_raises(TypeError) { urgency.try_from(:low) }
  end

  def test_timeout_parses_as_notify_rust_does
    assert_equal NotifyRust::Timeout::Default, NotifyRust::Timeout.from_str("default")
    assert_equal NotifyRust::Timeout::Never, NotifyRust::Timeout.from_str("never")
    assert_equal NotifyRust::Timeout::Milliseconds.new(42), NotifyRust::Timeout.from_str("42")
    error = assert_raises(ArgumentError) { NotifyRust::Timeout.from_str("soon") }
    assert_equal "invalid digit found in string", error.message
  end

  def test_timeout_from_i32
    assert_equal NotifyRust::Timeout::Milliseconds.new(234), NotifyRust::Timeout.from(234)
    assert_equal NotifyRust::Timeout::Default, NotifyRust::Timeout.from(-234)
    assert_equal NotifyRust::Timeout::Never, NotifyRust::Timeout.from(0)
    assert_raises(RangeError) { NotifyRust::Timeout.from(2 ** 31) }
    assert_raises(TypeError) { NotifyRust::Timeout.from("234") }
  end

  # From<Duration> for Timeout (src/timeout.rs:46-56), with the Duration as
  # seconds (docs/contributors/design/translation.md). An Integer is
  # From<i32>'s milliseconds, as an integer literal is in Rust, so a
  # Duration is any other Numeric. Ports the doc tests at
  # src/notification.rs:370-384.
  def test_timeout_from_a_duration_in_seconds
    timeout = NotifyRust::Timeout

    assert_equal timeout::Milliseconds.new(2000), timeout.from(2.0)
    assert_equal timeout::Milliseconds.new(1500), timeout.from(3r / 2)
    assert_same timeout::Never, timeout.from(0.0)
    assert_same timeout::Default, timeout.from(18_446_744_073_709_551.615)
    assert_equal timeout::Milliseconds.new(1), timeout.from(0.0015), "as_millis truncates"
    assert_equal timeout::Milliseconds.new(1500), NotifyRust::Notification.new.timeout(1.5).timeout
    assert_equal "cannot convert float seconds to Duration: value is negative",
      assert_raises(ArgumentError) { timeout.from(-1.0) }.message
    assert_equal "cannot convert float seconds to Duration: value is either too big or NaN",
      assert_raises(ArgumentError) { timeout.from(Float::NAN) }.message
  end

  def test_timeout_as_the_specification_sends_it
    assert_equal(-1, NotifyRust::Timeout::Default.to_i)
    assert_equal 0, NotifyRust::Timeout::Never.to_i
    assert_equal 6000, NotifyRust::Timeout::Milliseconds.new(6000).to_i
    # Rust's `as i32` wraps; notify-rust sends this to the server as -1.
    assert_equal(-1, NotifyRust::Timeout::Milliseconds.new((2 ** 32) - 1).to_i)
    assert_raises(RangeError) { NotifyRust::Timeout::Milliseconds.new(2 ** 32).to_i }
  end

  def test_timeout_defaults_to_default
    assert_same NotifyRust::Timeout::Default, NotifyRust::Timeout.default
    assert_kind_of NotifyRust::Timeout, NotifyRust::Timeout::Milliseconds.new(1)
  end

  def test_close_reason_from_the_specifications_codes
    assert_same NotifyRust::CloseReason::Expired, NotifyRust::CloseReason.from(1)
    assert_same NotifyRust::CloseReason::Dismissed, NotifyRust::CloseReason.from(2)
    assert_same NotifyRust::CloseReason::CloseAction, NotifyRust::CloseReason.from(3)
    assert_equal NotifyRust::CloseReason::Other.new(4), NotifyRust::CloseReason.from(4)
    assert_equal NotifyRust::CloseReason::Other.new(0), NotifyRust::CloseReason.from(0)
  end

  def test_notification_response_from_a_key_is_an_action
    assert_equal NotifyRust::NotificationResponse::Action.new("ok"), NotifyRust::NotificationResponse.from("ok")
    assert NotifyRust::NotificationResponse::Default.is_default_action
    refute NotifyRust::NotificationResponse.from("default").is_default_action
    closed = NotifyRust::NotificationResponse::Closed.new(NotifyRust::CloseReason::Dismissed)

    refute closed.is_default_action
    closed => NotifyRust::NotificationResponse::Closed[reason]
    assert_equal NotifyRust::CloseReason::Dismissed, reason
  end

  def test_action_response_from_a_key_is_custom
    made = NotifyRust::ActionResponse.from("default")
    assert_instance_of NotifyRust::ActionResponse::Custom, made
    assert_equal ["default"], made.to_a
    assert_kind_of NotifyRust::ActionResponse, NotifyRust::ActionResponse::Closed.new(NotifyRust::CloseReason::Expired)
  end

  def test_notification_id_from_a_number_or_a_string
    assert_equal NotifyRust::NotificationId::Xdg.new(42), NotifyRust::NotificationId.from(42)
    assert_equal NotifyRust::NotificationId::Mac.new("my-app.status"), NotifyRust::NotificationId.from("my-app.status")
    assert_raises(RangeError) { NotifyRust::NotificationId.from(2 ** 32) }
  end

  def test_hint_from_key_val
    hint = NotifyRust::Hint

    assert_equal hint::ActionIcons.new(true), hint.from_key_val("action-icons", "true")
    assert_equal hint::Category.new("email"), hint.from_key_val("category", "email")
    assert_equal hint::DesktopEntry.new("firefox"), hint.from_key_val("desktop-entry", "firefox")
    assert_equal hint::ImagePath.new("/a.png"), hint.from_key_val("image-path", "/a.png")
    assert_equal hint::Resident.new(false), hint.from_key_val("resident", "false")
    assert_equal hint::SoundFile.new("/a.oga"), hint.from_key_val("sound-file", "/a.oga")
    assert_equal hint::SoundName.new("bell"), hint.from_key_val("sound-name", "bell")
    assert_equal hint::SuppressSound.new(true), hint.from_key_val("suppress-sound", "true")
    assert_equal hint::Transient.new(true), hint.from_key_val("transient", "true")
    assert_equal hint::X.new(-12), hint.from_key_val("x", "-12")
    assert_equal hint::Y.new(7), hint.from_key_val("y", "7")
  end

  # `Hint::from_key_val` answers `Result<Hint, String>` (src/hints.rs:129),
  # an error that is only a message, which raises `RuntimeError` as the
  # translation table's row for it has it. The bool and integer reasons are
  # the `Display` text of std's parse errors, but notify-rust turns them
  # into a `String` before they leave `from_key_val`.
  def test_hint_from_key_val_raises_notify_rusts_reasons_as_runtime_errors
    hint = NotifyRust::Hint

    assert_equal "unknown name", assert_raises(RuntimeError) { hint.from_key_val("urgency", "low") }.message
    assert_equal "provided string was not `true` or `false`",
      assert_raises(RuntimeError) { hint.from_key_val("resident", "yes") }.message
    assert_equal "invalid digit found in string", assert_raises(RuntimeError) { hint.from_key_val("x", "left") }.message
  end

  def test_hint_accessors_answer_as_notify_rusts_do
    hint = NotifyRust::Hint

    assert hint::Transient.new(true).as_bool
    assert_nil hint::Category.new("email").as_bool
    assert_equal 3, hint::Y.new(3).as_i32
    assert_nil hint::CustomInt.new("value", 3).as_i32
    assert_equal "bell", hint::SoundName.new("bell").as_str
    assert_nil hint::Category.new("email").as_str
    assert_nil hint::Custom.new("k", "v").as_str
    assert_nil hint::Invalid.as_bool
    assert_nil hint::Urgency.new(urgency::Low).as_str
  end

  # A value without data is Copy and PartialEq in Rust, so a copy of it is
  # the value: Never == Never however it was copied, and a copy of Default
  # is still the default action.
  def test_a_value_without_data_equals_its_copies
    response = NotifyRust::NotificationResponse
    units = [
      urgency::Low,
      urgency::Critical,
      NotifyRust::CloseReason::Expired,
      NotifyRust::CloseReason::CloseAction,
      response::Default,
      NotifyRust::Hint::Invalid,
    ]
    units.each do |unit|
      [unit.dup, unit.clone, Marshal.load(Marshal.dump(unit))].each do |copy|
        assert_equal unit, copy, unit.debug
        assert unit.eql?(copy), unit.debug
        assert_equal unit.hash, copy.hash, unit.debug
        assert_predicate copy, :frozen?, unit.debug
      end
    end
    assert_predicate Marshal.load(Marshal.dump(response::Default)), :is_default_action
    assert_predicate response::Default.dup, :is_default_action
    refute_predicate Marshal.load(Marshal.dump(response::Action.new("default"))), :is_default_action
    refute_equal NotifyRust::Timeout::Never, NotifyRust::Timeout::Default
    refute_equal NotifyRust::CloseReason::Expired, NotifyRust::CloseReason::Dismissed
    refute_equal response::Default, NotifyRust::Timeout::Default
    refute NotifyRust::CloseReason::Expired.eql?(NotifyRust::CloseReason::Dismissed)
  end

  # notify-rust derives PartialEq and Eq for Timeout (src/timeout.rs:13) and
  # NotificationId (src/notification_id.rs:19) and no Hash, so == compares
  # by value and eql? and hash stay Ruby's identity, as
  # docs/contributors/design/translation.md has it: Ruby requires objects that
  # are eql? to hash alike, and Rust has no hash for eql? to agree with.
  def test_a_type_that_derives_eq_without_hash_compares_by_value_and_keeps_rubys_eql_and_hash
    [
      [NotifyRust::Timeout::Milliseconds.new(5), NotifyRust::Timeout::Milliseconds.new(5)],
      [NotifyRust::NotificationId::Xdg.new(7), NotifyRust::NotificationId::Xdg.new(7)],
      [NotifyRust::NotificationId::Mac.new("id"), NotifyRust::NotificationId::Mac.new("id")],
      [NotifyRust::Timeout::Never, Marshal.load(Marshal.dump(NotifyRust::Timeout::Never))],
      [NotifyRust::Timeout::Default, Marshal.load(Marshal.dump(NotifyRust::Timeout::Default))],
    ].each do |first, second|
      assert_equal first, second, first.debug
      refute first.eql?(second), first.debug
      refute_equal first.hash, second.hash, first.debug
      assert_nil({ first => 1 }[second], first.debug)
      assert first.eql?(first), first.debug
      assert_equal first.hash, first.hash, first.debug
    end
    refute_equal NotifyRust::Timeout::Milliseconds.new(5), NotifyRust::Timeout::Milliseconds.new(6)
    refute_equal NotifyRust::NotificationId::Xdg.new(7), NotifyRust::NotificationId::Mac.new("7")
    assert_equal 2, [NotifyRust::NotificationId::Xdg.new(7), NotifyRust::NotificationId::Xdg.new(7)].uniq.size
  end

  # notify-rust derives only Clone and Debug for ActionResponse
  # (src/response.rs:110), so Rust code cannot compare two, and none of
  # == (even for the same fields), eql?, and hash goes beyond identity
  # (docs/contributors/design/translation.md).
  def test_action_response_compares_by_identity
    response = NotifyRust::ActionResponse
    [response::Custom.new("clicked_a"), response::Closed.new(NotifyRust::CloseReason::Dismissed)].each do |first|
      same = first.is_a?(response::Custom) ? response::Custom.new("clicked_a") : response::Closed.new(NotifyRust::CloseReason::Dismissed)
      [same, first.dup, first.clone, Marshal.load(Marshal.dump(first))].each do |other|
        refute_equal first, other, first.debug
        refute first.eql?(other), first.debug
        refute_equal first.hash, other.hash, first.debug
        assert_equal first.to_a, other.to_a, first.debug
      end
      assert_equal first, first
      assert first.eql?(first)
    end
  end

  # notify-rust derives only Debug for ServerInformation (src/lib.rs:247,
  # src/xdg/mod.rs:550), so Data's value equality would add what Rust code
  # cannot write.
  def test_server_information_compares_by_identity
    fields = { name: "dunst", vendor: "knopwob", version: "1.12", spec_version: "1.2" }
    info = NotifyRust::ServerInformation.new(**fields)
    [NotifyRust::ServerInformation.new(**fields), info.dup, info.with(name: "dunst")].each do |other|
      refute_equal info, other
      refute info.eql?(other)
      refute_equal info.hash, other.hash
      assert_equal info.to_h, other.to_h
    end
    assert_equal info, info
    assert info.eql?(info)
  end

  # miniver's Version derives Eq beside a PartialEq it writes by hand
  # (src/miniver.rs:4, :39-43), and no Hash.
  def test_a_spec_version_compares_by_value_and_keeps_rubys_eql_and_hash
    skip_unless_platform(:linux)
    first = NotifyRust::Version.__send__(:new, 1, 2)
    second = NotifyRust::Version.__send__(:new, 1, 2)

    assert_equal first, second
    refute first.eql?(second)
    refute_equal first.hash, second.hash
    assert first.eql?(first)
  end

  def test_hints_compare_by_value
    assert_equal NotifyRust::Hint::Category.new("email"), NotifyRust::Hint::Category.new("email")
    refute_equal NotifyRust::Hint::Category.new("email"), NotifyRust::Hint::DesktopEntry.new("email")
    refute_equal NotifyRust::Hint::Custom.new("k", "v"), NotifyRust::Hint::Custom.new("k", "w")
    assert_equal 1, [NotifyRust::Hint::Resident.new(true), NotifyRust::Hint::Resident.new(true)].uniq.size
    assert_equal NotifyRust::Hint::X.new(1).hash, NotifyRust::Hint::X.new(1).hash
    assert NotifyRust::Hint::X.new(1).eql?(NotifyRust::Hint::X.new(1))
    refute NotifyRust::Hint::X.new(1).eql?(NotifyRust::Hint::Y.new(1))
    assert_equal({ NotifyRust::Hint::X.new(1) => :x }, { NotifyRust::Hint::X.new(1) => :x })
  end

  def test_server_information_holds_four_strings
    info = NotifyRust::ServerInformation.new(name: "dunst", vendor: "knopwob", version: "1.12", spec_version: "1.2")

    assert_equal %w[dunst knopwob 1.12 1.2], info.to_h.values
  end

  # A hint's fields are made before the symbol and the array that hold
  # them, and each allocation can collect. Held in a Vec on Rust's heap,
  # which the collector does not scan, a String was freed before the array
  # read it; GC.stress collects at every allocation, so the child crashes
  # without them on the stack.
  def test_a_hint_keeps_its_fields_through_a_collection
    (hints,) = in_child(<<~RUBY)
      hint = Ferro::NotifyRust::Hint
      GC.stress = true
      hints = 100.times.map do
        [hint.from_key_val("category", "email"), hint.from_key_val("resident", "true")]
      end
      GC.stress = false
      hints.map { |pair| pair.map(&:debug) }.uniq
    RUBY

    assert_equal [[NotifyRust::Hint::Category.new("email").debug, NotifyRust::Hint::Resident.new(true).debug]], hints
  end

  # Ports notify-rust 4.19.0's miniver tests (src/miniver.rs:47-56): a
  # Version orders by major, then minor. Rust code outside notify-rust
  # cannot name the type, so Ruby code cannot make one either.
  def test_a_spec_version_orders_by_major_then_minor
    skip_unless_platform(:linux)
    version = -> (major, minor) { NotifyRust::Version.__send__(:new, major, minor) }

    assert_operator version[1, 3], :>=, version[1, 2]
    assert_operator version[1, 2], :>=, version[1, 2]
    assert_equal version[1, 2], version[1, 2]
    assert_operator version[1, 1], :<=, version[1, 2]
    assert_operator version[2, 0], :>, version[1, 9]
    assert_nil version[1, 2] <=> "1.2"
    assert_raises(NoMethodError) { NotifyRust::Version.new(1, 2) }
    assert_raises(NoMethodError) { NotifyRust::Version[1, 2] }
  end

  # miniver's Version implements Ord (src/miniver.rs:45): max and min answer
  # one of the two objects, and on a tie max answers the argument and min the
  # receiver, where [a, b].max and [a, b].min answer the first.
  def test_a_spec_version_answers_the_greater_or_lesser_object
    skip_unless_platform(:linux)
    version = -> (major, minor) { NotifyRust::Version.__send__(:new, major, minor) }
    older = version[1, 2]
    newer = version[1, 3]

    assert_same newer, older.max(newer)
    assert_same newer, newer.max(older)
    assert_same older, older.min(newer)
    assert_same older, newer.min(older)
  end

  def test_a_spec_version_answers_max_to_the_argument_and_min_to_the_receiver_on_a_tie
    skip_unless_platform(:linux)
    first = NotifyRust::Version.__send__(:new, 1, 2)
    second = NotifyRust::Version.__send__(:new, 1, 2)

    assert_equal first, second
    refute_same first, second
    assert_same second, first.max(second)
    assert_same first, first.min(second)
    assert_same first, [first, second].max
  end

  def test_a_spec_version_answers_max_and_min_for_a_version_of_any_class
    skip_unless_platform(:linux)
    older = NotifyRust::Version.__send__(:new, 1, 2)
    newer = Class.new(NotifyRust::Version).__send__(:new, 1, 3)
    newest = Class.new(NotifyRust::Version).__send__(:new, 1, 4)

    assert_same newer, newer.max(older)
    assert_same older, newer.min(older)
    assert_same newer, older.max(newer)
    assert_same newest, newer.max(newest)
    assert_same newer, newest.min(newer)
  end

  def test_a_spec_version_refuses_another_class_for_max_and_min
    skip_unless_platform(:linux)
    version = NotifyRust::Version.__send__(:new, 1, 2)

    error = assert_raises(TypeError) { version.max("1.3") }
    assert_equal "wrong argument type String (expected Ferro::NotifyRust::Version)", error.message
    assert_raises(TypeError) { version.min(nil) }
  end

  # miniver's Version implements FromStr (src/miniver.rs:17-29), which Rust
  # code outside notify-rust reaches by inference from SPEC_VERSION's type.
  # It reads the first two parts of a text split at dots, and ignores the
  # rest.
  def test_a_spec_version_parses_text_as_notify_rust_does
    skip_unless_platform(:linux)
    version = NotifyRust::Version
    parsed = %w[1.3 1.2.3 0.9 10.0].to_h { |text| [text, version.from_str(text).then { |v| [v.major, v.minor] }] }
    made = version.from_str("1.3")

    assert_equal({ "1.3" => [1, 3], "1.2.3" => [1, 2], "0.9" => [0, 9], "10.0" => [10, 0] }, parsed)
    assert_equal version, made.class
    assert_equal version.__send__(:new, 1, 3), made
    assert_predicate made, :frozen?
    assert Ractor.shareable?(made)
  end

  def test_a_spec_version_refuses_text_without_a_minor_part_as_spec_version
    skip_unless_platform(:linux)

    assert_equal [
      [NotifyRust::Error::SpecVersion, "x", 'Error { kind: SpecVersion("x") }'],
      [NotifyRust::Error::SpecVersion, "1", 'Error { kind: SpecVersion("1") }'],
      [NotifyRust::Error::SpecVersion, "", 'Error { kind: SpecVersion("") }'],
    ], refusals(%w[x 1], "")
  end

  def test_a_spec_version_refuses_a_part_that_is_not_an_integer_as_parse
    skip_unless_platform(:linux)
    texts = ["x.1", "1.y", "1.", "-1.0", "1.99999999999999999999"]

    refused = refusals(texts)

    assert_equal [NotifyRust::Error::Parse], refused.map(&:first).uniq
    assert_equal texts.size, refused.size
    assert(refused.all? { |(_, message, _)| message.start_with?("Parsing Error: ") })
    assert_equal %w[InvalidDigit InvalidDigit Empty InvalidDigit PosOverflow],
      refused.map { |(_, _, debug)| debug[/kind: (\w+) \}/, 1] }
    assert_equal "Error { kind: Parse(ParseIntError { kind: InvalidDigit }) }", refused.first.last
  end

  # u64's FromStr, which notify-rust reads each part with
  # (src/miniver.rs:23-24), accepts a leading plus and refuses a minus.
  def test_a_spec_version_accepts_a_plus_sign_and_refuses_a_minus_sign
    skip_unless_platform(:linux)
    parsed = %w[+1.2 1.+2].map { |text| NotifyRust::Version.from_str(text).then { |v| [v.major, v.minor] } }

    assert_equal [[1, 2], [1, 2]], parsed
    assert_equal [NotifyRust::Error::Parse] * 2, refusals(%w[-1.2 1.-2]).map(&:first)
  end

  def test_a_spec_version_parses_only_a_string_or_an_object_that_converts_to_one
    skip_unless_platform(:linux)
    text = Object.new
    def text.to_str = "1.4"
    parsed = NotifyRust::Version.from_str(text)

    assert_equal [1, 4], [parsed.major, parsed.minor]
    assert_raises(TypeError) { NotifyRust::Version.from_str(1.3) }
    assert_raises(TypeError) { NotifyRust::Version.from_str(nil) }
  end

  # notify-rust's from_str reads no D-Bus: Rust code reaches the impl by
  # inferring the type from a closure over SPEC_VERSION that it never
  # calls, and SPEC_VERSION's first read asks the notification server.
  # The child has a bus of this test's own, which counts the connections
  # that reach it and closes each, so a read of SPEC_VERSION shows as one
  # and the process falls back to 1.1.
  def test_a_spec_version_parse_reads_no_bus
    skip_unless_platform(:linux)
    Dir.mktmpdir do |directory|
      bus = File.join(directory, "bus")
      connections = connections_to(bus) do
        in_child(<<~RUBY, "DBUS_SESSION_BUS_ADDRESS" => "unix:path=#{bus}")
          Ferro::NotifyRust::Version.from_str("1.3").then { |version| [version.major, version.minor] }
        RUBY
      end

      assert_equal 0, connections
    end
  end

  # miniver's Debug text is built from a Version that notify-rust's from_str
  # makes, which reads no D-Bus, and not from a copy of SPEC_VERSION, whose
  # first read asks the notification server. The child's bus counts the
  # connections that reach it, as in the test above.
  def test_a_spec_version_debug_reads_no_bus
    skip_unless_platform(:linux)
    Dir.mktmpdir do |directory|
      bus = File.join(directory, "bus")
      debug = nil
      connections = connections_to(bus) do
        (debug,) = in_child(<<~RUBY, "DBUS_SESSION_BUS_ADDRESS" => "unix:path=#{bus}")
          Ferro::NotifyRust::Version.from_str("1.3").debug
        RUBY
      end

      assert_equal "Version { major: 1, minor: 3 }", debug
      assert_equal 0, connections
    end
  end

  # Makes a bus at +path+ for the block, and answers how many connections
  # reached it.
  private def connections_to(path)
    server = UNIXServer.new(path)
    count = 0
    counter = Thread.new do
      loop do
        connection = server.accept
        count += 1
        connection.close
      end
    rescue IOError
      nil
    end
    yield
    count
  ensure
    server&.close
    counter&.join
  end

  # What Version.from_str raises for each text: the class, message, and
  # Debug text.
  private def refusals(texts, *more)
    (texts + more).map do |text|
      NotifyRust::Version.from_str(text)
      raise "no error for #{text.inspect}"
    rescue NotifyRust::Error => error
      [error.class, error.message, error.debug]
    end
  end

  # notify-rust derives Debug for its DbusStack and miniver's Version
  # (src/xdg/mod.rs:402, src/miniver.rs:4). Without a server
  # SPEC_VERSION, which a Version's text is built on, falls back to 1.1.
  def test_linux_values_debug_as_notify_rust_derives
    skip_unless_platform(:linux)
    (debug,) = in_child(<<~RUBY, "DBUS_SESSION_BUS_ADDRESS" => "unix:path=/nonexistent/bus")
      notify = Ferro::NotifyRust
      [notify::DbusStack::Zbus.debug, notify::DbusStack::Dbus.debug, notify::Version.__send__(:new, 3, 14).debug,
        notify::SPEC_VERSION.debug, notify::DbusStack::Zbus.inspect]
    RUBY

    assert_equal ["Zbus", "Dbus", "Version { major: 3, minor: 14 }", "Version { major: 1, minor: 1 }"], debug.first(4)
    assert_match(/\A#<Ferro::NotifyRust::DbusStack:0x\h+ @name=:Zbus>\z/, debug.last)
  end

  private def assert_a_copy_is_the_value(value)
    assert_same value, value.dup
    assert_same value, value.clone
    assert_same value, value.clone(freeze: true)
    assert_same value, value.clone(freeze: nil)
    error = assert_raises(ArgumentError) { value.clone(freeze: false) }
    assert_equal "can't unfreeze #{value.class}", error.message
  end
end
