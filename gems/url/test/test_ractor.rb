# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# url's types are Send and Sync and the extension keeps no Ruby value in a
# static, so the extension is marked Ractor-safe, and a frozen Url and
# url's values may cross Ractors (gems/url/docs/contributors/design.md,
# "Ractors"). Without rb_ext_ractor_safe, every native call from a
# non-main Ractor raises Ractor::UnsafeError.
#
# On Windows the script runs in a child process, because of the Ruby 4.0
# barrier bug that gems/arboard/docs/contributors/design.md describes ("Ruby
# 4.0's Ractor barrier on Windows"). Elsewhere it runs in this process.
class TestRactor < Minitest::Test
  include UrlSuite

  private def run_script(script)
    return in_child(script) if Gem.win_platform?

    experimental = Warning[:experimental]
    Warning[:experimental] = false
    # A fresh binding each time, so one script's locals are not another's
    # outer variables, which a Ractor's block may not touch.
    JSON.parse(JSON.generate(eval(script, Object.new.instance_eval { binding })))
  ensure
    Warning[:experimental] = experimental unless Gem.win_platform?
  end

  def test_another_ractor_parses_and_changes_urls
    result = run_script(<<~RUBY)
      Ractor.new do
        url = Ferro::Url::Url.parse("https://Bücher.example/a")
        url.query_pairs_mut.append_pair("q", "1")
        [url.as_str, url.host.to_s, url[Ferro::Url::Position::BeforePath..]]
      end.value
    RUBY

    assert_equal ["https://xn--bcher-kva.example/a?q=1", "xn--bcher-kva.example", "/a?q=1"], result
  end

  # Ruby 4.0 copies an unshareable object for another Ractor with clone,
  # which runs initialize_copy; Ruby 4.1 copies a typed data object only
  # through its Marshal hooks (gems/url/docs/contributors/design.md,
  # "Ractors"). Rust's Url and Parse are Clone and Copy, and Send, so a Rust
  # caller hands a copy to another thread, and the other Ractor gets one
  # here, which changes apart from the original.
  def test_a_url_that_is_not_frozen_arrives_in_another_ractor_as_its_own_copy
    result = run_script(<<~RUBY)
      url = Ferro::Url::Url.parse("https://example.com/a?q=1")
      changed = Ractor.new(url) do |copy|
        copy.set_path("/b")
        copy.query_pairs_mut.append_pair("r", "2")
        [copy.as_str, copy.frozen?]
      end.value
      [changed, url.as_str, url.frozen?]
    RUBY

    assert_equal [["https://example.com/b?q=1&r=2", false], "https://example.com/a?q=1", false], result
  end

  # None of url's PathSegmentsMut and UrlQuery and form_urlencoded's
  # Serializer is Clone, and the Serializer is not Send either, so no copy of one exists to send:
  # Ruby 4.0's clone raises the TypeError of initialize_copy, and Ruby 4.1
  # refuses the native value each holds for the purpose, as the translation
  # table's Ractor row has it (gems/url/docs/contributors/design.md,
  # "Builders that borrow a Url").
  def test_a_path_segments_mut_and_a_serializer_are_refused_to_another_ractor
    result = run_script(<<~RUBY)
      url = Ferro::Url::Url.parse("https://example.com/a")
      query = Ferro::Url::UrlQuery.__send__(:new, url)
      [url.path_segments_mut, query, url.query_pairs_mut, Ferro::Url::FormUrlencoded::Serializer.new(+"")].map do |value|
        Ractor.new(value) { |copy| copy.class.name }.value
      rescue Ractor::Error, TypeError => e
        [e.class.name, e.message]
      end
    RUBY

    if RUBY_VERSION >= "4.1"
      result.each do |name, message|
        assert_equal "Ractor::Error", name
        assert_match(/\Acan not copy (a )?Ferro::Url::/, message)
      end
    else
      assert_equal [
        ["TypeError", "can't copy Ferro::Url::PathSegmentsMut: url's PathSegmentsMut is not Clone"],
        ["TypeError", "can't copy Ferro::Url::UrlQuery: url's UrlQuery is not Clone"],
        ["TypeError", "can't copy Ferro::Url::FormUrlencoded::Serializer: form_urlencoded's Serializer is not Clone"],
        ["TypeError", "can't copy Ferro::Url::FormUrlencoded::Serializer: form_urlencoded's Serializer is not Clone"],
], result
    end
  end

  # A Parse is an Enumerator, which Ruby 4.0 cannot copy to another Ractor.
  # Ruby 4.1 copies it through its Marshal hooks, where it stands, as Rust
  # copies a Copy iterator, and the copy moves apart from the original.
  def test_a_parse_arrives_in_another_ractor_as_a_copy_on_ruby_4_1
    result = run_script(<<~RUBY)
      fresh = Ferro::Url::FormUrlencoded.parse("a=1&b=2")
      started = Ferro::Url::FormUrlencoded.parse("a=1&b=2")
      started.next
      [fresh, started].map do |pairs|
        [Ractor.new(pairs) { |copy| [copy.class.name, copy.to_a, copy.next] }.value, pairs.next]
      rescue Ractor::Error, TypeError => e
        [e.class.name, e.message]
      end
    RUBY

    if RUBY_VERSION >= "4.1"
      assert_equal [
        [["Ferro::Url::FormUrlencoded::Parse", [%w[a 1], %w[b 2]], %w[a 1]], %w[a 1]],
        [["Ferro::Url::FormUrlencoded::Parse", [%w[b 2]], %w[b 2]], %w[b 2]],
], result
    else
      refusal = ["Ractor::Error", "can not copy Ferro::Url::FormUrlencoded::Parse object."]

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
        Ractor.new(Ferro::Url::FormUrlencoded.byte_serialize("a")) { |copy| copy.to_a }.value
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
        owned = Ferro::Url::FormUrlencoded.parse("a=1").into_owned
        Ractor.new(owned) { |copy| copy.to_a }.value
      rescue Ractor::Error, TypeError => e
        e.class.name
      end
    RUBY

    assert_equal((RUBY_VERSION >= "4.1") ? "Ractor::Error" : "TypeError", result)
  end

  # Ruby 4.1 copies the native values inside through _dump_data on the
  # original and _load_data on an object it allocates. Ruby 4.0 never calls
  # them for a Ractor, so they are driven here as Ruby 4.1 drives them, on
  # every Ruby.
  def test_the_ractor_copy_hooks_copy_a_native_url_and_a_native_parse
    native = Ferro::Url.const_get(:Native)
    url = Ferro::Url::Url.parse("https://example.com/a?q=1")
    snapshot = url.__send__(:native).__send__(:_dump_data)
    copy = Class.instance_method(:allocate).bind_call(native::Url)
    copy.__send__(:_load_data, snapshot)

    assert Ractor.shareable?(snapshot)
    assert_equal "https://example.com/a?q=1", native.url_as_str(copy)
    native.url_set_path(copy, "/b")
    assert_equal "https://example.com/b?q=1", native.url_as_str(copy)
    assert_equal "https://example.com/a?q=1", url.as_str

    pairs = native.form_parse("a=1&b=2")
    native.parse_next(pairs)
    snapshot = pairs.__send__(:_dump_data)
    moved = Class.instance_method(:allocate).bind_call(native::Parse)
    moved.__send__(:_load_data, snapshot)

    assert_equal ["b", "2"], native.parse_next(moved)
    assert_nil native.parse_next(moved)
    assert_equal ["b", "2"], native.parse_next(pairs)
  end

  def test_the_ractor_copy_hooks_refuse_a_frozen_copy_and_a_snapshot_of_another_class
    native = Ferro::Url.const_get(:Native)
    url = Ferro::Url::Url.parse("https://example.com/")
    snapshot = url.__send__(:native).__send__(:_dump_data)
    parse = native.form_parse("a=1")

    frozen = Class.instance_method(:allocate).bind_call(native::Url).freeze
    assert_raises(FrozenError) { frozen.__send__(:_load_data, snapshot) }
    error = assert_raises(TypeError) { parse.__send__(:_load_data, snapshot) }
    assert_equal "a snapshot of Ferro::Url::Native::Url cannot load into Ferro::Url::Native::Parse", error.message
  end

  # Ruby 4.0 copies the native value inside a Url for another Ractor with
  # clone, which runs initialize_copy on the object it allocates. So does
  # every dup and clone on any Ruby, and the test drives it so, since only
  # Ruby 4.0 sends the native values across Ractors this way.
  def test_cloning_a_native_url_and_a_native_parse_copies_the_value_they_hold
    native = Ferro::Url.const_get(:Native)
    url = Ferro::Url::Url.parse("https://example.com/a?q=1")
    copy = url.__send__(:native).clone
    native.url_set_path(copy, "/b")

    assert_equal "https://example.com/b?q=1", native.url_as_str(copy)
    assert_equal "https://example.com/a?q=1", url.as_str

    pairs = native.form_parse("a=1&b=2")
    native.parse_next(pairs)
    moved = pairs.dup

    assert_equal ["b", "2"], native.parse_next(moved)
    assert_nil native.parse_next(moved)
    assert_equal ["b", "2"], native.parse_next(pairs)
  end

  # An original of the other native class is refused by the method's own
  # argument type; one of a subclass, which has the same Rust type, by the
  # class check, in the words of Ruby's own initialize_copy.
  def test_initialize_copy_refuses_a_frozen_copy_and_an_original_of_another_class
    native = Ferro::Url.const_get(:Native)
    url = Ferro::Url::Url.parse("https://example.com/").__send__(:native)
    parse = native.form_parse("a=1")

    assert_raises(FrozenError) { url.dup.freeze.__send__(:initialize_copy, url) }
    assert_raises(TypeError) { url.dup.__send__(:initialize_copy, parse) }
    error = assert_raises(TypeError) { Class.new(native::Url).allocate.__send__(:initialize_copy, url) }
    assert_equal "initialize_copy should take same class object", error.message
    assert_equal "https://example.com/", native.url_as_str(url)
  end

  # The hooks are Marshal's too, and Marshal refuses a Url in the words it
  # used before they existed: url has no format for it.
  def test_marshal_still_refuses_a_url_and_a_parse
    error = assert_raises(TypeError) { Marshal.dump(Ferro::Url::Url.parse("https://example.com/")) }
    assert_equal "no _dump_data is defined for class Ferro::Url::Native::Url", error.message
    error = assert_raises(TypeError) { Marshal.dump(Ferro::Url::FormUrlencoded.parse("a=1")) }
    assert_equal "no _dump_data is defined for class Ferro::Url::Native::Parse", error.message
    assert_raises(TypeError) { Ferro::Url.const_get(:Native)::Snapshot.allocate }
  end

  def test_a_frozen_url_and_urls_values_are_shareable
    result = run_script(<<~RUBY)
      url = Ferro::Url::Url.parse("https://example.com:8443/a")
      values = Ractor.make_shareable([url, url.origin, url.host, Ferro::Url::Position::AfterPath,
        Ferro::Url::SyntaxViolation::Backslash])
      Ractor.new(values) do |shared, origin, host, position, violation|
        [shared.join("b").as_str, origin.ascii_serialization, host.to_s, shared[...position], violation.to_s,
          shared.frozen?]
      end.value
    RUBY

    assert_equal [
      "https://example.com:8443/b",
      "https://example.com:8443",
      "example.com",
      "https://example.com:8443/a",
      "backslash",
      true,
], result
  end
end
