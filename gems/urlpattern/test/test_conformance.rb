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
# does, with the crate's <tt>quirks</tt> functions that turn its pattern into
# an init and its input into a match input.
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

  # The crate's matching steps, from <tt>quirks::process_match_input</tt>
  # to the comparison of its <tt>Inputs</tt>.
  private def check_matching(pattern, data)
    inputs = data.fetch("inputs", [])
    given = [string_or_init(inputs.fetch(0, {})), inputs[1]]
    expected = data["expected_match"]
    processed = processed_input(*given)
    return assert_equal("error", expected, "the input should have failed") if processed == :refused

    refute_equal "error", expected, "the input should have failed"
    return assert_nil(expected, "the input cannot match") if processed.nil?

    match_input, actual_inputs = processed
    check_result(pattern, match_input, expected, data.fetch("exactly_empty_components", []))
    check_inputs(expected, given, actual_inputs) if expected
  end

  # What <tt>quirks::process_match_input</tt> answers, or :refused where it
  # answers an error.
  private def processed_input(input, base)
    Quirks.process_match_input(input, base)
  rescue Error
    :refused
  end

  # The crate's comparison of the inputs it was given with those the case
  # expects, or with those the case gave where it expects none.
  private def check_inputs(expected, given, actual)
    wanted = expected["inputs"]
    wanted = wanted ? [string_or_init(wanted.fetch(0)), wanted[1]] : given
    assert_equal wanted, actual, "expected inputs to be identical"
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
