# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "ipaddr"

# What the binding adds around url's API: its errors, values, builders,
# callbacks, and the refusals of what Rust would panic on
# (gems/url/docs/contributors/design.md).
class TestValues < Minitest::Test
  include UrlSuite

  def test_each_parse_error_variant_raises_its_class_with_urls_message
    {
      "http://" => [U::ParseError::EmptyHost, "empty host"],
      "http://xn--a/" => [U::ParseError::IdnaError, "invalid international domain name"],
      "http://example.com:99999/" => [U::ParseError::InvalidPort, "invalid port number"],
      "http://1.2.3.4.5/" => [U::ParseError::InvalidIpv4Address, "invalid IPv4 address"],
      "http://[:::1]" => [U::ParseError::InvalidIpv6Address, "invalid IPv6 address"],
      "foo://exa mple/" => [U::ParseError::InvalidDomainCharacter, "invalid domain character"],
      "../main.css" => [U::ParseError::RelativeUrlWithoutBase, "relative URL without a base"],
    }.each do |input, (error_class, message)|
      error = assert_raises(error_class, input) { url(input) }

      assert_equal message, error.message
      assert_equal message, error_class.new.message
      assert_kind_of U::ParseError, error
    end
    cannot = assert_raises(U::ParseError::RelativeUrlWithCannotBeABaseBase) { url("data:text/plain,Stuff").join("x") }
    assert_equal "relative URL with a cannot-be-a-base base", cannot.message
    assert_equal cannot.message, U::ParseError::RelativeUrlWithCannotBeABaseBase.new.message
    host = assert_raises(U::ParseError::SetHostOnCannotBeABaseUrl) { url("mailto:a@b").set_host("c") }
    assert_equal "a cannot-be-a-base URL doesn’t have a host to set", host.message
    assert_equal host.message, U::ParseError::SetHostOnCannotBeABaseUrl.new.message
    assert_equal "URLs more than 4 GB are not supported", U::ParseError::Overflow.new.message
  end

  def test_each_unit_error_raises_error_naming_its_function
    mailto = url("mailto:rms@example.net")
    {
      -> { mailto.set_port(80) } => "url::Url::set_port",
      -> { mailto.set_ip_host(IPAddr.new("127.0.0.1")) } => "url::Url::set_ip_host",
      -> { mailto.set_password("x") } => "url::Url::set_password",
      -> { mailto.set_username("x") } => "url::Url::set_username",
      -> { mailto.set_scheme("https") } => "url::Url::set_scheme",
      -> { mailto.path_segments_mut } => "url::Url::path_segments_mut",
      -> { Url.from_file_path("relative") } => "url::Url::from_file_path",
      -> { Url.from_directory_path("relative") } => "url::Url::from_directory_path",
      -> { url("http://host/x").to_file_path } => "url::Url::to_file_path",
    }.each do |call, function|
      error = assert_raises(U::Error, function) { call.call }

      assert_equal "#{function} returned Err(())", error.message
    end
    assert_equal "mailto:rms@example.net", mailto.as_str
  end

  def test_a_url_is_comparable_and_hashes_by_its_serialization
    a = url("http://a/")
    b = url("http://b/")

    assert_operator a, :<, b
    assert_nil a <=> "http://a/"
    refute_equal a, "http://a/"
    assert_equal({ a => 1 }[url("http://a")], 1)
    refute_respond_to a, :to_str
    assert_equal "http://a/", a.to_s
  end

  def test_debug_is_urls_debug_text
    assert_equal 'Url { scheme: "https", cannot_be_a_base: false, username: "", password: None, ' \
      'host: Some(Domain("example.net")), port: None, path: "/", query: None, fragment: None }',
      url("https://example.net/").debug
    assert_equal 'Url { scheme: "https", cannot_be_a_base: false, username: "u", password: Some("p"), ' \
      'host: Some(Ipv6(::1)), port: Some(8080), path: "/a", query: Some("b"), fragment: Some("c") }',
      url("https://u:p@[::1]:8080/a?b#c").debug
    assert_equal 'Domain("example.com")', U::Host.parse("example.com").debug
    assert_equal "Ipv4(1.2.3.4)", U::Host.parse("1.2.3.4").debug
    assert_equal "Ipv6(::1)", U::Host.parse("[::1]").debug
    assert_equal 'Tuple("https", Domain("example.com"), 8443)', url("https://example.com:8443/").origin.debug
    opaque = U::Origin.new_opaque

    assert_match(/\AOpaqueOrigin\(\d+\)\z/, opaque.to_a.first.debug)
    assert_equal "Opaque(#{opaque.to_a.first.debug})", opaque.debug
    assert_equal "BeforePath", Position::BeforePath.debug
    assert_equal "AfterFragment", Position::AfterFragment.debug
    assert_equal "Backslash", U::SyntaxViolation::Backslash.debug
    assert_equal "UnencodedAtSign", U::SyntaxViolation::UnencodedAtSign.debug
    %i[
      EmptyHost
      IdnaError
      InvalidPort
      InvalidIpv4Address
      InvalidIpv6Address
      InvalidDomainCharacter
      RelativeUrlWithoutBase
      RelativeUrlWithCannotBeABaseBase
      SetHostOnCannotBeABaseUrl
      Overflow
].each do |variant|
      assert_equal variant.to_s, U::ParseError.const_get(variant).new.debug
    end
    assert_equal "RelativeUrlWithoutBase", assert_raises(U::ParseError) { url("x") }.debug
  end

  # url derives PartialEq and Eq on ParseError, which compare variants, and
  # no Hash; Ruby's Exception#== would compare backtraces too
  # (docs/contributors/design/translation.md, the row for an error type that
  # derives PartialEq).
  # url 2.5.9 src/parser.rs:100-104: `From<::idna::Errors> for ParseError` is
  # `Self::IdnaError`. The gem takes ferro-idna's value by its class name and
  # does not depend on that gem (repository.md, "Window handles between
  # gems"), so this test needs only the class: the one beside this gem in the
  # repository, whose Ruby source has no native code behind `new`.
  # url 2.5.9's ParseError is non_exhaustive (src/parser.rs:55-56), so a
  # later url may return a variant the gem has no class for. It raises the
  # base class with url's Display text, and its debug answers url's Debug
  # text, as every variant's does.
  def test_a_parse_error_the_gem_has_no_class_for_answers_urls_debug
    error = U::ParseError.__send__(:reported, "FutureError", "a future error", 10)

    assert_instance_of U::ParseError, error
    assert_equal "a future error", error.message
    assert_equal "FutureError", error.debug
    assert_predicate error.debug, :frozen?
    assert_equal 10, error.to_i
    assert_nil U::ParseError.new("made by hand").debug
    assert_nil U::ParseError.new("made by hand").to_i
    refute_respond_to U::ParseError, :reported
  end

  # Two errors of variants the gem has no class for are both the base
  # class, so the class alone cannot tell them apart; url's derived
  # PartialEq compares the variant, which each one's Debug text holds.
  def test_parse_errors_of_variants_the_gem_has_no_class_for_compare_by_variant
    future = U::ParseError.__send__(:reported, "FutureError", "a future error", 10)
    again = U::ParseError.__send__(:reported, "FutureError", "a future error", 10)
    other = U::ParseError.__send__(:reported, "OtherError", "another error", 11)

    assert_equal future, again
    refute_equal future, other
    refute_equal other, future
    refute_equal future, U::ParseError.new("a future error")
    assert_equal U::ParseError.new("one"), U::ParseError.new("two")
  end

  # url 2.5.9 implements AsRef<str> for Url (src/lib.rs:2866-2871), so where
  # url or form_urlencoded takes any AsRef<str>, a Rust caller passes &url,
  # and the crate reads its serialization. A Ruby caller passes the Url.
  def test_a_url_passes_where_the_crate_takes_as_ref_str
    back = url("https://example.com/cart")

    assert_equal "return_to=https%3A%2F%2Fexample.com%2Fcart",
      U::FormUrlencoded::Serializer.new(+"").extend_pairs([["return_to", back]]).finish
    assert_equal "https%3A%2F%2Fexample.com%2Fcart=1",
      U::FormUrlencoded::Serializer.new(+"").extend_pairs({ back => "1" }).finish
    assert_equal "https%3A%2F%2Fexample.com%2Fcart", U::FormUrlencoded::Serializer.new(+"").extend_keys_only([back]).finish
    assert_equal "https://a/?next=https%3A%2F%2Fexample.com%2Fcart",
      U::Url.parse_with_params("https://a/", [["next", back]]).as_str
    path = url("https://a/")
    path.path_segments_mut.extend([back])

    assert_equal "https://a/https:%2F%2Fexample.com%2Fcart", path.as_str
    refute_respond_to back, :to_str
  end

  def test_parse_error_from_answers_idna_error_for_ferro_idnas_errors
    errors = ferro_idna_errors_class.new
    error = U::ParseError.from(errors)

    assert_instance_of U::ParseError::IdnaError, error
    assert_equal "invalid international domain name", error.message
    assert_equal U::ParseError::IdnaError.new, error
    assert_instance_of U::ParseError::IdnaError, U::ParseError.from(Class.new(ferro_idna_errors_class).new)
  end

  def test_parse_error_from_refuses_anything_but_ferro_idnas_errors
    lookalike = Module.new.tap { |namespace| namespace.const_set(:Errors, Class.new(StandardError)) }::Errors
    [nil, "Errors", :Errors, StandardError.new("Errors"), lookalike.new, U::ParseError::IdnaError.new].each do |other|
      error = assert_raises(TypeError, other.inspect) { U::ParseError.from(other) }

      assert_equal "wrong argument type #{other.class} (expected Ferro::Idna::Errors)", error.message
    end
  end

  def ferro_idna_errors_class
    return Ferro::Idna::Errors if defined?(Ferro::Idna::Errors)

    load File.join(ROOT, "..", "idna", "lib", "ferro", "idna", "errors.rb")
    Ferro::Idna::Errors
  end

  def test_parse_errors_compare_by_variant
    raised = 2.times.map do
      url("http://")
    rescue U::ParseError => e
      e
    end
    empty_host = U::ParseError::EmptyHost

    assert_instance_of empty_host, raised.first
    assert_equal raised.first, raised.last
    assert_equal empty_host.new, raised.first
    assert_equal empty_host.new("other"), empty_host.new
    assert_equal raised.first.dup, raised.first
    refute_equal U::ParseError::IdnaError.new, empty_host.new
    refute_equal empty_host.new, U::ParseError.new
    refute_equal empty_host.new, "empty host"
  end

  def test_inspect_is_rubys
    assert_match(/\A#<Ferro::Url::Url:0x\h+ /, url("https://example.net/").inspect)
    assert_match(/\A#<Ferro::Url::Host::Domain:0x\h+ @fields=\["example\.com"\]>\z/, U::Host.parse("example.com").inspect)
    assert_match(/\A#<Ferro::Url::OpaqueOrigin:0x\h+ /, U::Origin.new_opaque.to_a.first.inspect)
    assert_match(/\A#<Ferro::Url::Position:0x\h+ /, Position::BeforePath.inspect)
    assert_match(/\A#<Ferro::Url::SyntaxViolation:0x\h+ /, U::SyntaxViolation::Backslash.inspect)
  end

  # url hides these with #[doc(hidden)], so they are outside its public API
  # and no part of what the gem binds (gems/url/docs/contributors/design.md,
  # "What the gem does not bind").
  def test_hidden_items_are_not_bound
    target = url("https://example.net/")

    refute_respond_to target, :check_invariants
    refute U.const_defined?(:Quirks, false)
  end

  # url 2.5.9 src/lib.rs:656-678: `into_string(self)` is `self.into()`.
  def test_into_string_answers_the_serialization
    assert_equal "https://example.net/a?b#c", quietly { url("https://example.net/a?b#c").into_string }
  end

  def test_into_string_consumes_a_url_that_is_not_frozen
    target = url("https://example.net/a")

    quietly { target.into_string }
    error = assert_raises(IOError) { target.as_str }

    assert_equal "Ferro::Url::Url consumed by Url#into_string", error.message
    assert_raises(IOError) { target.set_path("/b") }
    assert_raises(IOError) { target.dup }
    assert_raises(IOError) { quietly { target.into_string } }
    assert_raises(IOError) { url("https://example.net/").make_relative(target) }
    assert_raises(IOError) { url("https://example.net/") == target }
  end

  # A frozen Url cannot record that it was used up
  # (docs/contributors/design/translation.md, the consumed-value row).
  def test_into_string_does_not_consume_a_frozen_url
    target = url("https://example.net/a").freeze

    assert_equal "https://example.net/a", quietly { target.into_string }
    assert_equal "https://example.net/a", quietly { target.into_string }
    assert_equal "https://example.net/a", target.as_str
  end

  def test_into_string_warns_as_deprecated_when_deprecation_warnings_are_on
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    _, warning = capture_io { url("https://example.net/").into_string }
    Warning[:deprecated] = false
    _, silent = capture_io { url("https://example.net/").into_string }

    assert_match(/test_values\.rb:\d+: warning: Ferro::Url::Url#into_string is deprecated; use #to_s/, warning)
    assert_empty silent
  ensure
    Warning[:deprecated] = deprecated
  end

  private def quietly
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = false
    yield
  ensure
    Warning[:deprecated] = deprecated
  end

  def test_dup_copies_the_url
    original = url("http://x/")
    copy = original.dup
    copy.set_path("/y")

    assert_equal "http://x/", original.as_str
    assert_equal "http://x/y", copy.as_str
    assert_equal "http://x/", original.clone.as_str
  end

  def test_a_frozen_url_refuses_every_change
    frozen = url("http://x/?q#f").freeze
    [
      -> { frozen.set_path("/y") },
      -> { frozen.set_query(nil) },
      -> { frozen.set_fragment(nil) },
      -> { frozen.set_port(1) },
      -> { frozen.set_host("y") },
      -> { frozen.set_ip_host(IPAddr.new("::1")) },
      -> { frozen.set_password("p") },
      -> { frozen.set_username("u") },
      -> { frozen.set_scheme("https") },
      -> { frozen.query_pairs_mut },
      -> { frozen.path_segments_mut },
      -> { frozen.query_pairs_mut { flunk "the block runs" } },
      -> { frozen.path_segments_mut { flunk "the block runs" } },
    ].each { |change| assert_raises(FrozenError) { change.call } }
    assert_equal "http://x/?q#f", frozen.as_str

    live = url("http://x/")
    segments = live.path_segments_mut
    query = live.query_pairs_mut
    live.freeze

    assert_raises(FrozenError) { segments.push("a") }
    assert_raises(FrozenError) { query.append_pair("a", "b") }
    assert_equal "http://x/?", live.as_str
  end

  def test_a_frozen_urls_native_value_refuses_every_change_by_any_route
    [
      url("http://a/").freeze,
      Ractor.make_shareable(url("http://a/")),
      url("http://a/").freeze.clone,
      url("http://a/").clone(freeze: true),
    ].each do |shared|
      thief = url("http://b/")
      thief.__send__(:initialize_native, shared.__send__(:native))
      [
        -> { thief.set_path("/x") },
        -> { thief.set_query("q") },
        -> { thief.set_fragment("f") },
        -> { thief.set_port(1) },
        -> { thief.set_host("y") },
        -> { thief.set_ip_host(IPAddr.new("::1")) },
        -> { thief.set_password("p") },
        -> { thief.set_username("u") },
        -> { thief.set_scheme("https") },
        -> { thief.query_pairs_mut },
        -> { thief.path_segments_mut },
      ].each do |change|
        error = assert_raises(FrozenError) { change.call }

        assert_equal "can't modify frozen Ferro::Url::Native::Url", error.message
      end
      assert_equal "http://a/", shared.as_str
    end
  end

  def test_an_unfrozen_copy_of_a_frozen_url_changes
    frozen = url("http://a/").freeze
    [frozen.dup, frozen.clone(freeze: false)].each do |copy|
      copy.set_path("/x")

      assert_equal "http://a/x", copy.as_str
    end
    assert_equal "http://a/", frozen.as_str
  end

  def test_url_new_is_private
    assert_raises(NoMethodError) { Url.new }
  end

  # A bare `rescue` catches StandardError only, which is what a caller
  # who handles a failed parse or a refused setter writes.
  def test_the_gems_errors_are_standard_errors_a_bare_rescue_catches
    refused = begin
      url("mailto:rms@example.net").set_port(80)
    rescue => e
      e
    end
    unparsed = begin
      url("../main.css")
    rescue => e
      e
    end

    assert_instance_of U::Error, refused
    assert_instance_of U::ParseError::RelativeUrlWithoutBase, unparsed
    assert_operator U::Error, :<, StandardError
    assert_operator U::ParseError, :<, StandardError
  end

  def test_the_native_layer_and_the_argument_helpers_are_private_constants
    native = assert_raises(NameError) { Ferro::Url::Native }
    arguments = assert_raises(NameError) { Ferro::Url::Arguments }

    assert_equal "private constant Ferro::Url::Native referenced", native.message
    assert_equal "private constant Ferro::Url::Arguments referenced", arguments.message
  end

  # url 2.5.9 src/lib.rs:261-268 borrows the base, so no Rust code can
  # change it while the options hold it.
  def test_base_url_keeps_a_frozen_copy_so_a_later_change_does_not_reach_the_options
    base = url("https://a.example/")
    options = Url.options.base_url(base)
    base.set_host("b.example")

    assert_equal "https://a.example/x", options.parse("x").as_str
    assert_equal "https://b.example/x", Url.options.base_url(base).parse("x").as_str
    assert_equal "https://a.example/x", options.base_url(url("https://a.example/")).parse("x").as_str
  end

  def test_base_url_keeps_a_frozen_argument_itself
    base = url("https://a.example/").freeze

    assert_same base, Url.options.base_url(base).instance_variable_get(:@base_url)
    assert_nil Url.options.base_url(nil).instance_variable_get(:@base_url)
  end

  def test_parse_options_setters_return_a_new_value
    base = url("https://example.net/a/")
    options = Url.options
    with_base = options.base_url(base)

    refute_same options, with_base
    assert_predicate with_base, :frozen?
    assert_raises(U::ParseError::RelativeUrlWithoutBase) { options.parse("b") }
    assert_equal "https://example.net/a/b", with_base.parse("b").as_str
    assert_equal "https://example.net/a/b", with_base.base_url(base).parse("b").as_str
    assert_raises(U::ParseError::RelativeUrlWithoutBase) { with_base.base_url(nil).parse("b") }
    assert_raises(TypeError) { options.base_url("https://example.net/") }
    assert_raises(TypeError) { options.encoding_override(42) }
    assert_raises(TypeError) { options.syntax_violation_callback(:nope) }
  end

  def test_the_encoding_override_reaches_the_query
    latin1 = -> (text) { text.encode("ISO-8859-1").b }

    assert_equal "q=%E9", Url.options.encoding_override(latin1).parse("http://example.com/?q=é").query
    assert_equal "q=%C3%A9", Url.options.parse("http://example.com/?q=é").query
    error = assert_raises(TypeError) { Url.options.encoding_override(-> (_) { 1 }).parse("http://e/?q") }
    assert_match "an encoding override must return a String", error.message
  end

  def test_an_exception_from_a_parse_callback_stops_it_and_is_raised_after_url
    calls = 0
    error = assert_raises(RuntimeError) do
      Url.options.syntax_violation_callback(lambda { |_|
        calls += 1
        raise "boom"
      }).parse("http:////example.com\\a\\b")
    end

    assert_equal "boom", error.message
    assert_equal 1, calls
    caught = catch(:done) { Url.options.encoding_override(-> (_) { throw :done, :thrown }).parse("http://e/?q") }

    assert_equal :thrown, caught
  end

  def test_a_callback_may_change_the_base_without_changing_the_parse
    base = url("https://example.net/a/")
    report = lambda { |_|
      base.set_path("/changed/")
    }

    assert_equal "https://example.net/a/b/c", Url.options.base_url(base).syntax_violation_callback(report).parse("b\\c").as_str
    assert_equal "https://example.net/changed/", base.as_str
  end

  # url 2.5.9 src/lib.rs:2838-2852 and core's `Ord::max` and `Ord::min`: the
  # greater or lesser of the two, and on a tie `max` answers its argument and
  # `min` its receiver, where `[a, b].max` and `[a, b].min` answer `a`.
  def test_a_url_answers_max_and_min_as_ord_does
    low = url("http://a/")
    high = url("http://b/")

    assert_same high, low.max(high)
    assert_same high, high.max(low)
    assert_same low, low.min(high)
    assert_same low, high.min(low)
  end

  def test_equal_urls_answer_the_argument_to_max_and_the_receiver_to_min
    first = url("http://a")
    second = url("http://a/")

    refute_same first, second
    assert_same second, first.max(second)
    assert_same first, first.min(second)
    assert_same first, [first, second].max
  end

  def test_a_url_refuses_max_and_min_of_what_is_not_a_url
    error = assert_raises(TypeError) { url("http://a/").max("http://b/") }

    assert_equal "wrong argument type String (expected Ferro::Url::Url)", error.message
    assert_raises(TypeError) { url("http://a/").min(nil) }
  end

  # An instance of a subclass is still url's `Url` (the Subclasses section of
  # Ferro::Url), and `Ord::max` and `Ord::min` take any `Url`.
  def test_a_url_answers_max_and_min_for_a_url_of_any_class
    low = url("http://a/")
    high = Class.new(Url).parse("http://b/")
    higher = Class.new(Url).parse("http://c/")

    assert_same high, high.max(low)
    assert_same low, high.min(low)
    assert_same high, low.max(high)
    assert_same low, low.min(high)
    assert_same higher, high.max(higher)
    assert_same high, higher.min(high)
  end

  def test_an_instance_of_a_subclass_refuses_max_and_min_of_what_is_not_a_url
    error = assert_raises(TypeError) { Class.new(Url).parse("http://a/").max("http://b/") }

    assert_equal "wrong argument type String (expected Ferro::Url::Url)", error.message
  end

  # url 2.5.9 src/host.rs:45 derives `Ord` for the enum, so `max` and `min`
  # take any variant.
  def test_hosts_answer_max_and_min_across_variants
    domain = U::Host.parse("example.com")
    v4 = U::Host.parse("1.2.3.4")

    assert_same v4, domain.max(v4)
    assert_same v4, v4.max(domain)
    assert_same domain, domain.min(v4)
    assert_same domain, v4.min(domain)
  end

  def test_equal_hosts_answer_the_argument_to_max_and_the_receiver_to_min
    first = U::Host::Domain.new("example.com")
    second = U::Host::Domain.new("example.com")

    refute_same first, second
    assert_same second, first.max(second)
    assert_same first, first.min(second)
  end

  def test_a_host_refuses_max_and_min_of_what_is_not_a_host
    error = assert_raises(TypeError) { U::Host.parse("example.com").max("example.com") }

    assert_equal "wrong argument type String (expected Ferro::Url::Host)", error.message
    assert_raises(TypeError) { U::Host.parse("example.com").min(nil) }
  end

  def test_hosts_are_values_ordered_as_url_derives
    domain = U::Host.parse("example.com")
    v4 = U::Host.parse("1.2.3.4")
    v6 = U::Host.parse("[::1]")

    assert_equal [domain, v4, v6], [v6, domain, v4].sort
    assert_equal "1.2.3.4", v4.to_s
    assert_equal "[::1]", v6.to_s
    assert_equal [IPAddr.new("::1")], v6.to_a
    assert_equal U::Host::Domain.new("B%C3%BCcher"), U::Host.parse_opaque("Bücher")
    assert_raises(U::ParseError::InvalidIpv6Address) { U::Host.parse("[x") }
    assert_raises(U::ParseError::InvalidDomainCharacter) { U::Host.parse_opaque("a b") }
    assert_nil domain <=> "example.com"
  end

  # url 2.5.9 src/host.rs:200-212: `PartialEq<Host<T>> for Host<S>` is true
  # for the same variant with equal fields, and false for anything else. A
  # Ruby host is a `Data` value, whose `==` compares the class and members, so
  # the native `<=>` that `Comparable` would run for `==` is not asked.
  def test_hosts_equal_as_urls_partial_eq_has_it
    assert_equal U::Host::Domain.new("example.com"), U::Host::Domain.new("example.com")
    assert_equal U::Host::Ipv4.new(IPAddr.new("1.2.3.4")), U::Host::Ipv4.new(IPAddr.new("1.2.3.4"))
    assert_equal U::Host::Ipv6.new(IPAddr.new("::1")), U::Host::Ipv6.new(IPAddr.new("::1"))
    refute_equal U::Host::Domain.new("example.com"), U::Host::Domain.new("example.net")
    refute_equal U::Host::Ipv4.new(IPAddr.new("1.2.3.4")), U::Host::Ipv4.new(IPAddr.new("1.2.3.5"))
    refute_equal U::Host::Domain.new("1.2.3.4"), U::Host::Ipv4.new(IPAddr.new("1.2.3.4"))
    refute_equal U::Host::Ipv4.new(IPAddr.new("0.0.0.1")), U::Host::Ipv6.new(IPAddr.new("::1"))
    refute_equal U::Host::Domain.new("example.com"), "example.com"
    refute_equal U::Host::Domain.new("example.com"), nil
  end

  # url 2.5.9 declares every variant of Host and Origin as a tuple variant
  # (src/host.rs:46-63, src/origin.rs:58-64), so each is positional, as the
  # tuple-variant row of docs/contributors/design/translation.md has it: no
  # reader, keyword, to_h, or with names a field url does not name.
  def test_host_and_origin_variants_are_positional
    opaque = U::Origin.new_opaque.to_a.first
    {
      U::Host::Domain.new("example.com") => ["example.com"],
      U::Host::Ipv4.new(IPAddr.new("1.2.3.4")) => [IPAddr.new("1.2.3.4")],
      U::Host::Ipv6.new(IPAddr.new("::1")) => [IPAddr.new("::1")],
      U::Origin::Opaque.new(opaque) => [opaque],
      U::Origin::Tuple.new("https", U::Host::Domain.new("example.com"), 443) =>
        ["https", U::Host::Domain.new("example.com"), 443],
    }.each do |variant, fields|
      assert_equal fields, variant.deconstruct
      assert_equal fields, variant.to_a
      refute_kind_of Data, variant
      %i[domain address value scheme host port to_h with deconstruct_keys members].each do |name|
        refute_respond_to variant, name, "#{variant.class}##{name}"
      end
    end
    url("https://github.com/rust-lang").host => U::Host::Domain[domain]

    assert_equal "github.com", domain
    assert_raises(TypeError) { U::Host::Domain.new(domain: "example.com") }
    assert_raises(ArgumentError) { U::Origin::Tuple.new(scheme: "https", host: url("https://a/").host, port: 443) }
  end

  # A Rust caller cannot build a variant with a field of the wrong type, so
  # `new` refuses one with the class Ruby raises for a wrong type, and holds
  # what Rust holds: UTF-8 text, the address alone, a u16.
  def test_host_and_origin_variants_check_their_fields_as_rust_types_do
    assert_raises(TypeError) { U::Host::Domain.new(443) }
    assert_raises(TypeError) { U::Host::Domain.new(nil) }
    assert_raises(EncodingError) { U::Host::Domain.new("\xff") }
    error = assert_raises(TypeError) { U::Host::Ipv4.new("1.2.3.4") }
    assert_equal "wrong argument type String (expected an IPv4 IPAddr)", error.message
    error = assert_raises(TypeError) { U::Host::Ipv4.new(IPAddr.new("::1")) }
    assert_equal "wrong address family (expected an IPv4 IPAddr)", error.message
    error = assert_raises(TypeError) { U::Host::Ipv6.new(IPAddr.new("1.2.3.4")) }
    assert_equal "wrong address family (expected an IPv6 IPAddr)", error.message
    error = assert_raises(TypeError) { U::Origin::Opaque.new(:fake) }
    assert_equal "wrong argument type Symbol (expected Ferro::Url::OpaqueOrigin)", error.message
    host = U::Host::Domain.new("example.com")
    error = assert_raises(TypeError) { U::Origin::Tuple.new("https", "example.com", 443) }
    assert_equal "wrong argument type String (expected Ferro::Url::Host)", error.message
    assert_raises(TypeError) { U::Origin::Tuple.new(:https, host, 443) }
    assert_raises(TypeError) { U::Origin::Tuple.new("https", host, "443") }
    assert_raises(RangeError) { U::Origin::Tuple.new("https", host, 70_000) }
    assert_raises(RangeError) { U::Origin::Tuple.new("https", host, -1) }
    assert_equal 443, U::Origin::Tuple.new("https", host, 443.9).to_a.last
    assert_equal [IPAddr.new("10.0.0.0")], U::Host::Ipv4.new(IPAddr.new("10.1.2.3/8")).to_a
    assert_equal "[fe80::1]", U::Host::Ipv6.new(IPAddr.new("fe80::1%eth0")).to_s
  end

  # An IPAddr with a prefix or a zone ID holds more than Rust's address, so
  # a host keeps the address alone, and `eql?` and `hash` agree with `==`,
  # as url derives Eq and Hash (src/host.rs:45).
  def test_a_host_holds_the_address_alone_so_eql_and_hash_follow_equality
    masked = U::Host::Ipv4.new(IPAddr.new("10.1.2.3/8"))
    plain = U::Host::Ipv4.new(IPAddr.new("10.0.0.0"))

    assert_equal plain, masked
    assert_operator plain, :eql?, masked
    assert_equal plain.hash, masked.hash
    zoned = U::Host::Ipv6.new(IPAddr.new("fe80::1%eth0"))

    assert_operator U::Host::Ipv6.new(IPAddr.new("fe80::1")), :eql?, zoned
    assert_nil zoned.to_a.first.zone_id
  end

  # url's hosts and origins are values nothing changes (src/host.rs:45,
  # src/origin.rs:57), so every one the gem answers or builds is deeply
  # frozen and shareable, and a caller's argument stays the caller's.
  def test_hosts_and_origins_are_deeply_frozen_and_shareable
    text = +"example.com"
    address = IPAddr.new("1.2.3.4")
    values = [
      url("https://example.com/").host,
      url("http://127.0.0.1/").host,
      url("http://[::1]/").host,
      url("https://example.com/").origin,
      url("data:text/plain,hi").origin,
      U::Host.parse("example.com"),
      U::Host.parse_opaque("a"),
      U::Origin.new_opaque,
      U::Host::Domain.new(text),
      U::Host::Ipv4.new(address),
      U::Origin::Tuple.new(text, U::Host::Domain.new(text), 443),
    ]

    values.each do |value|
      assert_predicate value, :frozen?, value.debug
      value.to_a.each { |field| assert_predicate field, :frozen?, value.debug }
      assert Ractor.shareable?(value), value.debug
      assert_predicate value.dup, :frozen?, value.debug
      assert_predicate value.clone(freeze: false), :frozen?, value.debug
      assert_equal value, value.dup, value.debug
    end
    refute_predicate text, :frozen?
    refute_predicate address, :frozen?
    text << ".org"

    assert_equal "example.com", values[8].to_s
    assert_raises(FrozenError) { url("https://example.com/").host.to_a.first << "x" }
  end

  def test_tuple_variants_survive_marshal
    [
      U::Host.parse("example.com"),
      U::Host.parse("1.2.3.4"),
      U::Host.parse("[::1]"),
      url("https://example.com:8443/").origin,
    ].each do |value|
      copy = Marshal.load(Marshal.dump(value))

      assert_equal value, copy
      assert_predicate copy, :frozen?
    end
  end

  def test_hosts_that_are_equal_are_eql_and_hash_alike
    left = U::Host::Ipv4.new(IPAddr.new("1.2.3.4"))
    right = U::Host::Ipv4.new(IPAddr.new("1.2.3.4"))

    assert_operator left, :eql?, right
    assert_equal left.hash, right.hash
    assert_equal 1, { left => 1 }.merge({ right => 1 }).size
  end

  def test_origins_are_values_and_opaque_ones_equal_only_their_copies
    tuple = url("https://example.com:8443/").origin

    assert_equal U::Origin::Tuple.new("https", U::Host::Domain.new("example.com"), 8443), tuple
    assert tuple.is_tuple
    assert_equal "https://example.com:8443", tuple.ascii_serialization
    assert_equal "https://example.com", U::Origin::Tuple.new("https", U::Host::Domain.new("example.com"), 443)
      .ascii_serialization

    opaque = U::Origin.new_opaque

    assert_equal opaque, opaque.dup
    assert_equal opaque.to_a.first.hash, opaque.to_a.first.dup.hash
    refute_equal opaque, U::Origin.new_opaque
    refute opaque.is_tuple
    assert_equal "null", opaque.ascii_serialization
    assert_raises(NoMethodError) { U::OpaqueOrigin.new(nil) }
  end

  # url derives Clone for OpaqueOrigin (src/origin.rs:116), and every other
  # value of Origin answers a frozen copy, so this one does too.
  def test_a_copy_of_an_opaque_origin_is_frozen_like_its_original
    original = U::Origin.new_opaque.to_a.first

    [original.dup, original.clone, original.clone(freeze: false)].each do |copy|
      assert_predicate copy, :frozen?
      assert_equal original, copy
    end
    assert_predicate U::Origin.new_opaque.dup, :frozen?
  end

  # url derives Eq and Hash for Host (src/host.rs:45) and Origin
  # (src/origin.rs:57), so `==`, `eql?`, and `hash` all compare by value.
  def test_a_host_and_a_tuple_origin_are_eql_and_hash_alike_by_value
    ["example.com", "127.0.0.1", "[::1]"].each do |text|
      first = U::Host.parse(text)
      second = U::Host.parse(text)

      refute_same first, second, text
      assert_equal first, second, text
      assert first.eql?(second), text
      assert_equal first.hash, second.hash, text
      assert_equal 1, { first => 1, second => 2 }.size, text
    end
    refute U::Host.parse("example.com").eql?(U::Host.parse("example.org"))
    tuple = -> (port) { U::Origin::Tuple.new("https", U::Host::Domain.new("example.com"), port) }

    assert tuple.call(8443).eql?(tuple.call(8443))
    assert_equal tuple.call(8443).hash, tuple.call(8443).hash
    refute tuple.call(8443).eql?(tuple.call(8444))
  end

  # url derives Copy and Clone on Position (src/slicing.rs:104),
  # SyntaxViolation (src/parser.rs:112), and ParseOptions (src/lib.rs:252),
  # so a Rust copy is the value itself, as the Copy row of
  # docs/contributors/design/translation.md has it.
  def test_a_copy_of_a_copy_value_is_the_value
    [
      U::Position::BeforePath,
      U::Position::AfterFragment,
      U::SyntaxViolation::Backslash,
      U::Url.options,
      U::Url.options.base_url(url("http://a/")),
    ].each do |value|
      assert_same value, value.dup
      assert_same value, value.clone
      assert_same value, value.clone(freeze: true)
      assert_same value, value.clone(freeze: nil)
      error = assert_raises(ArgumentError) { value.clone(freeze: false) }
      assert_equal "can't unfreeze #{value.class}", error.message
    end
  end

  def test_positions_order_as_url_declares_them
    assert_equal Position.constants.min_by { |name| Position.const_get(name) }, :BeforeScheme
    assert_equal(-1, Position::AfterPath <=> Position::BeforeQuery)
    refute_respond_to Position::AfterPath, :<
    assert_nil Position::BeforePath <=> 1
  end

  # url 2.5.9's Position is a fieldless enum and not non_exhaustive
  # (src/slicing.rs:104-122), so Rust code outside the crate can cast it:
  # `Position::AfterPath as u8` is 11. to_i is that cast, which Rust makes.
  def test_position_to_i_is_rusts_cast_of_each_variant
    names = %i[
      BeforeScheme
      AfterScheme
      BeforeUsername
      AfterUsername
      BeforePassword
      AfterPassword
      BeforeHost
      AfterHost
      BeforePort
      AfterPort
      BeforePath
      AfterPath
      BeforeQuery
      AfterQuery
      BeforeFragment
      AfterFragment
    ]

    assert_equal (0..15).to_a, names.map { |name| Position.const_get(name).to_i }
    assert_equal names, Position.constants.sort_by { |name| Position.const_get(name).to_i }
  end

  # url 2.5.9's ParseError and SyntaxViolation are non_exhaustive
  # (src/parser.rs:55-56, :112-113), but their variants are fieldless, so
  # Rust code outside the crate can cast them as it casts Position:
  # `SyntaxViolation::Backslash as u8` is 0. to_i is that cast, which Rust
  # makes, in the order url declares the variants (src/parser.rs:87-150).
  def test_parse_error_and_syntax_violation_to_i_are_rusts_cast
    errors = %i[
      EmptyHost
      IdnaError
      InvalidPort
      InvalidIpv4Address
      InvalidIpv6Address
      InvalidDomainCharacter
      RelativeUrlWithoutBase
      RelativeUrlWithCannotBeABaseBase
      SetHostOnCannotBeABaseUrl
      Overflow
    ]
    violations = %i[
      Backslash
      C0SpaceIgnored
      EmbeddedCredentials
      ExpectedDoubleSlash
      ExpectedFileDoubleSlash
      FileWithHostAndWindowsDrive
      NonUrlCodePoint
      NullInFragment
      PercentDecode
      TabOrNewlineIgnored
      UnencodedAtSign
    ]

    assert_equal (0..9).to_a, errors.map { |name| U::ParseError.const_get(name).new.to_i }
    assert_equal 6, assert_raises(U::ParseError) { url("x") }.to_i
    assert_equal (0..10).to_a, violations.map { |name| U::SyntaxViolation.const_get(name).to_i }
    heard = []
    U::Url.options.syntax_violation_callback(-> (violation) { heard << violation.to_i }).parse("https:\\\\a\\b")
    assert_equal [3, 0], heard
  end

  def test_slicing_takes_exclusive_and_open_ranges_only
    target = url("https://example.com/a?b#c")

    assert_equal "/a?b", target[Position::BeforePath...Position::AfterQuery]
    assert_equal "/a?b#c", target[Position::BeforePath..]
    assert_equal "https://example.com/a?b", target[...Position::AfterQuery]
    error = assert_raises(TypeError) { target[Position::BeforePath..Position::AfterQuery] }

    assert_equal "url has no Index<RangeInclusive<Position>>; use an exclusive range (...)", error.message
    error = assert_raises(TypeError) { target[..Position::AfterQuery] }

    assert_equal "url has no Index<RangeToInclusive<Position>>; use an exclusive range (...)", error.message
    assert_equal "https://example.com/a?b#c", target[nil..nil]
    assert_raises(TypeError) { target[0...3] }
    assert_raises(TypeError) { target[Position::BeforePath] }
    error = assert_raises(RangeError) { target[Position::AfterPath...Position::BeforePath] }

    assert_equal "byte range starts at 21 but ends at 19", error.message
    assert_equal "", target[Position::AfterPassword...Position::BeforePassword]
  end

  def test_syntax_violations_are_frozen_constants_with_urls_text
    assert_equal "expected //", U::SyntaxViolation::ExpectedDoubleSlash.to_s
    assert_predicate U::SyntaxViolation::Backslash, :frozen?
    assert_raises(NoMethodError) { U::SyntaxViolation.new(:Backslash) }
  end

  # url 2.5.9 src/parser.rs:106-146: a fieldless Copy enum, so its values
  # are Sync and a frozen one is shareable.
  # url 2.5.9's SyntaxViolation is non_exhaustive (src/parser.rs:112-113),
  # so a later url may report a violation the gem has no constant for. The
  # callback gets it all the same, as a SyntaxViolation with url's
  # description and Debug text, equal to another of its variant, as url
  # derives PartialEq.
  def test_a_violation_the_gem_has_no_constant_for_reaches_the_callback
    reported = U::SyntaxViolation.__send__(:reported, "FutureViolation", "a future violation", 11)

    assert_instance_of U::SyntaxViolation, reported
    assert_equal "a future violation", reported.description
    assert_equal "a future violation", reported.to_s
    assert_equal "FutureViolation", reported.debug
    assert_equal 11, reported.to_i
    assert_predicate reported, :frozen?
    assert Ractor.shareable?(reported)
    assert_equal reported, U::SyntaxViolation.__send__(:reported, "FutureViolation", "a future violation", 11)
    refute_equal reported, U::SyntaxViolation::Backslash
    assert_same U::SyntaxViolation::Backslash, U::SyntaxViolation.__send__(:reported, "Backslash", "backslash", 0)
    refute_respond_to U::SyntaxViolation, :reported
  end

  # The gem names every variant url's source declares, so a url that adds
  # one fails here, and the native layer knows each name the gem has.
  def test_the_gem_names_every_syntax_violation_url_declares
    source = UrlSuite.crate_file("src/parser.rs")
    block = source[/^syntax_violation_enum! \{\n(.*?)^\}/m, 1]
    declared = block.scan(/^    (\w+) =>/).flatten.map(&:to_sym)

    assert_equal 11, declared.size
    assert_equal declared.sort, U::SyntaxViolation.constants.sort
    declared.each do |name|
      assert_equal name.to_s, U::SyntaxViolation.const_get(name).debug
    end
  end

  def test_every_syntax_violation_constant_is_shareable
    violations = U::SyntaxViolation.constants.map { |name| U::SyntaxViolation.const_get(name) }
      .grep(U::SyntaxViolation)

    assert_equal 11, violations.size
    violations.each do |violation|
      assert Ractor.shareable?(violation), violation.debug
      assert Ractor.shareable?(violation.description), violation.debug
    end
  end

  def test_a_string_serializer_changes_its_target_in_place
    target = +"a=1"
    serializer = U::FormUrlencoded::Serializer.new(target)
    serializer.append_pair("b", "2")

    assert_equal "a=1&b=2", target
    assert_same target, serializer.finish
    %i[clear append_pair append_key_only extend_pairs extend_keys_only].each do |method|
      arguments = { append_pair: %w[c 3], append_key_only: ["c"], extend_pairs: [[%w[c 3]]], extend_keys_only: [["c"]] }
      error = assert_raises(IOError, method.to_s) { serializer.public_send(method, *arguments.fetch(method, [])) }

      assert_equal "url::form_urlencoded::Serializer finished", error.message
    end
    error = assert_raises(IOError) { serializer.finish }

    assert_equal "url::form_urlencoded::Serializer double finish", error.message
    assert_same serializer, serializer.encoding_override(nil)
    assert_equal "a=1&b=2", target
    assert_raises(FrozenError) { U::FormUrlencoded::Serializer.new("frozen").append_pair("a", "b") }
  end

  # The crate's extend methods take an IntoIterator
  # (form_urlencoded 1.2.3 src/lib.rs:274-325, url 2.5.9
  # src/path_segments.rs:175-266), which nil, a String, and a number are not.
  def test_the_extend_methods_refuse_what_is_not_an_enumerable_with_type_error
    calls = {
      "Serializer#extend_pairs" => -> (value) { U::FormUrlencoded::Serializer.new(+"").extend_pairs(value) },
      "Serializer#extend_keys_only" => -> (value) { U::FormUrlencoded::Serializer.new(+"").extend_keys_only(value) },
      "Url#query_pairs_mut extend_pairs" => -> (value) { url("https://example.net/").query_pairs_mut.extend_pairs(value) },
      "PathSegmentsMut#extend" => -> (value) { url("https://example.net/").path_segments_mut.extend(value) },
      "Url.parse_with_params" => -> (value) { Url.parse_with_params("https://example.net/", value) },
    }
    calls.each do |name, call|
      [nil, "a=1", 5, :a].each do |value|
        error = assert_raises(TypeError, "#{name}(#{value.inspect})") { call.call(value) }

        assert_includes error.message, value.class.to_s, name
        assert_includes error.message, "Enumerable", name
      end
    end
  end

  def test_a_refused_extend_changes_nothing
    target = +"a=1"
    assert_raises(TypeError) { U::FormUrlencoded::Serializer.new(target).extend_keys_only(nil) }
    assert_equal "a=1", target
    segments = url("https://example.net/a")
    assert_raises(TypeError) { segments.path_segments_mut.extend(nil) }
    assert_equal "https://example.net/a", segments.as_str
  end

  def test_the_extend_methods_take_any_object_that_enumerates
    assert_equal "a&b", U::FormUrlencoded::Serializer.new(+"").extend_keys_only(%w[a b].each).finish
    assert_equal "a&b", U::FormUrlencoded::Serializer.new(+"").extend_keys_only(Set["a", "b"]).finish
    assert_equal "a=1", U::FormUrlencoded::Serializer.new(+"").extend_pairs({ "a" => "1" }.each).finish
  end

  def test_serializer_new_and_for_suffix_take_an_object_that_answers_to_str
    target = Class.new do
      def initialize(string) = (@string = string)
      def to_str = @string
    end.new(+"a=1")
    finished = U::FormUrlencoded::Serializer.new(target).append_pair("b", "2").finish

    assert_equal "a=1&b=2", finished
    assert_equal "a=1&b=2", target.to_str
    assert_equal "?q=1", U::FormUrlencoded::Serializer.for_suffix(target.class.new(+"?"), 1).append_pair("q", "1").finish
    assert_raises(TypeError) { U::FormUrlencoded::Serializer.new(nil) }
    assert_raises(TypeError) { U::FormUrlencoded::Serializer.new(:a) }
  end

  # A target in form_urlencoded 1.2.3 is any T: Target (src/lib.rs:182-231).
  # The serializer calls as_mut_string once in for_suffix, to clamp the
  # start, and once for each operation, and finish once, from its own
  # finish, which answers what the target's finish answers.
  def test_a_serializer_takes_any_target_that_answers_as_mut_string_and_finish
    target = Class.new do
      attr_reader :body, :calls

      def initialize(body)
        @body = body
        @calls = []
      end

      def as_mut_string
        @calls << :as_mut_string
        @body
      end

      def finish
        @calls << :finish
        [:finished, @body]
      end
    end
    request = target.new(+"a=1")
    serializer = U::FormUrlencoded::Serializer.new(request).append_pair("b", "2").extend_keys_only(%w[c d])

    assert_equal "a=1&b=2&c&d", request.body
    assert_equal %i[as_mut_string as_mut_string as_mut_string], request.calls
    assert_equal [:finished, "a=1&b=2&c&d"], serializer.finish
    assert_equal %i[as_mut_string as_mut_string as_mut_string finish], request.calls
    error = assert_raises(IOError) { serializer.finish }

    assert_equal "url::form_urlencoded::Serializer double finish", error.message
    assert_raises(IOError) { serializer.append_key_only("e") }
    assert_equal 4, request.calls.size
    suffix = target.new(+"/search?")
    U::FormUrlencoded::Serializer.for_suffix(suffix, 99).append_pair("q", "ruby").clear.append_pair("q", "rust")

    assert_equal "/search?q=rust", suffix.body
  end

  def test_a_target_is_refused_with_type_error_unless_it_answers_the_protocol
    half = Class.new { def as_mut_string = +"" }.new
    error = assert_raises(TypeError) { U::FormUrlencoded::Serializer.new(half) }

    assert_includes error.message, "as_mut_string and finish"
    numbered = Class.new do
      def as_mut_string = 1
      def finish = nil
    end.new
    error = assert_raises(TypeError) { U::FormUrlencoded::Serializer.new(numbered) }

    assert_includes error.message, "as_mut_string must return a String, not Integer"
  end

  # form_urlencoded 1.2.3 src/lib.rs:247-259 pushes onto the target String
  # in place, so n calls cost what they write, not n times the target.
  def test_a_run_of_calls_appends_to_the_target_in_place
    target = +"a=#{'x' * 262_144}"
    size = target.bytesize
    serializer = U::FormUrlencoded::Serializer.new(target)
    GC.start
    GC.disable
    before = GC.stat(:malloc_increase_bytes)
    100.times do |i|
      serializer.append_pair("k#{i}", "v").append_key_only("f")
      serializer.extend_pairs([%w[p q]]).extend_keys_only(["g"])
    end
    grown = GC.stat(:malloc_increase_bytes) - before
    GC.enable

    assert_operator grown, :<, size * 4, "400 calls allocated #{grown} bytes over a target of #{size}"
    assert_same target, serializer.finish
    assert_equal "a=#{'x' * 262_144}&k0=v&f&p=q&g&k1=v", target.byteslice(0, size + 18)
    assert_equal "&k99=v&f&p=q&g", target.byteslice(-14, 14)
  ensure
    GC.enable
  end

  def test_a_target_in_another_encoding_ends_in_utf8_with_its_text_kept
    binary = "a=1".b
    U::FormUrlencoded::Serializer.new(binary).append_pair("b", "é")

    assert_equal "a=1&b=%C3%A9", binary
    assert_equal Encoding::UTF_8, binary.encoding
    latin1 = "é=1".encode("ISO-8859-1")
    U::FormUrlencoded::Serializer.new(latin1).append_pair("b", "2").append_pair("c", "3")

    assert_equal "é=1&b=2&c=3", latin1
    assert_equal Encoding::UTF_8, latin1.encoding
  end

  # for_suffix counts its start in the String's own bytes, and form_urlencoded
  # works on the text in UTF-8, where the same character may start later.
  def test_a_start_after_a_wider_character_in_another_encoding_is_at_that_character
    latin1 = "é=1".encode("ISO-8859-1")
    serializer = U::FormUrlencoded::Serializer.for_suffix(latin1, 3).append_pair("b", "2")

    assert_equal "é=1b=2", latin1
    assert_equal Encoding::UTF_8, latin1.encoding
    assert_same serializer, serializer.append_pair("c", "3")
    assert_equal "é=1b=2&c=3", latin1
    utf16 = "é=1".encode("UTF-16LE")
    U::FormUrlencoded::Serializer.for_suffix(utf16, 6).append_pair("b", "2")

    assert_equal "é=1b=2", utf16
  end

  def test_clear_cuts_at_the_character_a_start_in_another_encoding_names
    latin1 = "?é".encode("ISO-8859-1")
    serializer = U::FormUrlencoded::Serializer.for_suffix(latin1, 2).append_pair("a", "1")

    assert_equal "?éa=1", latin1
    assert_same serializer, serializer.clear
    assert_equal "?é", latin1
  end

  def test_a_start_inside_a_character_of_another_encoding_raises_encoding_error_and_leaves_the_target
    utf16 = "é=1".encode("UTF-16LE")
    serializer = U::FormUrlencoded::Serializer.for_suffix(utf16, 1)

    assert_raises(EncodingError) { serializer.append_pair("b", "2") }
    assert_equal "é=1".encode("UTF-16LE"), utf16
    assert_equal Encoding::UTF_16LE, utf16.encoding
  end

  def test_a_target_that_is_not_valid_text_raises_encoding_error_and_stays_as_it_was
    broken = +"a=\xFF"

    assert_raises(EncodingError) { U::FormUrlencoded::Serializer.new(broken).append_pair("b", "2") }
    assert_equal "a=\xFF".b, broken.b
  end

  def test_clear_after_appends_cuts_at_the_start_and_a_start_inside_a_character_is_refused
    target = +"?é"
    serializer = U::FormUrlencoded::Serializer.for_suffix(target, 1).append_pair("a", "1")

    assert_equal "?é&a=1", target
    assert_same serializer, serializer.clear
    assert_equal "?", target
    inside = +"é"
    error = assert_raises(ArgumentError) { U::FormUrlencoded::Serializer.for_suffix(inside, 1).clear }

    assert_equal "assertion failed: self.is_char_boundary(new_len)", error.message
    assert_equal "é", inside
  end

  def test_for_suffix_keeps_the_prefix
    target = +"?"
    U::FormUrlencoded::Serializer.for_suffix(target, 1).append_pair("q", "1").append_key_only("flag").clear
      .append_pair("r", "2")

    assert_equal "?r=2", target
  end

  # form_urlencoded clamps a start past the end to the target's length,
  # once, and its serializer keeps that start. A Ruby caller can lengthen
  # the String afterwards, which Rust's borrow rules out; the start stays.
  def test_for_suffix_takes_a_start_past_the_end_as_the_end_and_keeps_it
    target = +"ab"
    serializer = U::FormUrlencoded::Serializer.for_suffix(target, 3).append_pair("q", "1")

    assert_equal "abq=1", target
    target.replace("abcd")
    serializer.clear

    assert_equal "ab", target
  end

  def test_a_url_query_serializer_keeps_the_fragment_and_finishes_with_the_url
    target = url("https://example.net/?lang=fr#nav")
    serializer = target.query_pairs_mut.extend_keys_only(%w[a b])

    assert_equal "https://example.net/?lang=fr&a&b#nav", target.as_str
    assert_same target, serializer.finish
    target.query_pairs_mut.clear

    assert_equal "https://example.net/?#nav", target.as_str
  end

  def test_a_serializers_encodings_are_computed_first_in_form_urlencodeds_order
    seen = []
    encoding = lambda { |text|
      seen << text
      text.upcase
    }
    target = url("http://x/#f")
    target.query_pairs_mut.encoding_override(encoding).extend_pairs({ "a" => "b", "c" => "d" })

    assert_equal %w[a b c d], seen
    assert_equal "http://x/?A=B&C=D#f", target.as_str
    error = assert_raises(RuntimeError) do
      target.query_pairs_mut.encoding_override(-> (_) { raise "boom" }).append_pair("e", "f")
    end
    assert_equal "boom", error.message
    assert_equal "http://x/?A=B&C=D#f", target.as_str
  end

  # form_urlencoded 1.2.3 calls an encoding override with the &str it
  # serializes (src/lib.rs:383-392), so the override gets UTF-8 text, and a
  # name or value that is not text never reaches it.
  def test_an_encoding_override_gets_each_name_and_value_as_utf8_text
    seen = []
    bytes = lambda { |text|
      seen << text
      text.b
    }

    assert_equal "q=%C3%A9", U::FormUrlencoded::Serializer.new(+"").encoding_override(bytes)
      .append_pair("q", "é".encode("ISO-8859-1")).finish
    assert_equal ["q", "é"], seen
    assert_equal [Encoding::UTF_8, Encoding::UTF_8], seen.map(&:encoding)
    seen.clear
    text = Class.new { def to_str = "v" }.new
    target = url("http://x/")
    target.query_pairs_mut.encoding_override(bytes).append_pair("k", text).append_key_only(text)

    assert_equal "http://x/?k=v&v", target.as_str
    assert_equal [String, String, String], seen.map(&:class)
  end

  def test_a_name_or_value_that_is_not_text_never_reaches_an_encoding_override
    seen = []
    bytes = lambda { |text|
      seen << text
      text.b
    }
    calls = {
      "append_pair" => -> (serializer, value) { serializer.append_pair("q", value) },
      "append_key_only" => -> (serializer, value) { serializer.append_key_only(value) },
      "extend_pairs" => -> (serializer, value) { serializer.extend_pairs([["a", "1"], ["q", value]]) },
      "extend_keys_only" => -> (serializer, value) { serializer.extend_keys_only(["a", value]) },
    }
    calls.each do |name, call|
      { nil => TypeError, :a => TypeError, 1 => TypeError, "\xFF".b => EncodingError }.each do |value, error|
        target = +"a=1"
        serializer = U::FormUrlencoded::Serializer.new(target).encoding_override(bytes)
        assert_raises(error, "#{name}(#{value.inspect})") { call.call(serializer, value) }

        assert_empty seen, "#{name}(#{value.inspect})"
        assert_equal "a=1", target
      end
    end
  end

  def test_query_pairs_mut_gives_the_url_a_query_as_url_does
    target = url("http://a/b#f")

    assert_same target, target.query_pairs_mut.finish
    assert_equal "http://a/b?#f", target.as_str
    assert_equal "", target.query
  end

  def test_a_suffix_inside_a_character_is_refused_only_where_clear_would_panic
    target = +"é"
    serializer = U::FormUrlencoded::Serializer.for_suffix(target, 1).append_pair("q", "1")

    assert_equal "é&q=1", target
    error = assert_raises(ArgumentError) { serializer.clear }

    assert_equal "assertion failed: self.is_char_boundary(new_len)", error.message
    assert_equal "é&q=1", target
    target = +"é"
    serializer = U::FormUrlencoded::Serializer.for_suffix(target, 2)
    target.replace("aé")
    assert_raises(ArgumentError) { serializer.clear }
  end

  def test_path_segments_mut_with_a_block_drops_the_guard_when_the_block_ends
    target = url("https://github.com/servo/rust-url/")
    kept = nil
    result = target.path_segments_mut do |segments|
      kept = segments
      segments.pop_if_empty.push("pulls")
      :done
    end

    assert_equal :done, result
    assert_equal "https://github.com/servo/rust-url/pulls", target.as_str
    [
      -> { kept.clear },
      -> { kept.pop_if_empty },
      -> { kept.pop },
      -> { kept.push("x") },
      -> { kept.extend(["x"]) },
      -> { kept.debug },
].each do |call|
      error = assert_raises(IOError) { call.call }

      assert_equal "PathSegmentsMut dropped at the end of Url#path_segments_mut's block", error.message
    end
    assert_equal "https://github.com/servo/rust-url/pulls", target.as_str
    assert_raises(RuntimeError) do
      target.path_segments_mut do |segments|
        kept = segments
        raise "boom"
      end
    end
    assert_raises(IOError) { kept.pop }
    assert_raises(U::Error) { url("mailto:a@b").path_segments_mut { flunk "the block runs" } }
  end

  def test_path_segments_mut_with_a_block_drops_the_guard_on_break_and_throw
    target = url("https://example.com/a")
    kept = nil
    result = target.path_segments_mut do |segments|
      kept = segments
      segments.push("b")
      break :broken
    end

    assert_equal :broken, result
    assert_raises(IOError) { kept.push("c") }
    caught = catch(:out) do
      target.path_segments_mut do |segments|
        kept = segments
        segments.push("c")
        throw :out, :thrown
      end
    end

    assert_equal :thrown, caught
    assert_raises(IOError) { kept.debug }
    assert_equal "https://example.com/a/b/c", target.as_str
  end

  def test_query_pairs_mut_with_a_block_drops_the_serializer_on_break_and_throw
    target = url("https://example.net/#nav")
    kept = nil
    result = target.query_pairs_mut do |query|
      kept = query
      query.append_pair("a", "1")
      break :broken
    end

    assert_equal :broken, result
    assert_raises(IOError) { kept.append_pair("x", "y") }
    caught = catch(:out) do
      target.query_pairs_mut do |query|
        kept = query
        query.append_pair("b", "2")
        throw :out, :thrown
      end
    end

    assert_equal :thrown, caught
    assert_raises(IOError) { kept.finish }
    assert_equal "https://example.net/?a=1&b=2#nav", target.as_str
  end

  def test_query_pairs_mut_with_a_block_drops_the_serializer_when_the_block_ends
    target = url("https://example.net/?lang=fr#nav")
    kept = nil
    result = target.query_pairs_mut do |query|
      kept = query
      query.append_pair("foo", "bar")
      :done
    end

    assert_equal :done, result
    assert_equal "https://example.net/?lang=fr&foo=bar#nav", target.as_str
    [-> { kept.append_pair("a", "b") }, -> { kept.clear }, -> { kept.finish }, -> { kept.encoding_override(nil) }]
      .each do |call|
        error = assert_raises(IOError) { call.call }

        assert_equal "url::form_urlencoded::Serializer dropped at the end of Url#query_pairs_mut's block", error.message
    end
    assert_same target, target.query_pairs_mut(&:finish)
    assert_equal "https://example.net/?lang=fr&foo=bar#nav", target.as_str
  end

  def test_path_segments_mut_debug_is_the_guards_debug_text
    fresh = 'PathSegmentsMut { url: Url { scheme: "https", cannot_be_a_base: false, username: "", password: None, ' \
      'host: Some(Domain("example.com")), port: None, path: "/a", query: None, fragment: None }, ' \
      'after_first_slash: 20, after_path: "", old_after_path_position: 21 }'
    pushed = fresh.sub('path: "/a"', 'path: "/a/d"')
    target = url("https://example.com/a")
    target.path_segments_mut do |segments|
      assert_equal fresh, segments.debug
      segments.push("d")

      assert_equal pushed, segments.debug
    end
    segments = url("https://example.com/a").path_segments_mut

    assert_equal fresh, segments.debug
    assert_equal pushed, segments.push("d").debug
  end

  def test_path_segments_mut_debug_refuses_where_urls_debug_would_panic_with_its_text
    [
      ["https://example.com/a?b", [], "start byte index 22 is out of bounds for string of length 21"],
      ["https://example.com/abc?q", [:pop], "end byte index 23 is out of bounds for string of length 20"],
      ["https://example.com/abc#f", [:clear], "end byte index 23 is out of bounds for string of length 20"],
      ["https://example.com/a#c", [], "start byte index 22 is out of bounds for string of length 21"],
      ["https://example.com/a?b#c", [[:push, "x"]], "start byte index 24 is out of bounds for string of length 23"],
      ["https://example.com/a?bcd#e", [[:push, "x"]], "end byte index 25 is out of bounds for string of length 23"],
    ].each do |input, calls, message|
      segments = url(input).path_segments_mut
      calls.each { |call| segments.public_send(*call) }
      error = nil
      _, err = capture_subprocess_io { error = assert_raises(ArgumentError) { segments.debug } }

      assert_equal message, error.message, input
      assert_empty err, "#{input}: no panic reaches Rust's panic hook"
    end
  end

  def test_path_segments_mut_debug_answers_urls_wrong_bytes_where_it_would_not_panic
    segments = url("https://example.com/a?b").path_segments_mut.push("xyz")
    text = nil
    _, err = capture_subprocess_io { text = segments.debug }

    assert_equal 'PathSegmentsMut { url: Url { scheme: "https", cannot_be_a_base: false, username: "", password: None, ' \
      'host: Some(Domain("example.com")), port: None, path: "/a", query: Some("xyz"), fragment: None }, ' \
      'after_first_slash: 20, after_path: "?b", old_after_path_position: 21 }', text
    assert_empty err
  end

  def test_path_segments_mut_debug_keeps_copies_of_the_segments_it_was_given
    target = url("https://example.com/a")
    segment = +"b"
    segments = [+"c", +"d"]
    guard = target.path_segments_mut.push(segment).extend(segments)
    expected = guard.debug
    segment << "changed"
    segments[0] << "changed"
    segments << "e"

    assert_equal "https://example.com/a/b/c/d", target.as_str
    assert_equal expected, guard.debug
    assert_includes expected, 'path: "/a/b/c/d"'
  end

  # url 2.5.9 src/path_segments.rs:166-173: `push` takes the `&str`, which the
  # Ruby side reads through `to_str`; the record `debug` replays must hold
  # that String, as it holds the String of a String argument.
  def test_path_segments_mut_push_records_a_plain_object_that_answers_to_str
    assert_push_records_the_string_to_str_answered(Class.new { def to_str = "c" }.new)
  end

  # A Struct answers `map`, so a record that tells Strings from Arrays by
  # their methods takes it for the segments of an `extend`.
  def test_path_segments_mut_push_records_a_struct_that_answers_to_str
    assert_push_records_the_string_to_str_answered(Struct.new(:left) { def to_str = "c" }.new("x"))
  end

  def assert_push_records_the_string_to_str_answered(segment)
    expected = url("https://example.com/a").path_segments_mut.push("b").push("c").debug
    target = url("https://example.com/a")
    segments = target.path_segments_mut.push("b")

    assert_same segments, segments.push(segment)
    assert_equal "https://example.com/a/b/c", target.as_str
    assert_equal expected, segments.debug
  end

  # url 2.5.9's PathSegmentsMut and UrlQuery derive only Debug
  # (src/path_segments.rs:41, src/lib.rs:3194) and form_urlencoded 1.2.3's
  # Serializer derives nothing (src/lib.rs:174-180), so a Rust caller can
  # copy none of them, and a copy would share the original's state: its
  # recorded operations, or its target after a finish.
  def test_path_segments_mut_url_query_and_serializer_refuse_a_copy
    target = url("https://example.com/a")
    {
      target.path_segments_mut => "url's PathSegmentsMut is not Clone",
      U::UrlQuery.__send__(:new, target) => "url's UrlQuery is not Clone",
      target.query_pairs_mut => "form_urlencoded's Serializer is not Clone",
      U::FormUrlencoded::Serializer.new(+"") => "form_urlencoded's Serializer is not Clone",
    }.each do |value, reason|
      expected = "can't copy #{value.class}: #{reason}"

      assert_equal expected, assert_raises(TypeError) { value.dup }.message
      assert_equal expected, assert_raises(TypeError) { value.clone }.message
      assert_raises(TypeError) { Marshal.dump(value) }
    end
  end

  def test_path_segments_mut_returns_itself
    target = url("https://github.com/servo/rust-url/")
    segments = target.path_segments_mut

    assert_same segments, segments.pop_if_empty.push("pulls")
    assert_equal "https://github.com/servo/rust-url/pulls", target.as_str
    segments.clear.extend(%w[a b])

    assert_equal "https://github.com/a/b", target.as_str
  end

  # url 2.5.9 src/path_segments.rs:138-146: pop_if_empty pops only an empty
  # last segment, so a path whose last segment holds text stays as it is.
  def test_pop_if_empty_leaves_a_last_segment_that_holds_text
    target = url("https://a/b/c")
    target.path_segments_mut.pop_if_empty

    assert_equal "https://a/b/c", target.as_str
  end

  def test_path_segments_and_query_pairs_keep_what_they_read
    target = url("https://example.com/a/b?x=1")
    segments = target.path_segments
    pairs = target.query_pairs
    target.set_path("/c")
    target.set_query(nil)

    assert_equal %w[a b], segments.to_a
    assert_instance_of U::FormUrlencoded::Parse, pairs
    assert_equal [%w[x 1]], pairs.to_a
  end

  # form_urlencoded's Parse has an inherent method, into_owned
  # (src/lib.rs:95-100), so it is a subclass of Enumerator, as the
  # translation table's row for such an iterator type has it, with peek,
  # rewind, and StopIteration. Its next moves the iterator as Rust's does,
  # and Parse is Copy, so a walk with each goes over a copy from where next
  # stands, as a Rust for loop over a Copy iterator does, and leaves it there.
  def test_parse_is_an_enumerator_whose_next_moves_where_each_starts
    pairs = U::FormUrlencoded.parse("a=1&&b=2&c")

    assert_kind_of Enumerator, pairs
    assert_equal [%w[a 1], %w[b 2], ["c", ""]], pairs.to_a
    assert_equal %w[a 1], pairs.next
    assert_equal [%w[b 2], ["c", ""]], pairs.to_a
    assert_equal [%w[b 2], ["c", ""]], pairs.to_a
    assert_equal %w[b 2], pairs.peek
    assert_equal [%w[b 2], ["c", ""]], pairs.to_a
    assert_equal [[%w[b 2], 0], [["c", ""], 1]], pairs.each_with_index.to_a
    assert_equal %w[b 2], pairs.next
    assert_equal [["c", ""]], pairs.next_values
    assert_raises(StopIteration) { pairs.next }
    assert_raises(StopIteration) { pairs.peek }
    assert_empty pairs.to_a
    pairs.rewind

    assert_equal [%w[a 1]], pairs.peek_values
    assert_equal %w[a 1], pairs.next
  end

  # Parse is Copy, so a copy starts where the original stands and moves
  # apart from it.
  def test_a_parse_copies_where_it_stands
    pairs = U::FormUrlencoded.parse("a=1&b=2&c=3")
    pairs.next
    copy = pairs.dup

    assert_equal %w[b 2], copy.next
    assert_equal [[%w[c 3], 0]], copy.each_with_index.to_a
    assert_equal %w[b 2], pairs.peek
    clone = pairs.clone

    assert_equal [%w[b 2], %w[c 3]], clone.to_a
    assert_equal %w[b 2], clone.next
    assert_equal %w[b 2], pairs.next
    assert_equal [%w[c 3]], pairs.to_a
  end

  def test_parse_into_owned_enumerates_the_pairs_from_where_the_parse_stands
    pairs = U::FormUrlencoded.parse("a=1&b=%C3%A9&c=3")
    pairs.next
    owned = pairs.into_owned

    assert_instance_of U::FormUrlencoded::ParseIntoOwned, owned
    assert_kind_of Enumerator, owned
    assert_equal [%w[b é], %w[c 3]], owned.to_a
    assert_equal [%w[b é], %w[c 3]], owned.to_a
    assert_equal %w[b é], owned.next
    assert_equal %w[b é], pairs.peek
    assert_equal [%w[b é], %w[c 3]], pairs.into_owned.to_a
    assert_equal %w[b é], pairs.next
    assert_equal [%w[c 3]], pairs.into_owned.to_a
    name, = owned.first

    refute_predicate name, :frozen?
  end

  # form_urlencoded 1.2.3's ParseIntoOwned derives nothing (src/lib.rs:102-104),
  # so neither Copy nor Clone gives a Rust caller a copy of one, and
  # the translation table's row for such a value has dup and clone raise.
  def test_parse_into_owned_refuses_a_copy
    owned = U::FormUrlencoded.parse("a=1&b=2").into_owned

    assert_raises(TypeError) { owned.dup }
    assert_raises(TypeError) { owned.clone }
    assert_equal %w[a 1], owned.next
  end

  # ByteSerialize derives Debug and overrides size_hint (src/lib.rs:126,
  # :165-171), so it is a subclass of Enumerator too. It is neither Copy
  # nor Clone, so each walks the iterator itself, as a Rust for loop takes
  # it, and leaves it at the end, and a copy is refused. debug and size_hint
  # describe it where it stands; rewind starts a new byte_serialize over the
  # same input, as a Rust caller would.
  def test_byte_serialize_is_an_enumerator_with_urls_debug_and_size_hint
    chunks = U::FormUrlencoded.byte_serialize("a b")

    assert_kind_of Enumerator, chunks
    assert_equal "ByteSerialize { bytes: [97, 32, 98] }", chunks.debug
    assert_equal [1, 3], chunks.size_hint
    assert_equal "a", chunks.next
    assert_equal "ByteSerialize { bytes: [32, 98] }", chunks.debug
    assert_equal [1, 2], chunks.size_hint
    assert_equal "+", chunks.peek
    assert_equal %w[+ b], chunks.to_a
    assert_raises(StopIteration) { chunks.next }
    assert_equal "ByteSerialize { bytes: [] }", chunks.debug
    assert_equal [0, 0], chunks.size_hint
    assert_empty chunks.to_a
    chunks.rewind

    assert_equal ["a"], chunks.next_values
    assert_equal ["+"], chunks.peek_values
    assert_equal [["+", 0], ["b", 1]], chunks.each_with_index.to_a
    assert_raises(TypeError) { chunks.dup }
    assert_raises(TypeError) { chunks.clone }
    assert_raises(TypeError) { U::FormUrlencoded.byte_serialize("x").dup }
  end

  # Ruby's peek leaves an Enumerator where it stood, and form_urlencoded's
  # ByteSerialize has no peek, so a peeked slice is still to come:
  # size_hint and debug describe the iterator before it
  # (form_urlencoded 1.2.3 src/lib.rs:126, :165-171).
  def test_byte_serialize_size_hint_and_debug_count_a_peeked_slice
    chunks = U::FormUrlencoded.byte_serialize("a b")

    assert_equal "a", chunks.peek
    assert_equal [1, 3], chunks.size_hint
    assert_equal "ByteSerialize { bytes: [97, 32, 98] }", chunks.debug
    assert_equal "a", chunks.next
    assert_equal "+", chunks.peek
    assert_equal [1, 2], chunks.size_hint
    assert_equal "ByteSerialize { bytes: [32, 98] }", chunks.debug
    assert_equal "+", chunks.next
    assert_equal "b", chunks.peek
    assert_equal [1, 1], chunks.size_hint
    assert_equal "ByteSerialize { bytes: [98] }", chunks.debug
    assert_equal "b", chunks.next
    assert_raises(StopIteration) { chunks.peek }
    assert_equal [0, 0], chunks.size_hint
    assert_equal "ByteSerialize { bytes: [] }", chunks.debug
  end

  def test_byte_serialize_reads_a_copy_of_its_input
    input = +"a b"
    chunks = U::FormUrlencoded.byte_serialize(input)
    input << "&"

    assert_equal %w[a + b], chunks.to_a
    assert_raises(TypeError) { U::FormUrlencoded.byte_serialize(nil) }
  end

  def test_host_to_owned_answers_the_host_itself
    ["example.com", "1.2.3.4", "[::1]"].each do |input|
      host = U::Host.parse(input)

      assert_same host, host.to_owned
    end
    domain = U::Host::Domain.new("a")

    assert_same domain, domain.to_owned
  end

  def test_form_urlencoded_parse_and_byte_serialize_take_bytes
    assert_equal [["�", "1"]], U::FormUrlencoded.parse("%FF=1").to_a
    assert_equal [["�", ""]], U::FormUrlencoded.parse("\xFF".b).to_a
    assert_equal "%FF", U::FormUrlencoded.byte_serialize("\xFF".b).to_a.join
    assert_equal %w[bar + %26 + baz], U::FormUrlencoded.byte_serialize("bar & baz").to_a
  end

  # form_urlencoded's extend_pairs and url's parse_with_params take items
  # that are `Borrow<(K, V)>` (fu src/lib.rs:281-302, src/lib.rs:370-384),
  # so a Rust caller cannot pass a triple or a single. Ruby's own pair
  # conversion, Array#to_h, refuses those shapes with ArgumentError and
  # TypeError, naming the item's index, and so does the gem, before it
  # writes anything.
  def test_an_item_that_is_not_a_pair_is_refused_before_anything_is_written
    target = +"x=1"
    serializer = U::FormUrlencoded::Serializer.new(target)

    error = assert_raises(ArgumentError) { serializer.extend_pairs([%w[a 1], %w[b 2 3]]) }
    assert_equal "wrong array length at 1 (expected 2, was 3)", error.message
    error = assert_raises(ArgumentError) { serializer.extend_pairs([["a"]]) }
    assert_equal "wrong array length at 0 (expected 2, was 1)", error.message
    error = assert_raises(TypeError) { serializer.extend_pairs(["ab"]) }
    assert_equal "wrong element type String at 0 (expected array)", error.message
    error = assert_raises(TypeError) { serializer.extend_pairs([nil]) }
    assert_equal "wrong element type NilClass at 0 (expected array)", error.message
    assert_equal "x=1", target
    assert_equal "x=1&a=1", serializer.extend_pairs([%w[a 1]]).finish
    error = assert_raises(ArgumentError) { Url.parse_with_params("https://example.com/", [%w[a 1 2]]) }
    assert_equal "wrong array length at 0 (expected 2, was 3)", error.message
    assert_raises(U::ParseError::RelativeUrlWithoutBase) { Url.parse_with_params("x", [%w[a 1 2]]) }
  end

  def test_parse_with_params_takes_any_enumerable_of_pairs
    assert_equal "https://example.net/?a=1&b=2", Url.parse_with_params("https://example.net", { "a" => "1", "b" => "2" }).as_str
    assert_equal "https://example.net/?a=1", Url.parse_with_params("https://example.net", [%w[a 1]].each).as_str
  end

  # url parses the input first and reads `iter` only when that succeeds
  # (url 2.5.9 src/lib.rs:377-384), so a failed parse leaves it untouched.
  def test_parse_with_params_reads_the_pairs_only_after_the_parse_succeeds
    reads = 0
    pairs = Object.new
    pairs.define_singleton_method(:each) do |&block|
      reads += 1
      [%w[a 1]].each(&block)
    end

    assert_raises(U::ParseError::RelativeUrlWithoutBase) { Url.parse_with_params("/relative", pairs) }
    assert_equal 0, reads
    assert_equal "https://example.net/?a=1", Url.parse_with_params("https://example.net", pairs).as_str
    assert_equal 1, reads
  end

  def test_parse_with_params_raises_the_parse_error_before_a_pair_that_is_not_text
    assert_raises(U::ParseError::RelativeUrlWithoutBase) { Url.parse_with_params("/relative", [[:a, 1]]) }
    assert_raises(TypeError) { Url.parse_with_params("https://example.net", [[:a, 1]]) }
  end

  def test_from_str_and_try_from_are_parse
    assert_equal url("https://example.net/"), Url.from_str("https://example.net")
    assert_equal url("https://example.net/"), Url.try_from("https://example.net")
    assert_raises(U::ParseError::RelativeUrlWithoutBase) { Url.try_from("x") }
  end

  def test_from_file_path_takes_to_path
    path, expected = Gem.win_platform? ? ["C:/tmp/a b", "file:///C:/tmp/a%20b"] : ["/tmp/a b", "file:///tmp/a%20b"]

    assert_equal expected, Url.from_file_path(Pathname.new(path)).as_str
    assert_raises(TypeError) { Url.from_file_path(42) }
  end

  def test_set_ip_host_takes_an_ipaddr
    target = url("http://example.com/")

    assert_raises(TypeError) { target.set_ip_host("127.0.0.1") }
    target.set_ip_host(IPAddr.new("10.0.0.1"))

    assert_equal "http://10.0.0.1/", target.as_str
  end

  def test_socket_addrs_resolves_the_url_as_it_was_when_called
    target = url("custom://127.0.0.1/")
    addresses = target.socket_addrs do
      target.set_port(80)
      9743
    end

    assert_equal 9743, addresses.first.ip_port
    assert_equal "custom://127.0.0.1:80/", target.as_str
  end

  # url 2.5.9 src/lib.rs:1339-1342: `default_port_number` is a required
  # `impl Fn() -> Option<u16>`; the closure row of translation.md makes it a
  # callable or a block, exactly one of them.
  def test_socket_addrs_takes_a_callable
    target = url("custom://127.0.0.1/")

    assert_equal 9743, target.socket_addrs(-> { 9743 }).first.ip_port
    assert_equal 9744, target.socket_addrs(Struct.new(:port) { def call = port }.new(9744)).first.ip_port
    assert_equal 443, url("https://127.0.0.1/").socket_addrs(-> { raise "not asked" }).first.ip_port
  end

  def test_socket_addrs_takes_a_block
    assert_equal 9743, url("custom://127.0.0.1/").socket_addrs { 9743 }.first.ip_port
  end

  def test_socket_addrs_refuses_a_callable_and_a_block_together
    error = assert_raises(ArgumentError) { url("https://127.0.0.1/").socket_addrs(-> { 80 }) { 81 } }

    assert_equal "give a default_port_number or a block, not both", error.message
  end

  def test_socket_addrs_refuses_neither_a_callable_nor_a_block
    error = assert_raises(ArgumentError) { url("https://127.0.0.1/").socket_addrs }

    assert_equal "give a default_port_number or a block", error.message
  end

  def test_socket_addrs_refuses_an_argument_that_is_not_callable
    error = assert_raises(TypeError) { url("https://127.0.0.1/").socket_addrs(9743) }

    assert_equal "wrong argument type Integer (expected a callable)", error.message
    assert_raises(ArgumentError) { url("https://127.0.0.1/").socket_addrs(nil) }
  end

  def test_socket_addrs_errors
    error = assert_raises(IOError) { url("data:text/plain,hi").socket_addrs { nil } }

    assert_equal "No host name in the URL", error.message
    error = assert_raises(IOError) { url("custom://127.0.0.1/").socket_addrs { nil } }
    assert_equal "No port number in the URL", error.message
    assert_raises(IOError) { url("http://does-not-exist.invalid/").socket_addrs { nil } }
  end
end
