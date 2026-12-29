# frozen_string_literal: true

require "test_helper"
require_relative "../../tasks/keyboard_types_codes"

# ferro-global_hotkey's committed Code constants, against the keyboard-types
# it locks.
class TestKeyboardTypesCodes < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def test_the_committed_files_are_what_the_generator_writes
    dir, version = Dir.chdir(ROOT) { KeyboardTypesCodes.locked }
    variants = KeyboardTypesCodes.variants(File.read(File.join(dir, "src/code.rs")))

    assert_equal KeyboardTypesCodes.render(variants, version), File.read(File.join(ROOT, KeyboardTypesCodes::TARGET)),
      "code.rb is stale: run bundle exec rake codes:global_hotkey"
    assert_equal KeyboardTypesCodes.render_sig(variants, version),
      File.read(File.join(ROOT, KeyboardTypesCodes::SIG_TARGET)),
      "code.rbs is stale: run bundle exec rake codes:global_hotkey"
  end
end
