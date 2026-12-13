# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "socket"

# The spec version and the D-Bus stack are Linux's, so the file runs there and
# nowhere else.
return unless NotifySuite::PLATFORM == :linux

# notify-rust's Linux values: miniver's Version and the D-Bus stack, which the
# Ruby gem defines on Linux alone.
class TestLinuxValues < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  # miniver's Version derives Eq beside a PartialEq it writes by hand
  # (src/miniver.rs:4, :39-43), and no Hash.
  def test_a_spec_version_compares_by_value_and_keeps_rubys_eql_and_hash
    first = NotifyRust::Version.__send__(:new, 1, 2)
    second = NotifyRust::Version.__send__(:new, 1, 2)

    assert_equal first, second
    refute first.eql?(second)
    refute_equal first.hash, second.hash
    assert first.eql?(first)
  end

  # Ports notify-rust 4.19.0's miniver tests (src/miniver.rs:47-56): a
  # Version orders by major, then minor. Rust code outside notify-rust
  # cannot name the type, so Ruby code cannot make one either.
  def test_a_spec_version_orders_by_major_then_minor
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
    version = -> (major, minor) { NotifyRust::Version.__send__(:new, major, minor) }
    older = version[1, 2]
    newer = version[1, 3]

    assert_same newer, older.max(newer)
    assert_same newer, newer.max(older)
    assert_same older, older.min(newer)
    assert_same older, newer.min(older)
  end

  def test_a_spec_version_answers_max_to_the_argument_and_min_to_the_receiver_on_a_tie
    first = NotifyRust::Version.__send__(:new, 1, 2)
    second = NotifyRust::Version.__send__(:new, 1, 2)

    assert_equal first, second
    refute_same first, second
    assert_same second, first.max(second)
    assert_same first, first.min(second)
    assert_same first, [first, second].max
  end

  def test_a_spec_version_answers_max_and_min_for_a_version_of_any_class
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
    assert_equal [
      [NotifyRust::Error::SpecVersion, "x", 'Error { kind: SpecVersion("x") }'],
      [NotifyRust::Error::SpecVersion, "1", 'Error { kind: SpecVersion("1") }'],
      [NotifyRust::Error::SpecVersion, "", 'Error { kind: SpecVersion("") }'],
    ], refusals(%w[x 1], "")
  end

  def test_a_spec_version_refuses_a_part_that_is_not_an_integer_as_parse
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
    parsed = %w[+1.2 1.+2].map { |text| NotifyRust::Version.from_str(text).then { |v| [v.major, v.minor] } }

    assert_equal [[1, 2], [1, 2]], parsed
    assert_equal [NotifyRust::Error::Parse] * 2, refusals(%w[-1.2 1.-2]).map(&:first)
  end

  def test_a_spec_version_parses_only_a_string_or_an_object_that_converts_to_one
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
    (debug,) = in_child(<<~RUBY, "DBUS_SESSION_BUS_ADDRESS" => "unix:path=/nonexistent/bus")
      notify = Ferro::NotifyRust
      [notify::DbusStack::Zbus.debug, notify::DbusStack::Dbus.debug, notify::Version.__send__(:new, 3, 14).debug,
        notify::SPEC_VERSION.debug, notify::DbusStack::Zbus.inspect]
    RUBY

    assert_equal ["Zbus", "Dbus", "Version { major: 3, minor: 14 }", "Version { major: 1, minor: 1 }"], debug.first(4)
    assert_match(/\A#<Ferro::NotifyRust::DbusStack:0x\h+ @name=:Zbus>\z/, debug.last)
  end
end
