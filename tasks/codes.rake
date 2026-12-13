# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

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
