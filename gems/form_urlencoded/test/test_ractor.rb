# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "json"

# form_urlencoded's iterators are Send and Sync and the extension keeps no
# Ruby value in a static, so the extension is marked Ractor-safe
# (gems/form_urlencoded/docs/contributors/design.md, "Ractors"). Without
# rb_ext_ractor_safe, every native call from a non-main Ractor raises
# Ractor::UnsafeError.
#
# On Windows the script runs in a child process, because of the Ruby 4.0
# barrier bug that docs/contributors/design/translation.md describes ("Ruby
# 4.0's Ractor barrier on Windows"). Elsewhere it runs in this process.
class TestRactor < Minitest::Test
  include FormUrlencodedSuite

  private def run_script(script)
    return run_in_child(script) if Gem.win_platform?

    experimental = Warning[:experimental]
    Warning[:experimental] = false
    # A fresh binding each time, so one script's locals are not another's
    # outer variables, which a Ractor's block may not touch.
    JSON.parse(JSON.generate(eval(script, Object.new.instance_eval { binding })))
  ensure
    Warning[:experimental] = experimental unless Gem.win_platform?
  end

  private def run_in_child(script)
    output, errors, status = in_child(<<~RUBY)
      require "ferro/form_urlencoded"
      require "json"
      Warning[:experimental] = false
      value = eval(#{script.dump}, TOPLEVEL_BINDING)
      $stdout.binmode.write(JSON.generate(value))
    RUBY
    raise "the child Ruby failed: #{errors}" unless status.success?

    JSON.parse(output)
  end

  def test_another_ractor_parses_and_serializes
    result = run_script(<<~RUBY)
      Ractor.new do
        [Ferro::FormUrlencoded.parse("a=1").to_a, Ferro::FormUrlencoded::Serializer.new(+"").append_pair("q", "1").finish]
      end.value
    RUBY

    assert_equal [[["a", "1"]], "q=1"], result
  end

  # form_urlencoded's Serializer is neither Clone nor Send, so no copy of one
  # exists to send: Ruby 4.0's clone raises the TypeError of initialize_copy,
  # and Ruby 4.1 refuses the native value each holds for the purpose.
  def test_a_serializer_is_refused_to_another_ractor
    result = run_script(<<~RUBY)
      begin
        Ractor.new(Ferro::FormUrlencoded::Serializer.new(+"")) { |copy| copy.class.name }.value
      rescue Ractor::Error, TypeError => e
        e.class.name
      end
    RUBY

    assert_equal((RUBY_VERSION >= "4.1") ? "Ractor::Error" : "TypeError", result)
  end

  # A Parse is an Enumerator, which Ruby 4.0 cannot copy to another Ractor.
  # Ruby 4.1 copies it through its Marshal hooks, where it stands, as Rust
  # copies a Copy iterator, and the copy moves apart from the original.
  def test_a_parse_arrives_in_another_ractor_as_a_copy_on_ruby_4_1
    result = run_script(<<~RUBY)
      fresh = Ferro::FormUrlencoded.parse("a=1&b=2")
      started = Ferro::FormUrlencoded.parse("a=1&b=2")
      started.next
      [fresh, started].map do |pairs|
        [Ractor.new(pairs) { |copy| [copy.class.name, copy.to_a, copy.next] }.value, pairs.next]
      rescue Ractor::Error, TypeError => e
        [e.class.name, e.message]
      end
    RUBY

    if RUBY_VERSION >= "4.1"
      assert_equal [
        [["Ferro::FormUrlencoded::Parse", [%w[a 1], %w[b 2]], %w[a 1]], %w[a 1]],
        [["Ferro::FormUrlencoded::Parse", [%w[b 2]], %w[b 2]], %w[b 2]],
], result
    else
      refusal = ["Ractor::Error", "can not copy Ferro::FormUrlencoded::Parse object."]

      assert_equal [refusal, refusal], result
    end
  end

  # ByteSerialize is neither Copy nor Clone, so no copy of it exists to
  # send: Ruby 4.0's clone raises the TypeError of its initialize_copy, and
  # Ruby 4.1 finds no hook to copy it with, as the translation table's
  # Ractor row has it.
  def test_a_byte_serialize_is_refused_to_another_ractor
    result = run_script(<<~RUBY)
      begin
        Ractor.new(Ferro::FormUrlencoded.byte_serialize("a")) { |copy| copy.to_a }.value
      rescue Ractor::Error, TypeError => e
        e.class.name
      end
    RUBY

    assert_equal((RUBY_VERSION >= "4.1") ? "Ractor::Error" : "TypeError", result)
  end

  # ParseIntoOwned is not Clone either (src/lib.rs:102-104), so it is refused as
  # ByteSerialize is, though the Parse it comes from is copied on Ruby 4.1.
  def test_a_parse_into_owned_is_refused_to_another_ractor
    result = run_script(<<~RUBY)
      begin
        owned = Ferro::FormUrlencoded.parse("a=1").into_owned
        Ractor.new(owned) { |copy| copy.to_a }.value
      rescue Ractor::Error, TypeError => e
        e.class.name
      end
    RUBY

    assert_equal((RUBY_VERSION >= "4.1") ? "Ractor::Error" : "TypeError", result)
  end

  # Freezing shares only what is Sync, and no frozen one of these is.
  def test_a_frozen_iterator_or_serializer_is_not_shareable
    [
      "Ferro::FormUrlencoded.byte_serialize('a')",
      "Ferro::FormUrlencoded.parse('a=1').into_owned",
      "Ferro::FormUrlencoded::Serializer.new(+'')",
    ].each do |source|
      value = eval(source, binding, __FILE__, __LINE__)

      assert_raises(Ractor::Error, source) { Ractor.make_shareable(value.freeze) }
    end
  end

  # Ruby 4.1 copies the native Parse through _dump_data on the original and
  # _load_data on an object it allocates, and Ruby 4.0 through clone, which
  # runs initialize_copy. Both are driven here on every Ruby.
  def test_the_ractor_copy_hooks_copy_a_native_parse
    native = Ferro::FormUrlencoded.const_get(:Native)
    pairs = native.form_parse("a=1&b=2")
    native.parse_next(pairs)
    snapshot = pairs.__send__(:_dump_data)
    moved = Class.instance_method(:allocate).bind_call(native::Parse)
    moved.__send__(:_load_data, snapshot)

    assert Ractor.shareable?(snapshot)
    assert_equal [1, ["b", "2"]], native.parse_next(moved)
    assert_nil native.parse_next(moved)
    cloned = pairs.dup

    assert_equal [1, ["b", "2"]], native.parse_next(cloned)
    assert_equal [1, ["b", "2"]], native.parse_next(pairs)
  end

  def test_the_ractor_copy_hooks_refuse_a_frozen_copy_and_another_class
    native = Ferro::FormUrlencoded.const_get(:Native)
    parse = native.form_parse("a=1")
    snapshot = parse.__send__(:_dump_data)
    frozen = Class.instance_method(:allocate).bind_call(native::Parse).freeze
    subclass = Class.new(native::Parse)

    assert_raises(FrozenError) { frozen.__send__(:_load_data, snapshot) }
    assert_raises(FrozenError) { frozen.__send__(:initialize_copy, parse) }
    error = assert_raises(TypeError) { subclass.allocate.__send__(:_load_data, snapshot) }

    assert_equal "a snapshot of Ferro::FormUrlencoded::Native::Parse cannot load into #{subclass}", error.message
    error = assert_raises(TypeError) { subclass.allocate.__send__(:initialize_copy, parse) }

    assert_equal "initialize_copy should take same class object", error.message
  end

  # The hooks are Marshal's too, and Marshal refuses a Parse in the words it
  # used before they existed: form_urlencoded has no format for it.
  def test_marshal_refuses_a_parse_and_nothing_loads_a_snapshot
    error = assert_raises(TypeError) { Marshal.dump(Ferro::FormUrlencoded.parse("a=1")) }

    assert_equal "no _dump_data is defined for class Ferro::FormUrlencoded::Native::Parse", error.message
    assert_raises(TypeError) { Ferro::FormUrlencoded.const_get(:Native)::Snapshot.allocate }
  end
end
