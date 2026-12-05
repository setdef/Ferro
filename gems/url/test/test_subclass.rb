# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A class method that makes a new value answers an instance of its receiver,
# as Class#new does (docs/contributors/design/translation.md, "A class
# method that makes a value").
class TestSubclass < Minitest::Test
  include UrlSuite

  class Named < Ferro::Url::Url
  end

  ABSOLUTE = File.expand_path("/a/b")

  # The class methods of Url that make a Url, each as the lambda that
  # calls it on the class it is given.
  CONSTRUCTORS = {
    parse: -> (k) { k.parse("https://example.com/a") },
    from_str: -> (k) { k.from_str("https://example.com/a") },
    try_from: -> (k) { k.try_from("https://example.com/a") },
    parse_with_params: -> (k) { k.parse_with_params("https://example.com/a", [%w[q 1]]) },
    from_file_path: -> (k) { k.from_file_path(ABSOLUTE) },
    from_directory_path: -> (k) { k.from_directory_path(ABSOLUTE) },
  }.freeze

  CONSTRUCTORS.each do |name, make|
    define_method(:"test_#{name}_on_a_named_subclass_answers_an_instance_of_it") do
      assert_instance_of Named, make.call(Named)
    end

    define_method(:"test_#{name}_on_an_anonymous_subclass_answers_an_instance_of_it") do
      subclass = Class.new(Url)

      assert_instance_of subclass, make.call(subclass)
    end

    define_method(:"test_#{name}_on_the_class_itself_answers_a_url") do
      assert_instance_of Url, make.call(Url)
    end
  end

  def test_an_instance_of_a_subclass_reads_and_changes_like_a_url
    url = Class.new(Url).parse("https://example.com/a?x=1")

    assert_equal "example.com", url.host_str
    assert_equal "https://example.com/a?x=1", url.as_str
  end

  def test_join_on_an_instance_of_a_subclass_answers_a_url
    # A value the crate computes from the instance answers the crate's type.
    assert_instance_of Url, Named.parse("https://example.com/a").join("b")
  end
end

# An instance of a subclass of a parse error variant, named or anonymous,
# shows the variant's Display text, as the variant's own instance does.
class TestParseErrorSubclass < Minitest::Test
  include UrlSuite

  VARIANTS = Ferro::Url::ParseError.constants
    .map { |name| Ferro::Url::ParseError.const_get(name) }
    .select { |value| value.is_a?(Class) }

  VARIANTS.each do |variant|
    define_method(:"test_#{variant.name.split('::').last.downcase}_subclass_instance_shows_the_variants_text") do
      [Class.new(variant), Class.new(variant) { def self.name = "NamedVariant" }].each do |subclass|
        error = subclass.new

        assert_equal variant.new.message, error.message
        assert_equal variant.new.debug, error.debug
      end
    end
  end
end
