# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The Strings a caller gives the gem to read, at the whole of a Ruby's
# String length. Ruby 4.0 on Windows, where a C long is 32 bits, ends the
# process in some calls on a String of 2**31 - 1 bytes, its longest
# (test_longest_strings.rb), so each function that takes a String of any
# length is called with one of that length. Punycode.decode answers an
# Array with an item for each character, and Punycode.encode takes one, so
# both are left out: an Array of 2**31 - 1 Strings holds tens of
# gigabytes.
#
# The child holds one domain of lowercase letters, which idna passes
# through unchanged, and calls each function on it in turn, so that the
# tests pay for the domain once. A function that ends the process takes the
# calls after it with it, so the child prints the name of each call on
# standard error before it makes the call, and the failure shows the last
# name.
class TestLongestDomains < Minitest::Test
  include IdnaSuite

  # Each call is Ruby source whose value the child summarizes, by the
  # function it calls.
  CALLS = {
    "Idna.domain_to_ascii_cow" => "Ferro::Idna.domain_to_ascii_cow(domain, Ferro::Idna::AsciiDenyList::URL)",
    "Idna.domain_to_ascii_from_cow" => "Ferro::Idna.domain_to_ascii_from_cow(domain, Ferro::Idna::AsciiDenyList::URL)",
    "Idna.domain_to_ascii" => "Ferro::Idna.domain_to_ascii(domain)",
    "Idna.domain_to_ascii_strict" => "Ferro::Idna.domain_to_ascii_strict(domain)",
    "Idna.domain_to_unicode" => "Ferro::Idna.domain_to_unicode(domain)",
    "Config#to_ascii" => "config_class.default.to_ascii(domain)",
    "Config#to_unicode" => "config_class.default.to_unicode(domain)",
    "Uts46#to_ascii" => "uts46.to_ascii(domain, deny_list, hyphens, Ferro::Idna::Uts46::DnsLength::Ignore)",
    "Uts46#to_unicode" => "uts46.to_unicode(domain, deny_list, hyphens)",
    "Uts46#to_user_interface" => "uts46.to_user_interface(domain, deny_list, hyphens) { true }",
    "Uts46#process" => "uts46.process(domain, deny_list, hyphens, Ferro::Idna::Uts46::ErrorPolicy::MarkErrors, ->(*) { true }, +\"\", nil)",
    "Uts46.verify_dns_length" => "Ferro::Idna::Uts46.verify_dns_length(domain, false)",
    "Punycode.decode_to_string" => "Ferro::Idna::Punycode.decode_to_string(\"a\" * (size - 1) + \"-\")",
    "Punycode.encode_str" => "Ferro::Idna::Punycode.encode_str(domain)",
  }.freeze

  # What a child answers for each call: the class and size of what it
  # answers, or of what it raises.
  private def answers
    size = longest_string_size
    calls = CALLS.map { |name, call| "[#{name.dump}, -> { #{call} }]" }.join(",\n")
    in_long_child(<<~RUBY)
      size = #{size}
      domain = "a" * size
      config_class = Ferro::Idna.const_get(:Config)
      uts46 = Ferro::Idna::Uts46::Uts46.new
      deny_list = Ferro::Idna::AsciiDenyList::URL
      hyphens = Ferro::Idna::Uts46::Hyphens::Allow
      summary = lambda do |value|
        case value
        when String then ["String", value.bytesize]
        when Array then ["Array", value.map(&summary)]
        else [value.class.name]
        end
      end
      [#{calls}].to_h do |name, call|
        $stderr.puts("calling \#{name}")
        $stderr.flush
        answer = begin
          summary.call(call.call)
        rescue => error
          [error.class.name, error.message]
        end
        GC.start
        [name, answer]
      end
    RUBY
  end

  # Punycode.encode_str of a domain of lowercase letters writes the domain
  # and a hyphen, one byte more than the longest String of a Ruby whose
  # lengths are 32 bits, where rb_str_new raises ArgumentError for that
  # size, and nothing ends the process. A Ruby with wider lengths holds the
  # longer String.
  private def encode_str_answer(size)
    if size == (2 ** 31) - 1
      ["ArgumentError", "negative string size (or size too big)"]
    else
      ["String", size + 1]
    end
  end

  def test_every_function_that_takes_a_domain_answers_for_the_longest_one
    size = longest_string_size

    assert_equal(
      {
        "Idna.domain_to_ascii_cow" => ["String", size],
        "Idna.domain_to_ascii_from_cow" => ["String", size],
        "Idna.domain_to_ascii" => ["String", size],
        "Idna.domain_to_ascii_strict" => ["Ferro::Idna::Errors", "Errors"],
        "Idna.domain_to_unicode" => ["Array", [["String", size], ["NilClass"]]],
        "Config#to_ascii" => ["String", size],
        "Config#to_unicode" => ["Array", [["String", size], ["NilClass"]]],
        "Uts46#to_ascii" => ["String", size],
        "Uts46#to_unicode" => ["Array", [["String", size], ["NilClass"]]],
        "Uts46#to_user_interface" => ["Array", [["String", size], ["NilClass"]]],
        "Uts46#process" => ["Ferro::Idna::Uts46::ProcessingSuccess"],
        "Uts46.verify_dns_length" => ["FalseClass"],
        "Punycode.decode_to_string" => ["String", size - 1],
        "Punycode.encode_str" => encode_str_answer(size),
      },
      answers
    )
  end
end
