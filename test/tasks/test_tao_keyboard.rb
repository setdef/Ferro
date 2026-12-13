# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require_relative "../../tasks/tao_keyboard"

# The generator for ferro-tao's keyboard constants, and the files it wrote.
class TestTaoKeyboard < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  SOURCE = <<~RUST
    use std::fmt;

    #[non_exhaustive]
    pub enum KeyCode {
      /// This variant is used when the key cannot be translated.
      Unidentified(NativeKeyCode),
      /// <kbd>`</kbd> on a US keyboard.
      Backquote,
      // const LSHIFT = 0b010 << 0;

      F35,
    }

    pub enum Key<'a> {
      Character(&'a str),
      Alt,
    }
  RUST

  def test_unit_variants_keep_their_order_and_the_enums_lines
    assert_equal [%w[Backquote F35], 4..12], TaoKeyboard.variants(SOURCE, "KeyCode")
    assert_equal [%w[Alt], 14..17], TaoKeyboard.variants(SOURCE, "Key")
  end

  def test_an_unknown_line_or_enum_is_refused
    assert_raises(RuntimeError) { TaoKeyboard.variants(SOURCE, "KeyLocation") }
    assert_raises(RuntimeError) { TaoKeyboard.variants("pub enum KeyCode {\n  A = 1,\n}\n", "KeyCode") }
    assert_raises(RuntimeError) { TaoKeyboard.variants("pub enum KeyCode {\n  A,\n", "KeyCode") }
  end

  # The signatures link tao's documentation instead of copying its
  # variant docs, which tao carries under the W3C's license.
  def test_each_constant_is_a_value_and_its_signature_links_taos_docs
    names, lines = TaoKeyboard.variants(SOURCE, "KeyCode")

    assert_includes TaoKeyboard.render("KeyCode", names, lines, "0.38.0"),
      "      Backquote = Value.__send__(:new, :Backquote)\n\n      F35 = Value.__send__(:new, :F35)\n"
    sig = TaoKeyboard.render_sig("KeyCode", names, lines, "0.38.0")
    assert_includes sig, "      # tao's `KeyCode::F35`\n      # ([docs](https://docs.rs/tao/0.38.0/tao/keyboard/enum.KeyCode.html#variant.F35)).\n" \
      "      F35: KeyCode\n"
    assert_includes sig, "src/keyboard.rs:4-12"
    refute_includes sig, "US keyboard"
  end

  def test_the_committed_files_are_what_the_generator_writes
    TaoKeyboard.files(ROOT).each do |path, text|
      assert_equal text, File.read(File.join(ROOT, path)), "#{path} is stale: run bundle exec rake codes:tao"
    end
  end
end
