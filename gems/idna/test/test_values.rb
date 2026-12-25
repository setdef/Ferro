# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# What the binding adds around idna's functions: deny lists, enum values,
# the Result-in-a-tuple pairs, callbacks, sinks, Debug texts, and the
# refusals of inputs idna panics on.
class TestValues < Minitest::Test
  include IdnaSuite

  URL = Uts46::AsciiDenyList::URL

  def test_the_crate_functions_follow_the_whatwg_url_standard
    assert_equal "xn--bcher-kva.example", Idna.domain_to_ascii_cow("Bücher.example", URL)
    assert_equal "xn--bcher-kva.example", Idna.domain_to_ascii_from_cow("Bücher.example", URL)
    assert_equal "a_b.example", Idna.domain_to_ascii("a_b.example")
    assert_raises(Idna::Errors) { Idna.domain_to_ascii_cow("a<b.example", URL) }
    assert_equal "a<b.example", Idna.domain_to_ascii_cow("a<b.example", Uts46::AsciiDenyList::EMPTY)
    assert_raises(Idna::Errors) { Idna.domain_to_ascii_strict("a_b.example") }
  end

  def test_bytes_that_are_not_utf8_are_idnas_error
    assert_raises(Idna::Errors) { Idna.domain_to_ascii_cow("\xFF.example".b, URL) }
    assert_equal "example.com", Idna.domain_to_ascii_cow("EXAMPLE.com".b, URL)
    assert_raises(TypeError) { Idna.domain_to_ascii_cow(:example, URL) }
    assert_raises(TypeError) { Idna.domain_to_ascii_cow("example", :URL) }
  end

  def test_a_unicode_result_comes_with_unraised_errors
    text, errors = Idna.domain_to_unicode("xn--a.example")

    assert_equal "�.example", text
    assert_instance_of Idna::Errors, errors
    assert_equal "Errors", errors.message
    assert_equal ["bücher.example", nil], Idna.domain_to_unicode("xn--bcher-kva.example")
  end

  def test_the_root_deny_list_is_the_uts46_one
    assert_same Uts46::AsciiDenyList, Idna::AsciiDenyList
  end

  def test_deny_lists_compare_by_what_they_deny
    list = Uts46::AsciiDenyList

    assert_equal list::URL, list.new(true, "%#/:<>?@[\\]^|")
    assert_equal list::EMPTY, list.new(false, "")
    assert_equal list::STD3, list.new(true, (33..126).map(&:chr).grep(/[^a-zA-Z0-9.-]/).join)
    refute_equal list::URL, list::EMPTY
    refute_equal list::URL, "URL"
    assert_predicate list::URL, :frozen?
    assert_raises(NoMethodError) { list.allocate.__send__(:initialize, nil).native }
  end

  def test_a_custom_deny_list_reaches_idna
    underscore = Uts46::AsciiDenyList.new(false, "_")

    assert_raises(Idna::Errors) { Idna.domain_to_ascii_cow("a_b.example", underscore) }
    assert_equal "a-b.example", Idna.domain_to_ascii_cow("a-b.example", underscore)
    glyphless = Uts46::AsciiDenyList.new(true, "")

    assert_raises(Idna::Errors) { Idna.domain_to_ascii_cow("a b.example", glyphless) }
  end

  def test_what_idna_would_panic_on_raises_argument_error_with_its_message
    {
      "é" => "ASCII deny list must be ASCII.",
      "." => "ASCII deny list must not contain the dot.",
      "-" => "ASCII deny list must not contain the hyphen.",
      "7" => "ASCII deny list must not contain digits.",
      "q" => "ASCII deny list must not contain letters.",
      "Q" => "ASCII deny list must not contain letters.",
      "_a." => "ASCII deny list must not contain letters.",
    }.each do |list, message|
      error = assert_raises(ArgumentError, list) { Uts46::AsciiDenyList.new(false, list) }
      assert_equal message, error.message
    end
  end

  def test_enum_values_are_frozen_constants
    assert_predicate Uts46::Hyphens::Allow, :frozen?
    assert_raises(NoMethodError) { Uts46::Hyphens.new(:Allow) }
    refute_equal Uts46::Hyphens::Allow, Uts46::Hyphens::Check
  end

  # A Rust caller reads a fieldless enum's integer value with `as`, which
  # counts the variants from 0 in the order idna declares them; `to_i` is
  # Ruby's name for it (docs/contributors/design/translation.md, the
  # fieldless enum row). The Rust tests in ext/ferro_idna_core/src pin
  # each number against idna's own `as`.
  def test_each_enum_value_has_idnas_integer_value
    {
      Uts46::Hyphens::Allow => 0,
      Uts46::Hyphens::CheckFirstLast => 1,
      Uts46::Hyphens::Check => 2,
      Uts46::DnsLength::Ignore => 0,
      Uts46::DnsLength::VerifyAllowRootDot => 1,
      Uts46::DnsLength::Verify => 2,
      Uts46::ErrorPolicy::FailFast => 0,
      Uts46::ErrorPolicy::MarkErrors => 1,
      Uts46::ProcessingSuccess::Passthrough => 0,
      Uts46::ProcessingSuccess::WroteToSink => 1,
      Uts46::ProcessingError::ValidityError.new => 0,
      Uts46::ProcessingError::SinkError.new => 1,
    }.each do |value, integer|
      assert_equal integer, value.to_i, value.inspect
    end
  end

  def test_a_processing_error_raised_by_process_has_its_integer_value
    error = assert_raises(Uts46::ProcessingError::ValidityError) do
      Uts46::Uts46.new.process("xn--a.example", URL, Uts46::Hyphens::Allow, Uts46::ErrorPolicy::FailFast,
        -> (*) { true }, +"", nil)
    end

    assert_equal 0, error.to_i
    refute_respond_to Uts46::ProcessingError.new, :to_i
  end

  # idna derives Copy and PartialEq on these, so in Rust a copy equals
  # its original (docs/contributors/design/translation.md, the `Copy` row).
  def test_a_copy_of_a_copy_value_is_the_value
    [
      Uts46::Hyphens::Allow,
      Uts46::DnsLength::Verify,
      Uts46::ErrorPolicy::MarkErrors,
      Uts46::ProcessingSuccess::WroteToSink,
      URL,
      Uts46::AsciiDenyList.new(false, "_"),
    ].each do |value|
      assert_same value, value.dup
      assert_same value, value.clone
      assert_same value, value.clone(freeze: true)
      assert_same value, value.clone(freeze: nil)
      error = assert_raises(ArgumentError) { value.clone(freeze: false) }
      assert_equal "can't unfreeze #{value.class}", error.message
    end
  end

  # idna derives PartialEq on the four enums, by variant, and Ruby's == on
  # them is identity, so a Marshal copy loads as the constant itself
  # (docs/contributors/design/translation.md, the equality rows).
  def test_a_marshal_copy_of_an_enum_value_is_the_constant
    {
      Uts46::Hyphens => %i[Allow CheckFirstLast Check],
      Uts46::DnsLength => %i[Ignore VerifyAllowRootDot Verify],
      Uts46::ErrorPolicy => %i[FailFast MarkErrors],
      Uts46::ProcessingSuccess => %i[Passthrough WroteToSink],
    }.each do |enum, names|
      names.each do |name|
        value = enum.const_get(name)

        assert_same value, Marshal.load(Marshal.dump(value)), "#{enum}::#{name}"
      end
      error = assert_raises(ArgumentError) { enum._load("Nope") }
      assert_equal "no #{enum.name.split('::').last} variant Nope", error.message
    end
  end

  # idna derives Copy and Clone on the deprecated Config
  # (src/deprecated.rs:132), so a Rust copy is the value itself, as for the
  # enums above; a copy that Ruby makes would be unfrozen and no Ractor
  # could share it.
  def test_a_copy_of_a_config_is_the_config
    config = config_class.default.check_hyphens(true)

    assert_same config, config.dup
    assert_same config, config.clone
    assert_same config, config.clone(freeze: true)
    assert_same config, config.clone(freeze: nil)
    error = assert_raises(ArgumentError) { config.clone(freeze: false) }
    assert_equal "can't unfreeze #{config.class}", error.message
    assert_predicate config.dup, :frozen?
  end

  # idna derives PartialEq on ProcessingError, which compares variants;
  # Ruby's Exception#== would compare backtraces too
  # (docs/contributors/design/translation.md, the error-`PartialEq` row).
  def test_processing_errors_compare_by_variant
    raised = 2.times.map do
      Uts46::Uts46.new.process("xn--a.example", URL, Uts46::Hyphens::Allow, Uts46::ErrorPolicy::FailFast,
        -> (*) { true }, +"", nil)
    rescue Uts46::ProcessingError => e
      e
    end
    validity = Uts46::ProcessingError::ValidityError

    assert_instance_of validity, raised.first
    assert_equal raised.first, raised.last
    assert_equal validity.new, raised.first
    assert_equal validity.new("other"), validity.new
    assert_equal raised.first.dup, raised.first
    refute_equal Uts46::ProcessingError::SinkError.new, validity.new
    refute_equal validity.new, Uts46::ProcessingError.new
    refute_equal validity.new, "ValidityError"
  end

  def test_inspect_stays_rubys_and_names_the_class
    [
      Uts46::Hyphens::CheckFirstLast,
      Uts46::DnsLength::Verify,
      Uts46::ErrorPolicy::MarkErrors,
      Uts46::ProcessingSuccess::WroteToSink,
      Idna::Errors.new,
      Uts46::ProcessingError::ValidityError.new,
].each do |value|
      assert_match(/\A#<#{Regexp.escape(value.class.name)}[ :]/, value.inspect)
    end
  end

  # Each of these is the crate's Debug text, computed by Rust (the Rust
  # tests in ext/ferro_idna_core/src pin the same strings against idna).
  def test_debug_is_idnas_debug_text
    assert_equal "Errors", Idna::Errors.new.debug
    assert_equal "Errors", Idna::Errors.new("other").debug
    assert_equal "Passthrough", Uts46::ProcessingSuccess::Passthrough.debug
    assert_equal "WroteToSink", Uts46::ProcessingSuccess::WroteToSink.debug
    assert_equal "ValidityError", Uts46::ProcessingError::ValidityError.new.debug
    assert_equal "SinkError", Uts46::ProcessingError::SinkError.new("other").debug
  end

  def test_a_type_without_debug_in_idna_has_no_debug
    [
      Uts46::Hyphens::Allow,
      Uts46::DnsLength::Ignore,
      Uts46::ErrorPolicy::FailFast,
      Uts46::AsciiDenyList::URL,
      Uts46::Uts46.new,
      Uts46::ProcessingError.new,
].each do |value|
      refute_respond_to value, :debug
    end
  end

  def test_a_caught_panic_raises_the_gems_base_error_not_the_crates
    assert_operator Idna::Error, :<, StandardError
    refute_operator Idna::Errors, :<, Idna::Error
    refute_operator Idna::Error, :<, Idna::Errors
  end

  def test_each_option_reaches_idna
    uts46 = Uts46::Uts46.new
    ascii = -> (domain, hyphens, length) { uts46.to_ascii(domain, URL, hyphens, length) }

    assert_equal "ab--c.example", ascii.call("ab--c.example", Uts46::Hyphens::CheckFirstLast, Uts46::DnsLength::Ignore)
    assert_raises(Idna::Errors) { ascii.call("ab--c.example", Uts46::Hyphens::Check, Uts46::DnsLength::Ignore) }
    assert_raises(Idna::Errors) { ascii.call("a-.example", Uts46::Hyphens::CheckFirstLast, Uts46::DnsLength::Ignore) }
    assert_equal "a.example.", ascii.call("a.example.", Uts46::Hyphens::Allow, Uts46::DnsLength::VerifyAllowRootDot)
    assert_raises(Idna::Errors) { ascii.call("a.example.", Uts46::Hyphens::Allow, Uts46::DnsLength::Verify) }
    assert_raises(TypeError) { ascii.call("a.example", :Allow, Uts46::DnsLength::Verify) }
    assert_raises(TypeError) { ascii.call("a.example", Uts46::DnsLength::Verify, Uts46::Hyphens::Allow) }
  end

  def test_verify_dns_length
    assert Uts46.verify_dns_length("example.com.", true)
    refute Uts46.verify_dns_length("example.com.", false)
    refute Uts46.verify_dns_length("#{'a' * 64}.com", true)
    refute Uts46.verify_dns_length("a..com", true)
    assert Uts46.verify_dns_length("#{'a.' * 126}a", false)
    refute Uts46.verify_dns_length("#{'a.' * 127}a", false)
  end

  def test_the_user_interface_callback_decides_each_non_ascii_label
    calls = []
    text, errors = Uts46::Uts46.new.to_user_interface("xn--53h.xn--bcher-kva.example", URL,
      Uts46::Hyphens::Allow) do |label, tld, bidi|
      calls << [label, tld, bidi]
      label != ["☕"]
    end

    assert_equal "xn--53h.bücher.example", text
    assert_nil errors
    assert_equal [[["☕"], "example".chars, false], [%w[b ü c h e r], "example".chars, false]], calls
  end

  # idna's `&[char]` is an Array of one-character Strings wherever it
  # crosses (docs/contributors/design/translation.md, the char row): the
  # callback's label and TLD are what Punycode.decode answers and
  # Punycode.encode takes, in `process` as in `to_user_interface`.
  def test_a_char_slice_is_an_array_of_one_character_strings_in_every_callback
    labels = []
    Uts46::Uts46.new.process("xn--53h.xn--bcher-kva.example", URL, Uts46::Hyphens::Allow,
      Uts46::ErrorPolicy::FailFast, -> (label, tld, _bidi) { labels << [label, tld] }, +"", nil)

    assert_equal [[["☕"], "example".chars], [%w[b ü c h e r], "example".chars]], labels
    labels.flatten(1).each { |chars| assert_instance_of Array, chars }
    labels.each do |label, _tld|
      assert_equal Idna::Punycode.decode(Idna::Punycode.encode(label)), label
    end
  end

  def test_the_callback_may_be_any_callable_but_not_both
    uts46 = Uts46::Uts46.new
    always = -> (*) { true }

    assert_equal ["☕.example", nil], uts46.to_user_interface("xn--53h.example", URL, Uts46::Hyphens::Allow, always)
    assert_raises(ArgumentError) { uts46.to_user_interface("a", URL, Uts46::Hyphens::Allow, always) { true } }
    assert_raises(ArgumentError) { uts46.to_user_interface("a", URL, Uts46::Hyphens::Allow) }
    assert_raises(TypeError) { uts46.to_user_interface("a", URL, Uts46::Hyphens::Allow, 42) }
  end

  def test_an_exception_from_the_callback_stops_it_and_is_raised_after_idna
    calls = 0
    error = assert_raises(RuntimeError) do
      Uts46::Uts46.new.to_user_interface("☕.bücher.example", URL, Uts46::Hyphens::Allow) do
        calls += 1
        raise "boom"
      end
    end

    assert_equal "boom", error.message
    assert_equal 1, calls
  end

  def test_a_throw_from_the_callback_leaves_idna
    caught = catch(:done) do
      Uts46::Uts46.new.to_user_interface("☕.example", URL, Uts46::Hyphens::Allow) { throw :done, :thrown }
    end

    assert_equal :thrown, caught
  end

  def test_process_fills_both_sinks
    display = +"display: "
    lookup = +"lookup: "
    outcome = Uts46::Uts46.new.process("Bücher.example", URL, Uts46::Hyphens::Allow,
      Uts46::ErrorPolicy::MarkErrors, -> (*) { true }, display, lookup)

    assert_same Uts46::ProcessingSuccess::WroteToSink, outcome
    assert_equal "display: bücher.example", display
    assert_equal "lookup: xn--bcher-kva.example", lookup
  end

  def test_process_passes_ascii_through_and_takes_no_ascii_sink
    sink = +""

    assert_same Uts46::ProcessingSuccess::Passthrough,
      Uts46::Uts46.new.process("example.com", URL, Uts46::Hyphens::Allow, Uts46::ErrorPolicy::FailFast,
        -> (*) { false }, sink, nil)
    assert_empty sink
  end

  def test_process_raises_a_validity_error_with_marked_output
    sink = +""
    error = assert_raises(Uts46::ProcessingError::ValidityError) do
      Uts46::Uts46.new.process("xn--a.example", URL, Uts46::Hyphens::Allow, Uts46::ErrorPolicy::MarkErrors,
        -> (*) { true }, sink, nil)
    end

    assert_equal "ValidityError", error.message
    assert_kind_of Uts46::ProcessingError, error
    assert_equal "�.example", sink

    fail_fast = +""
    assert_raises(Uts46::ProcessingError::ValidityError) do
      Uts46::Uts46.new.process("xn--a.example", URL, Uts46::Hyphens::Allow, Uts46::ErrorPolicy::FailFast,
        -> (*) { true }, fail_fast, nil)
    end
    assert_empty fail_fast
  end

  # An object that answers write stands for idna's `W: fmt::Write`, as one
  # that answers write stands for time's `io::Write`; each call gives it the
  # piece idna is writing, while idna works
  # (gems/idna/docs/contributors/design.md, "Sinks").
  class Recorder
    attr_reader :calls

    def initialize(fail_at: nil, error: IOError.new("closed"))
      @calls = []
      @fail_at = fail_at
      @error = error
    end

    def write(piece)
      @calls << piece
      raise @error if @fail_at == @calls.size

      piece.bytesize
    end
  end

  private def process_into(domain, sink, ascii_sink = nil, policy: Uts46::ErrorPolicy::MarkErrors, decide: -> (*) { true })
    Uts46::Uts46.new.process(domain, URL, Uts46::Hyphens::Allow, policy, decide, sink, ascii_sink)
  end

  def test_an_object_sink_is_given_each_piece_idna_wrote
    display = Recorder.new
    lookup = Recorder.new
    string = +""

    assert_same Uts46::ProcessingSuccess::WroteToSink, process_into("Bücher.example", display, lookup)
    process_into("Bücher.example", string)

    assert_operator display.calls.size, :>, 1
    assert_equal string, display.calls.join
    assert_equal "bücher.example", display.calls.join
    assert_equal "xn--bcher-kva.example", lookup.calls.join
    (display.calls + lookup.calls).each do |piece|
      assert_instance_of String, piece
      assert_equal Encoding::UTF_8, piece.encoding
    end
  end

  # idna writes each label before it asks the callback about the next
  # (src/uts46.rs:817-928, the callback at :873), so the callback sees each
  # sink as idna has filled it so far, but for the leading labels that stay
  # as they are, which it holds back (:816, :880-884).
  def test_the_callback_sees_what_idna_wrote_before_each_label
    display = Recorder.new
    string = +""
    seen = []

    process_into("☕.bücher.example", display, decide: -> (*) { seen << display.calls.join })
    process_into("☕.bücher.example", string, decide: -> (*) { seen << string.dup })

    assert_equal ["", "☕.", "", "☕."], seen
  end

  def test_the_callback_is_asked_before_idna_writes_the_leading_labels_that_stay_as_they_are
    display = Recorder.new
    string = +""
    seen = []

    process_into("www.bücher.de", display, decide: -> (*) { seen << display.calls.join })
    process_into("www.bücher.de", string, decide: -> (*) { seen << string.dup })

    assert_equal ["", ""], seen
    assert_equal "www.bücher.de", display.calls.join
    assert_equal "www.bücher.de", string
  end

  # idna stops at the first write that fails (`?` on each write,
  # src/uts46.rs:817-928), so it asks the callback about no later label and
  # gives the sink nothing more.
  def test_idna_stops_at_the_first_write_that_raises
    asked = []
    display = Recorder.new(fail_at: 1)

    assert_raises(Uts46::ProcessingError::SinkError) do
      process_into("☕.bücher.example", display, decide: -> (label, *) { asked << label.join })
    end

    assert_equal ["☕"], asked
    assert_equal [""], display.calls
  end

  # An exception from the callback stops idna at its next write, so the
  # sink keeps what idna wrote before and takes nothing after.
  def test_an_exception_from_the_callback_stops_the_writes_after_it
    display = Recorder.new

    error = assert_raises(RuntimeError) do
      process_into("☕.bücher.example", display, decide: -> (label, *) { (label.join == "bücher") ? raise("boom") : true })
    end

    assert_equal "boom", error.message
    assert_equal "☕.", display.calls.join
  end

  # A write that fails among a label's Punycode digits panics in idna 1.1.0,
  # which converts the failure with a `From` impl it marks unreachable
  # (src/uts46.rs:441-447); a write that fails anywhere else is idna's
  # SinkError. The gem raises SinkError for both. The third write of
  # "bücher.example" as ToASCII is the "b" of "xn--bcher-kva".
  def test_a_write_that_raises_inside_a_labels_punycode_is_a_sink_error
    cause = IOError.new("closed")
    display = Recorder.new(fail_at: 3, error: cause)

    error = assert_raises(Uts46::ProcessingError::SinkError) do
      process_into("bücher.example", display, decide: -> (*) { false })
    end

    assert_same cause, error.cause
    assert_equal ["", "xn--", "b"], display.calls
  end

  # Rust's panic hook prints the panic it caught to standard error, so the
  # child's own standard error is read.
  def test_a_write_that_raises_inside_a_labels_punycode_prints_nothing
    output, errors, status = Open3.capture3(UNBUNDLED, RbConfig.ruby, "-I", LIB, "-", stdin_data: <<~RUBY)
      require "ferro/idna"
      uts46 = Ferro::Idna::Uts46
      sink = Object.new
      def sink.write(piece) = (piece == "b") ? raise(IOError, "closed") : piece.bytesize
      begin
        uts46::Uts46.new.process("bücher.example", uts46::AsciiDenyList::URL, uts46::Hyphens::Allow,
          uts46::ErrorPolicy::FailFast, ->(*) { false }, sink, nil)
      rescue uts46::ProcessingError::SinkError => error
        print error.class, " ", error.cause.message
      end
    RUBY

    assert_predicate status, :success?, errors
    assert_equal "Ferro::Idna::Uts46::ProcessingError::SinkError closed", output
    assert_empty errors
  end

  def test_a_string_and_an_object_may_be_the_two_sinks
    string = +"display: "
    lookup = Recorder.new

    process_into("Bücher.example", string, lookup)

    assert_equal "display: bücher.example", string
    assert_equal "xn--bcher-kva.example", lookup.calls.join
  end

  def test_an_object_sink_has_every_piece_before_a_validity_error_is_raised
    display = Recorder.new

    assert_raises(Uts46::ProcessingError::ValidityError) { process_into("xn--a.example", display) }
    assert_equal "�.example", display.calls.join
  end

  def test_an_exception_from_a_sink_is_a_sink_error_with_it_as_its_cause
    [IOError.new("closed"), Errno::EPIPE.new, RuntimeError.new("boom"), ArgumentError.new("bad")].each do |cause|
      display = Recorder.new(fail_at: 2, error: cause)
      lookup = Recorder.new

      error = assert_raises(Uts46::ProcessingError::SinkError, cause.class.name) do
        process_into("Bücher.example", display, lookup)
      end

      assert_equal "SinkError", error.message
      assert_same cause, error.cause
      assert_equal 2, display.calls.size, "idna stops writing at the first failure"
      assert_empty lookup.calls
      assert_equal 1, error.to_i
    end
  end

  # idna 1.1.0 src/uts46.rs:435-439: `From<fmt::Error> for ProcessingError`
  # answers `SinkError`. Any StandardError stands for `fmt::Error`
  # (translation.md, the `fmt::Write` row).
  def test_from_any_standard_error_is_a_sink_error
    [IOError.new("closed"), Errno::EPIPE.new, RuntimeError.new("boom"), ArgumentError.new("bad"), StandardError.new].each do |error|
      made = Uts46::ProcessingError.from(error)

      assert_instance_of Uts46::ProcessingError::SinkError, made, error.class.name
      assert_equal "SinkError", made.message
      assert_equal Uts46::ProcessingError::SinkError.new, made
      assert_equal 1, made.to_i
      assert_equal "SinkError", made.debug
    end
  end

  def test_from_answers_a_new_error_each_time_that_rescue_catches_once_raised
    error = IOError.new("closed")

    refute_same Uts46::ProcessingError.from(error), Uts46::ProcessingError.from(error)
    assert_raises(Uts46::ProcessingError) { raise Uts46::ProcessingError.from(error) }
  end

  # `From` makes a `ProcessingError`, whichever variant's class receives it,
  # as `Encoding.find` answers the predefined value (translation.md, the
  # closed-enum row).
  def test_from_answers_the_sink_error_whatever_the_receiver
    error = IOError.new("closed")

    assert_instance_of Uts46::ProcessingError::SinkError, Uts46::ProcessingError::ValidityError.from(error)
    assert_instance_of Uts46::ProcessingError::SinkError, Uts46::ProcessingError::SinkError.from(error)
  end

  def test_from_refuses_what_is_not_a_standard_error
    [nil, true, false, "closed", :closed, IOError, Object.new, Interrupt.new, NoMemoryError.new].each do |value|
      error = assert_raises(TypeError, value.inspect) { Uts46::ProcessingError.from(value) }

      assert_equal "wrong argument type #{[nil, true, false].include?(value) ? value.inspect : value.class} " \
        "(expected StandardError)", error.message
    end
    assert_raises(ArgumentError) { Uts46::ProcessingError.from }
  end

  def test_a_failing_ascii_sink_is_a_sink_error_after_the_display_sink_has_its_pieces
    display = Recorder.new
    lookup = Recorder.new(fail_at: 1)

    error = assert_raises(Uts46::ProcessingError::SinkError) { process_into("Bücher.example", display, lookup) }

    assert_instance_of IOError, error.cause
    assert_equal "bücher.example", display.calls.join
    assert_equal 1, lookup.calls.size
  end

  def test_a_sink_failure_comes_before_a_validity_error
    display = Recorder.new(fail_at: 1)

    error = assert_raises(Uts46::ProcessingError::SinkError) { process_into("xn--a.example", display) }

    assert_instance_of IOError, error.cause
    assert_equal 1, display.calls.size
  end

  def test_a_string_sink_that_cannot_be_appended_to_still_raises_encoding_error_first
    ascii = Recorder.new
    display = "display: ".encode("UTF-16LE")

    assert_raises(Encoding::CompatibilityError) { process_into("Bücher.example", display, ascii) }
    assert_empty ascii.calls
  end

  # Only a StandardError stands for the io::Error a Rust writer reports; a
  # throw or an Exception that is not one passes through, as ferro-time's
  # sink does.
  def test_what_a_sink_raises_that_is_not_a_standard_error_passes_through
    assert_raises(NotImplementedError) do
      process_into("Bücher.example", Recorder.new(fail_at: 1, error: NotImplementedError.new))
    end

    thrown = catch(:stop) do
      process_into("Bücher.example", Class.new { def write(_) = throw(:stop, :thrown) }.new)
    end
    assert_equal :thrown, thrown
  end

  def test_an_object_that_does_not_answer_write_is_refused_before_idna_runs
    called = false
    decide = -> (*) { called = true }

    [Object.new, :sink, 7, Class.new { def <<(piece) = piece }.new].each do |sink|
      assert_raises(TypeError, sink.inspect) { process_into("Bücher.example", sink, decide:) }
      assert_raises(TypeError, sink.inspect) { process_into("Bücher.example", +"", sink, decide:) }
    end
    refute called
  end

  def test_a_sink_is_a_string_you_may_change
    uts46 = Uts46::Uts46.new
    process = -> (sink, ascii) { uts46.process("a", URL, Uts46::Hyphens::Allow, Uts46::ErrorPolicy::FailFast, -> (*) { true }, sink, ascii) }

    assert_raises(FrozenError) { process.call("frozen", nil) }
    assert_raises(FrozenError) { process.call(+"", "frozen") }
    assert_raises(TypeError) { process.call([], nil) }
    assert_equal "SinkError", Uts46::ProcessingError::SinkError.new.message
  end

  # Ruby's error.c names nil, true, and false by value in a TypeError, and
  # any other object by its class; each message the gem builds does the same.
  def test_a_type_error_names_nil_true_and_false_by_value_as_ruby_does
    uts46 = Uts46::Uts46.new
    process = -> (sink) { uts46.process("a", URL, Uts46::Hyphens::Allow, Uts46::ErrorPolicy::FailFast, -> (*) { true }, sink, nil) }
    ascii = -> (domain, list, hyphens) { uts46.to_ascii(domain, list, hyphens, Uts46::DnsLength::Verify) }
    { nil => "nil", true => "true", false => "false", :sym => "Symbol" }.each do |value, named|
      assert_equal "no implicit conversion of #{named} into String",
        assert_raises(TypeError) { Idna.domain_to_ascii_cow(value, URL) }.message
      assert_equal "no implicit conversion of #{named} into String",
        assert_raises(TypeError) { ascii.call(value, URL, Uts46::Hyphens::Allow) }.message
      assert_equal "wrong argument type #{named} (expected Ferro::Idna::Uts46::AsciiDenyList)",
        assert_raises(TypeError) { Idna.domain_to_ascii_cow("example.com", value) }.message
      assert_equal "wrong argument type #{named} (expected Ferro::Idna::Uts46::Hyphens)",
        assert_raises(TypeError) { ascii.call("a", URL, value) }.message
      assert_equal "wrong argument type #{named} (expected Ferro::Idna::Config)",
        assert_raises(TypeError) { idna_class.new(value) }.message
      assert_equal "no implicit conversion of #{named} into String",
        assert_raises(TypeError) { idna_class.default.to_ascii("a", value) }.message
      assert_equal "wrong argument type #{named} (expected String or an object that answers write)",
        assert_raises(TypeError) { process.call(value) }.message
    end
  end

  def test_a_refused_sink_stops_the_call_before_idna_runs
    called = false
    decide = -> (*) { called = true }
    sink = +""

    assert_raises(FrozenError) do
      Uts46::Uts46.new.process("Bücher.example", URL, Uts46::Hyphens::Allow, Uts46::ErrorPolicy::MarkErrors, decide,
        sink, "frozen")
    end
    refute called
    assert_empty sink
  end

  # The gem appends each piece with << as idna writes it, and idna writes
  # to ascii_sink after it has written all of sink's output
  # (src/uts46.rs:934-1043), so sink has its output by the time ascii_sink
  # refuses.
  def test_an_ascii_sink_ruby_cannot_append_to_raises_after_sink_took_its_output
    sink = +""
    ascii_sink = "lookup: ".encode("UTF-16LE")

    error = assert_raises(Encoding::CompatibilityError) do
      Uts46::Uts46.new.process("Bücher.example", URL, Uts46::Hyphens::Allow, Uts46::ErrorPolicy::FailFast,
        -> (*) { true }, sink, ascii_sink)
    end
    assert_equal "incompatible character encodings: UTF-16LE and UTF-8", error.message
    assert_equal "bücher.example", sink
    assert_equal "lookup: ".encode("UTF-16LE"), ascii_sink
  end

  def test_a_sink_ruby_cannot_append_to_raises_before_ascii_sink_is_touched
    sink = "display: ".encode("UTF-16LE")
    ascii_sink = +""

    assert_raises(Encoding::CompatibilityError) do
      Uts46::Uts46.new.process("Bücher.example", URL, Uts46::Hyphens::Allow, Uts46::ErrorPolicy::FailFast,
        -> (*) { true }, sink, ascii_sink)
    end
    assert_equal "display: ".encode("UTF-16LE"), sink
    assert_empty ascii_sink
  end

  # The append stops idna before it settles the outcome, so the encoding
  # error takes the place of ValidityError.
  def test_a_refused_append_raises_in_place_of_a_validity_error
    sink = "\xFF".b

    assert_raises(Encoding::CompatibilityError) do
      Uts46::Uts46.new.process("xn--a.example", URL, Uts46::Hyphens::Allow, Uts46::ErrorPolicy::MarkErrors,
        -> (*) { true }, sink, nil)
    end
    assert_equal "\xFF".b, sink
  end

  # A String sink takes each piece as idna writes it, so it keeps the ones
  # before the piece Ruby refuses: here the ASCII "b" joins the binary
  # sink, and the "ü" after it cannot.
  def test_a_string_sink_keeps_the_pieces_before_the_one_ruby_refuses
    sink = "\xFF".b

    assert_raises(Encoding::CompatibilityError) do
      Uts46::Uts46.new.process("Bücher.example", URL, Uts46::Hyphens::Allow, Uts46::ErrorPolicy::FailFast,
        -> (*) { true }, sink, nil)
    end
    assert_equal "\xFFb".b, sink
  end

  # Ruby appends an empty String to any String, and an empty String takes
  # what is appended to it, UTF-8 included.
  def test_an_empty_output_or_an_empty_sink_appends_in_any_encoding
    sink = "display: ".encode("UTF-16LE")

    assert_same Uts46::ProcessingSuccess::Passthrough,
      Uts46::Uts46.new.process("example.com", URL, Uts46::Hyphens::Allow, Uts46::ErrorPolicy::FailFast,
        -> (*) { true }, sink, nil)
    assert_equal "display: ".encode("UTF-16LE"), sink
    empty = "".encode("UTF-16LE")
    Uts46::Uts46.new.process("Bücher.example", URL, Uts46::Hyphens::Allow, Uts46::ErrorPolicy::FailFast,
      -> (*) { true }, empty, nil)

    assert_equal "bücher.example", empty
    assert_equal Encoding::UTF_8, empty.encoding
  end

  def test_verify_dns_length_counts_the_bytes_of_a_non_ascii_name
    assert Uts46.verify_dns_length("é.example", false)
    refute Uts46.verify_dns_length("#{'é' * 32}.example", false)
  end

  def test_uts46_is_a_frozen_default
    assert_predicate Uts46::Uts46.new, :frozen?
    assert_instance_of Uts46::Uts46, Uts46::Uts46.default
  end

  def test_config_setters_return_a_new_config_and_keep_the_receiver
    base = config_class.default
    strict = base.use_std3_ascii_rules(true)

    refute_same base, strict
    assert_predicate strict, :frozen?
    assert_equal "a_b.example", base.to_ascii("a_b.example")
    assert_raises(Idna::Errors) { strict.to_ascii("a_b.example") }
    assert_same base, base.use_idna_2008_rules(false)
    assert_equal ["☕.example", nil], base.to_unicode("xn--53h.example")
    assert_raises(NoMethodError) { config_class.new(false, false, false, false) }
  end

  def test_use_idna_2008_rules_true_raises_idnas_message
    error = assert_raises(ArgumentError) { config_class.default.use_idna_2008_rules(true) }

    assert_equal "IDNA 2008 rules are no longer supported", error.message
  end

  def test_idna_appends_to_out_and_checks_its_whole_length
    out = +"host: "

    assert_nil idna_class.default.to_ascii("☕.example", out)
    assert_equal "host: xn--53h.example", out

    long = +("a" * 250)
    checking = idna_class.new(config_class.default.verify_dns_length(true))
    assert_raises(Idna::Errors) { checking.to_ascii("ü.example", long) }
    assert_equal "#{'a' * 250}xn--tda.example", long
  end

  def test_idna_to_unicode_marks_errors_in_out
    out = +""

    assert_raises(Idna::Errors) { idna_class.default.to_unicode("xn--a.example", out) }
    assert_equal "�.example", out
    assert_raises(FrozenError) { idna_class.default.to_unicode("a", "frozen") }
    assert_raises(TypeError) { idna_class.new(:config) }
  end

  # idna appends text to the String it is given (src/deprecated.rs:78-105),
  # as `impl fmt::Write for String` does for each piece of Uts46#process's
  # sink, so Ruby's `<<` joins it, whatever the encoding: ASCII output leaves
  # `out` in its encoding, and other output makes an `out` that holds only
  # ASCII UTF-8.
  def test_idna_appends_to_out_as_a_string_sink_is
    codec = idna_class.default

    ascii_only = "host: ".b
    assert_nil codec.to_ascii("Example.com", ascii_only)
    assert_equal "host: example.com", ascii_only
    assert_equal Encoding::BINARY, ascii_only.encoding

    binary = "host: ".b
    assert_nil codec.to_unicode("xn--53h.example", binary)
    assert_equal "host: ☕.example", binary
    assert_equal Encoding::UTF_8, binary.encoding

    sink = "host: ".b
    process_into("xn--53h.example", sink)
    assert_equal "☕.example", sink[6..]
    assert_equal Encoding::UTF_8, sink.encoding

    latin1 = "host: ".encode(Encoding::ISO_8859_1)
    assert_nil codec.to_ascii("☕.example", latin1)
    assert_equal Encoding::ISO_8859_1, latin1.encoding
    assert_equal "host: xn--53h.example", latin1

    marked = "host: ".b
    assert_raises(Idna::Errors) { codec.to_unicode("xn--a.example", marked) }
    assert_equal Encoding::UTF_8, marked.encoding
    assert_equal "host: �.example", marked
  end

  # A binary `out` that holds a byte over 127 is no String that a Rust
  # `String` can be, so the gem refuses it before idna runs.
  def test_a_binary_out_with_a_high_byte_is_refused_before_idna_runs
    out = "\xFF".b

    assert_raises(EncodingError) { idna_class.default.to_ascii("☕.example", out) }
    assert_equal "\xFF".b, out
  end

  def test_the_deprecated_constants_warn
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    _, warnings = capture_io { [Idna::Config, Idna::Idna] }

    assert_match "constant Ferro::Idna::Config is deprecated", warnings
    assert_match "constant Ferro::Idna::Idna is deprecated", warnings
  ensure
    Warning[:deprecated] = deprecated
  end

  # magnus converts a String for idna's &str functions: it transcodes to
  # UTF-8, and raises EncodingError for what UTF-8 cannot hold
  # (gems/idna/docs/contributors/design.md, "Strings and encodings").
  def test_a_str_function_transcodes_a_string_and_refuses_what_is_not_utf8
    latin1 = "ü.example".encode(Encoding::ISO_8859_1)

    assert_equal "xn--tda.example", Idna.domain_to_ascii(latin1)
    assert_equal "xn--tda.example", Idna.domain_to_ascii_strict(latin1)
    assert_equal ["ü.example", nil], Idna.domain_to_unicode("xn--tda.example".encode(Encoding::UTF_16LE))
    assert_raises(EncodingError) { Idna.domain_to_ascii("\xFF.example") }
    assert_raises(EncodingError) { Idna.domain_to_ascii_strict("\xFF.example") }
    assert_raises(EncodingError) { Idna.domain_to_unicode("\xFF.example") }
    assert_raises(EncodingError) { Idna.domain_to_ascii("\xFF.example".b) }
  end

  # The same Latin-1 String that the &str functions transcode reaches the
  # byte functions as its bytes, which idna rejects.
  def test_a_byte_function_does_not_transcode
    latin1 = "ü.example".encode(Encoding::ISO_8859_1)

    assert_raises(Idna::Errors) { Idna.domain_to_ascii_cow(latin1, URL) }
    assert_raises(Idna::Errors) { Idna.domain_to_ascii_from_cow(latin1, URL) }
  end

  # idna derives no Hash (docs/contributors/design/translation.md, the
  # `eql?` and `hash` row), so two equal deny lists are two Hash keys.
  def test_equal_deny_lists_are_two_hash_keys
    list = Uts46::AsciiDenyList
    one = list.new(false, "_")
    other = list.new(false, "_")

    assert_equal one, other
    refute_operator one, :eql?, other
    assert_operator one, :eql?, one
    refute_equal one.hash, other.hash
    assert_equal 2, { one => 1, other => 2 }.size
  end

  # None of idna's four enums derives Ord, so none is Comparable.
  def test_the_enums_are_not_comparable
    [
      [Uts46::Hyphens, Uts46::Hyphens::Allow, Uts46::Hyphens::Check],
      [Uts46::DnsLength, Uts46::DnsLength::Verify, Uts46::DnsLength::Ignore],
      [Uts46::ErrorPolicy, Uts46::ErrorPolicy::FailFast, Uts46::ErrorPolicy::MarkErrors],
      [Uts46::ProcessingSuccess, Uts46::ProcessingSuccess::Passthrough, Uts46::ProcessingSuccess::WroteToSink],
    ].each do |enum, low, high|
      refute_includes enum.ancestors, Comparable, enum.name
      refute_respond_to low, :<, enum.name
      refute_respond_to low, :between?, enum.name
      assert_raises(NoMethodError, enum.name) { low < high }
      assert_nil low <=> high, enum.name
    end
  end

  # The gem names Config through a private alias, so that its own code
  # never trips the deprecation of the constant.
  def test_the_gems_own_code_names_config_without_a_warning
    config = config_class.default.verify_dns_length(true)
    codec_class = idna_class
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    _, warnings = capture_io do
      codec = codec_class.new(config)
      codec_class.default
      codec.to_ascii("example.com", +"")
      codec.to_unicode("xn--tda.com", +"")
    end

    assert_empty warnings
  ensure
    Warning[:deprecated] = deprecated
  end

  # A native deny list comes only from idna's constants and from new.
  def test_the_native_deny_list_has_no_allocator
    native = Idna.const_get(:Native)::AsciiDenyList

    assert_raises(TypeError) { native.allocate }
    assert_raises(TypeError) { native.new }
  end

  # Uts46 and the deprecated Idna are not Clone in idna, so Rust code
  # cannot copy one (docs/contributors/design/translation.md, the row for a
  # type with neither `Copy` nor `Clone`).
  def test_uts46_and_idna_cannot_be_copied
    [Uts46::Uts46.new, idna_class.default].each do |value|
      [-> { value.dup }, -> { value.clone }, -> { value.clone(freeze: false) }].each do |copy|
        error = assert_raises(TypeError) { copy.call }
        assert_equal "allocator undefined for #{value.class}", error.message
      end
    end
  end

  # idna reads the callback's answer as a bool, and Ruby takes any truthy
  # answer as true.
  def test_any_truthy_callback_answer_means_unicode
    uts46 = Uts46::Uts46.new
    [true, 1, :yes, "", [], 0].each do |answer|
      assert_equal ["☕.example", nil],
        uts46.to_user_interface("xn--53h.example", URL, Uts46::Hyphens::Allow) { answer }, answer.inspect
      sink = +""
      uts46.process("xn--53h.example", URL, Uts46::Hyphens::Allow, Uts46::ErrorPolicy::FailFast,
        -> (*) { answer }, sink, nil)
      assert_equal "☕.example", sink, answer.inspect
    end
    [false, nil].each do |answer|
      assert_equal ["xn--53h.example", nil],
        uts46.to_user_interface("xn--53h.example", URL, Uts46::Hyphens::Allow) { answer }, answer.inspect
    end
  end

  # When idna passes a domain through unchanged, it checks the domain
  # alone, and on failure appends nothing.
  def test_idna_to_ascii_appends_nothing_when_a_passed_through_domain_fails_its_length
    checking = idna_class.new(config_class.default.verify_dns_length(true))
    out = +"host: "

    assert_raises(Idna::Errors) { checking.to_ascii("#{'a' * 64}.example", out) }
    assert_equal "host: ", out
    # What the caller already holds is not part of the domain's length.
    long = +("a" * 250)
    assert_nil checking.to_ascii("b.example", long)
    assert_equal "#{'a' * 250}b.example", long
  end

  def test_errors_defaults_to_idnas_message
    assert_equal "Errors", Idna::Errors.new.message
    assert_equal "other", Idna::Errors.new("other").message
  end

  # idna derives Default on Errors (src/lib.rs:64), and its Debug text is
  # the same "Errors" every Errors has.
  def test_errors_default_is_idnas_default
    errors = Idna::Errors.default

    assert_instance_of Idna::Errors, errors
    assert_equal "Errors", errors.message
    assert_equal errors.debug, Idna::Errors.default.debug
    refute_same errors, Idna::Errors.default
  end
end
