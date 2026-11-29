# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require_relative "rfd/version"
require "ferro/rfd/ferro_rfd"
require_relative "rfd/error"
require_relative "rfd/handles"
require_relative "rfd/message_level"
require_relative "rfd/message_buttons"
require_relative "rfd/message_dialog_result"
require_relative "rfd/file_handle"
require_relative "rfd/future"
require_relative "rfd/file_dialog"
require_relative "rfd/async_file_dialog"
require_relative "rfd/message_dialog"
require_relative "rfd/async_message_dialog"
require_relative "rfd/apple"

# Gems that bind Rust crates to Ruby one to one.
#
# Rust has well-tested crates for jobs Ruby's standard library leaves
# alone, such as native file dialogs. Each Ferro gem binds one crate,
# keeps its names and behavior, and adds nothing of its own.
module Ferro
  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetCopyrightText: 2022 Bartłomiej Maryńczak
  # SPDX-SnippetComment: the crate overview from rfd 0.18.0 src/lib.rs:1-86
  #++

  # Native file and message dialogs, through rfd 0.18.0.
  #
  # A program that asks the user for a file, or tells them something,
  # looks foreign unless it uses the system's own dialogs. Each system
  # has a different API for them: AppKit on macOS, the Common Item Dialog
  # on Windows, the XDG desktop portal on Linux.
  #
  # This module binds rfd (https://github.com/PolyMeilex/rfd), Rusty File
  # Dialogs, one to one. FileDialog opens and saves files and picks
  # folders; MessageDialog shows a message with a few buttons. Each has an
  # async twin, AsyncFileDialog and AsyncMessageDialog, that returns a
  # Future, for apps that must keep their event loop running while the
  # dialog is open.
  #
  # On Linux and the BSDs, ferro-rfd builds rfd's XDG desktop portal
  # backend unless you choose another at install: rfd's default, which
  # needs no GTK to build and asks the desktop for its own dialog at run
  # time, falling back to +zenity+. Cargo's own flags choose rfd's GTK3 or
  # GTK4 backend instead (<tt>gem install ferro-rfd --
  # --no-default-features --features=gtk3</tt>), and FEATURES says which
  # one this process loaded. On Windows, <tt>--features=common-controls-v6</tt>
  # builds rfd's task dialogs, which show custom button labels.
  # <tt>--no-default-features --features=xdg-portal</tt> builds the portal
  # without Wayland.
  #
  # Each type rfd or raw-window-handle gives +Debug+ answers +debug+ with
  # that text, formatted by Rust; +inspect+ stays Ruby's. rfd's terminal
  # methods take their builder, so a dialog works once, and a used one
  # raises +IOError+, as a closed IO does.
  #
  # === Examples
  #
  #   require "ferro/rfd"
  #
  #   path = Ferro::Rfd::FileDialog.new
  #     .add_filter("text", ["txt", "rs"])
  #     .set_directory("/")
  #     .pick_file
  #
  #   Ferro::Rfd::MessageDialog.new
  #     .set_title("Msg!")
  #     .set_description("Description!")
  #     .set_buttons(Ferro::Rfd::MessageButtons::OkCancel)
  #     .show # => Ferro::Rfd::MessageDialogResult::Ok
  module Rfd
    private_constant :PLATFORM, :Native

    # The Cargo features this extension was compiled with, a frozen Array
    # of Strings in the order of the gem's <tt>[features]</tt> table:
    # <tt>["xdg-portal", "wayland"]</tt> for rfd's defaults, which
    # <tt>gem install</tt> builds, <tt>["gtk3"]</tt> or <tt>["gtk4"]</tt>
    # for a GTK backend chosen at install. One process loads one build of
    # the gem, so the choice is the app's, made when it installs; a
    # precompiled gem carries the defaults. Code that needs a backend
    # checks this when it loads.
    #
    # Mirrors how a Rust program's <tt>Cargo.toml</tt> chooses rfd's
    # features (rfd <tt>Cargo.toml</tt>, <tt>[features]</tt>). A Cargo
    # feature exists only when the extension compiles, so you give the
    # flags to <tt>gem install</tt> after <tt>--</tt>, or to Bundler with
    # <tt>bundle config set --local build.ferro-rfd "FLAGS"</tt>, and rfd's
    # defaults apply when you give none. Bundler builds an installed gem
    # once, so after you change that setting, run <tt>bundle pristine
    # ferro-rfd</tt>. A wrong choice fails the install.
    #
    # === Example
    #
    #   Ferro::Rfd::FEATURES.include?("gtk3") # => false, unless installed with gtk3
    FEATURES = Native.features.map(&:-@).freeze

    # +value+ if it is a String (or converts to one implicitly), frozen;
    # otherwise raises +TypeError+ in Ruby's words. rfd's
    # <tt>impl Into<String></tt> arguments take Strings.
    def self.string(value) # :nodoc:
      string = String.try_convert(value)
      raise TypeError, "no implicit conversion of #{value.nil? ? 'nil' : value.class} into String" unless string

      -string
    end
    private_class_method :string

    # +value+ as #string gives it, for text rfd's GTK3 backend converts to
    # a C string: a title, a description, or a button's label. With that
    # backend built, a NUL byte raises +ArgumentError+ with the text of
    # the panic rfd would raise inside a GLib callback, where it aborts the
    # process (rfd <tt>src/backend/gtk3/file_dialog/dialog_ffi.rs:26</tt>,
    # <tt>message_dialog.rs:44-82</tt>), which the native layer gives.
    # Elsewhere rfd takes it.
    def self.text(value) # :nodoc:
      text = string(value)
      Native.check_text(text)
      text
    end
    private_class_method :text

    # +value+ if it is +true+ or +false+; otherwise raises +TypeError+, as
    # Rust's type checker refuses anything but a +bool+ where rfd takes
    # one.
    def self.bool(value) # :nodoc:
      return true if true.equal?(value)
      return false if false.equal?(value)

      named = value.nil? ? "nil" : value.class
      raise TypeError, "no implicit conversion of #{named} into true or false"
    end
    private_class_method :bool

    # A binary copy of +value+, a String (or one that converts
    # implicitly), for a <tt>&[u8]</tt> argument; otherwise raises
    # +TypeError+ as #string does. The copy is never interned, so a large
    # payload is not kept for the life of the process.
    def self.bytes(value) # :nodoc:
      string = String.try_convert(value)
      raise TypeError, "no implicit conversion of #{value.nil? ? 'nil' : value.class} into String" unless string

      string.b.freeze
    end
    private_class_method :bytes

    # A filter as the native layer takes it: its name and extensions, as
    # frozen Strings. Each extension becomes a String with +to_s+, as
    # Rust's +ToString+ formats any value. On Linux a NUL byte raises
    # +ArgumentError+ with the text rfd's portal backend panics with
    # (rfd <tt>src/backend/xdg_desktop_portal.rs:47-65</tt>), which the
    # native layer gives; elsewhere rfd takes it.
    def self.filter(name, extensions) # :nodoc:
      list = Array.try_convert(extensions)
      raise TypeError, "no implicit conversion of #{extensions.class} into Array" unless list

      name = string(name)
      extensions = list.map { |extension| -extension.to_s }.freeze
      Native.check_filter(name, extensions)
      [name, extensions]
    end
    private_class_method :filter
  end

  #--
  # SPDX-SnippetEnd
  #++
end
