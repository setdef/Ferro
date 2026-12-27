# frozen_string_literal: true

require "test_helper"
require_relative "../../tasks/keyboard_types_codes"

# The generator for ferro-global_hotkey's Code constants, and the file it
# wrote.
class TestKeyboardTypesCodes < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  SOURCE = <<~RUST
    pub enum Code {
        /// <kbd>`~</kbd> on a US keyboard.
        #[doc(alias = "Backtick")]
        Backquote,
        WakeUp,
        #[deprecated = "marked as legacy in the spec, use Meta instead"]
        Hyper,
        /// Use [`NumLock`][Code::NumLock] for <kbd>,&lt;</kbd><br/>(<span class="unicode">x</span>)
        Abort,
    }
  RUST

  def test_variants_keep_their_order_docs_and_deprecations
    variants = KeyboardTypesCodes.variants(SOURCE)

    assert_equal %w[Backquote WakeUp Hyper Abort], variants.map(&:name)
    assert_equal ["<kbd>`~</kbd> on a US keyboard."], variants.first.docs
    assert_equal "marked as legacy in the spec, use Meta instead", variants[2].deprecated
    assert_nil variants[1].deprecated
  end

  # The documentation goes on the signatures, which RDoc reads as
  # Markdown (docs/contributors/design/gate.md, "Doc comments in sig/").
  def test_rustdoc_markup_becomes_markdown
    assert_equal "Use NumLock for `,<`; (x)", KeyboardTypesCodes.markdown(KeyboardTypesCodes.variants(SOURCE).last.docs.first)
    assert_equal "`` `~ `` on a US keyboard.", KeyboardTypesCodes.markdown("<kbd>`~</kbd> on a US keyboard.")
  end

  # A line break after a sentence is a space, not a semicolon, and a curly
  # apostrophe is a straight one.
  def test_a_break_after_a_sentence_is_a_space_and_apostrophes_are_straight
    assert_equal "Ends here. Use another.", KeyboardTypesCodes.markdown("Ends here.<br/>Use another.")
    assert_equal "Found on Sun's keyboard.", KeyboardTypesCodes.markdown("Found on Sun\u2019s keyboard.")
  end

  def test_a_wrapped_line_never_opens_a_markdown_block
    assert_equal ["a b", "c"], KeyboardTypesCodes.wrap("a b c", 3)
    assert_equal ["a b #c"], KeyboardTypesCodes.wrap("a b #c", 3)
  end

  # A deprecated variant is documented like the rest, so a reader of the
  # rendered RDoc finds it, its deprecation, and what to use instead.
  def test_constants_number_from_zero_and_show_the_deprecated
    text = KeyboardTypesCodes.constants(KeyboardTypesCodes.variants(SOURCE))

    assert_includes text, "Backquote = new(:Backquote, 0)\n"
    assert_includes text, "Hyper = new(:Hyper, 2)\n"
    refute_includes text, ":nodoc:"
    assert_includes text, "Abort = new(:Abort, 3)\n"
    refute_match(/^\s*# [^:]/, text)
  end

  def test_declarations_say_what_is_undocumented_or_deprecated
    text = KeyboardTypesCodes.declarations(KeyboardTypesCodes.variants(SOURCE))

    assert_includes text, "        # `` `~ `` on a US keyboard.\n        Backquote: Code\n"
    assert_includes text, "        # The key whose W3C code value is `WakeUp`; keyboard-types describes\n        # it no further.\n"
    assert_includes text, "        #\n        # Deprecated: marked as legacy in the spec, use Meta instead. Ruby\n" \
      "        # warns when code refers to this constant, once `Warning[:deprecated]`\n" \
      "        # is true; Code.from_str and HotKey.from_str answer it without a\n        # warning.\n        Hyper: Code\n"
  end

  # keyboard-types implements Default for Code with Unidentified
  # (src/lib.rs:43-47), which Code.default answers.
  def test_the_generated_class_has_the_default_code
    variants = KeyboardTypesCodes.variants(SOURCE)

    assert_includes KeyboardTypesCodes.render(variants, "0.8.3"),
      "        def self.default\n          Unidentified\n        end\n"
    assert_includes KeyboardTypesCodes.render_sig(variants, "0.8.3"), "        def self.default: () -> Code\n"
  end

  def test_the_committed_files_are_what_the_generator_writes
    skip "Quarantined as flaky (setdef/Ferro#594): under the pre-push hook's load, its cargo metadata, " \
      "which locks the shared package cache as the gate's compiles do, ran past the watchdog's 60 s."

    dir, version = Dir.chdir(ROOT) { KeyboardTypesCodes.locked }
    variants = KeyboardTypesCodes.variants(File.read(File.join(dir, "src/code.rs")))

    assert_equal KeyboardTypesCodes.render(variants, version), File.read(File.join(ROOT, KeyboardTypesCodes::TARGET)),
      "code.rb is stale: run bundle exec rake codes:global_hotkey"
    assert_equal KeyboardTypesCodes.render_sig(variants, version),
      File.read(File.join(ROOT, KeyboardTypesCodes::SIG_TARGET)),
      "code.rbs is stale: run bundle exec rake codes:global_hotkey"
  end
end
