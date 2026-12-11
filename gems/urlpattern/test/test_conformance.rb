# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The crate's own test cases, which it takes from the URLPattern standard's
# web platform tests: urlpattern 0.6.0's
# <tt>src/testdata/urlpatterntestdata.json</tt>, read from the crate's
# source in Cargo's registry, as the crate's <tt>test_cases</tt>
# (<tt>src/lib.rs:872-1033</tt>) reads it. Each case runs as that test
# does: the crate's <tt>quirks::process_construct_pattern_input</tt> turns
# its pattern into an init, and Ruby's counterpart of
# <tt>quirks::process_match_input</tt> its input into a match input.
class TestConformance < Minitest::Test
  include UrlpatternSuite

  Quirks = Ferro::Urlpattern::Quirks
  FIELDS = %i[protocol username password hostname port pathname search hash].freeze
  DATA = begin
    metadata, = Open3.capture2("cargo", "metadata", "--format-version", "1", "--locked", "--offline",
      "--manifest-path", File.join(ROOT, "Cargo.toml"))
    manifest = JSON.parse(metadata).fetch("packages").find { |package| package["name"] == "urlpattern" }.fetch("manifest_path")
    JSON.parse(File.read(File.join(File.dirname(manifest), "src", "testdata", "urlpatterntestdata.json")))
  end

  def test_the_crate_has_its_cases
    assert_operator DATA.size, :>, 300
  end

  DATA.each_with_index do |data, index|
    define_method(:"test_case_#{index}") { run_case(data) } unless data["skip"]
  end

  private def init_of(hash)
    keys = hash.transform_keys { |key| (key == "baseURL") ? :base_url : key.to_sym }
    keys[:base_url] &&= Ferro::Url::Url.parse(keys[:base_url])
    init(**keys)
  end

  private def run_case(data)
    input, base, options = pattern_arguments(data)
    return if input == :unusable

    expected_obj = data["expected_obj"]
    pattern = built(input, base, options)
    return assert_equal("error", expected_obj, "the pattern should have failed to parse") if pattern.nil?

    refute_equal "error", expected_obj, "the pattern should have failed"
    check_fields(pattern, data, input, base)
    check_matching(pattern, data)
  end

  # The pattern, or nil where the crate refuses it.
  private def built(input, base, options)
    build(input, base, options)
  rescue Error
    nil
  end

  # The pattern, its base URL, and its options, from a case's "pattern".
  private def pattern_arguments(data)
    input = {}
    base = nil
    options = Options.default
    data.fetch("pattern").each_with_index do |element, index|
      if element.is_a?(Hash) && element.key?("ignoreCase")
        options = Options.new(regex_syntax: Ferro::Urlpattern::RegexSyntax.default, ignore_case: element["ignoreCase"])
      elsif index.zero?
        input = element
      elsif index == 1
        base = element if element.is_a?(String)
      elsif data["expected_obj"] == "error"
        return [:unusable]
      else
        flunk "a case with more than a pattern, a base URL, and options"
      end
    end
    [input, base, options]
  end

  private def build(input, base, options)
    Pattern.parse(Quirks.process_construct_pattern_input(string_or_init(input), base), options)
  end

  # A case's pattern or input, a string or a dictionary, as the crate's
  # test reads it into a <tt>quirks::StringOrInit</tt>. serde skips a key
  # that <tt>quirks::UrlPatternInit</tt> has no field for, and so does
  # this.
  private def string_or_init(value)
    return Quirks::StringOrInit::String.new(value) if value.is_a?(String)

    fields = Quirks::UrlPatternInit.members.to_h { |name| [name, value[(name == :base_url) ? "baseURL" : name.to_s]] }
    Quirks::StringOrInit::Init.new(Quirks::UrlPatternInit.new(**fields))
  end

  # The crate's field assertions (<tt>assert_field!</tt>).
  private def check_fields(pattern, data, input, base)
    expected_obj = data["expected_obj"] || {}
    empty = data.fetch("exactly_empty_components", [])
    FIELDS.each do |field|
      expected = expected_obj[field.to_s]
      expected ||= expected_pattern(field, input, base, empty)
      assert_equal expected, Pattern.public_send(field, pattern), "pattern for #{field} does not match"
    end
  end

  private def expected_pattern(field, input, base, empty)
    return "" if empty.include?(field.to_s)
    return input[field.to_s] if input.is_a?(Hash) && input[field.to_s]
    return "*" if input.is_a?(Hash) && given_before?(field, input)

    base = input["baseURL"] if input.is_a?(Hash) && input["baseURL"]
    return "*" unless base && !%i[username password].include?(field)

    from_base(Ferro::Url::Url.parse(base), field)
  end

  # Whether the init gives a field that the crate's pattern makes
  # <tt>field</tt> inherit "*" after (<tt>assert_field!</tt>).
  private def given_before?(field, input)
    earlier = {
hostname: %w[protocol],
port: %w[protocol hostname],
pathname: %w[protocol hostname port],
search: %w[protocol hostname port pathname],
hash: %w[protocol hostname port pathname search],
}
    earlier.fetch(field, []).any? { |name| input[name] }
  end

  # url::quirks's component of a URL, as the crate's test reads it.
  private def from_base(url, field)
    case field
    when :protocol then url.scheme
    when :hostname then url.host_str.to_s
    when :port then url.port.to_s
    when :pathname then url.path
    when :search then url.query.to_s
    when :hash then url.fragment.to_s
    end
  end

  private def check_matching(pattern, data)
    inputs = data.fetch("inputs", [])
    expected = data["expected_match"]
    match_input = refused_input(inputs.first, inputs[1])
    return assert_equal("error", expected) if match_input == :refused
    if expected == "error"
      assert_raises(Error) { pattern.test(match_input) }
      assert_raises(Error) { pattern.exec(match_input) }
    elsif match_input.nil?
      assert_nil expected
    else
      check_result(pattern, match_input, expected, data.fetch("exactly_empty_components", []))
    end
  end

  # The input, or :refused where the crate answers an error for it.
  private def refused_input(input, base)
    match_input_of(input, base)
  rescue Error
    :refused
  end

  # The crate's <tt>process_match_input</tt>: nil where the input cannot
  # match, and an error for an init with a base URL.
  private def match_input_of(input, base)
    case input
    when nil then Input::Init.new(Init.default)
    when String
      base_url = base && Ferro::Url::Url.parse(base)
      Input::Url.new(base_url ? base_url.join(input) : Ferro::Url::Url.parse(input))
    else
      raise Error::BaseUrlWithInit if base

      Input::Init.new(init_of(input))
    end
  rescue Ferro::Url::ParseError
    nil
  end

  private def check_result(pattern, match_input, expected, empty)
    assert_equal !expected.nil?, pattern.test(match_input), "pattern.test result is not correct"
    actual = pattern.exec(match_input)
    return assert_nil(actual) if expected.nil?

    refute_nil actual
    FIELDS.each do |field|
      part = expected[field.to_s]
      wanted = if part
        [part["input"], part["groups"]]
      else
        ["", empty.include?(field.to_s) ? {} : { "0" => "" }]
      end
      result = actual.to_h.fetch(field)
      assert_equal wanted, [result.input, result.groups], "pattern.exec result for #{field} is not correct"
    end
  end
end
