# frozen_string_literal: true

require_relative "keyboard_types_codes"

desc "Regenerate ferro-global_hotkey's Hotkey::Code from the keyboard-types its Cargo.lock pins"
task "codes:global_hotkey" do
  KeyboardTypesCodes.write
end

require_relative "tao_keyboard"

desc "Regenerate ferro-tao's keyboard constants from the tao its Cargo.lock pins"
task "codes:tao" do
  TaoKeyboard.write
end
