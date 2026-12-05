# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A class method that makes a new value answers an instance of its receiver,
# as Class#new does (docs/contributors/design/translation.md, "A class
# method that makes a value").
class TestClipboardSubclass < Minitest::Test
  include ClipboardSuite

  class Named < Ferro::Arboard::Clipboard
  end

  def test_new_on_a_named_subclass_answers_an_instance_of_it
    assert_instance_of Named, Named.new
  end

  def test_new_on_an_anonymous_subclass_answers_an_instance_of_it
    subclass = Class.new(Ferro::Arboard::Clipboard)

    assert_instance_of subclass, subclass.new
  end

  def test_new_on_the_class_itself_answers_an_instance_of_it
    assert_instance_of Ferro::Arboard::Clipboard, Ferro::Arboard::Clipboard.new
  end

  def test_an_instance_of_a_subclass_reads_and_writes_the_clipboard
    subclass = Class.new(Ferro::Arboard::Clipboard)
    own = subclass.new

    own.set_text("from a subclass")

    assert_equal "from a subclass", own.get_text
  end
end
