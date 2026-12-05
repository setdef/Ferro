# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# FileDialog keeps its options and rfd replays them
# (gems/rfd/docs/contributors/design.md, "Replay").
# Each test reads the options back through rfd's own Debug text, so an
# option that never reached rfd fails it.
class TestFileDialog < Minitest::Test
  include RfdSuite

  DEFAULT = "FileDialog { filters: [], starting_directory: None, file_name: None, title: None, parent: None, " \
    "parent_display: None, can_create_directories: None, show_hidden_files: None, format_label: None }"

  private def dialog
    Ferro::Rfd::FileDialog.new
  end

  def test_a_new_dialog_has_rfds_defaults
    assert_equal DEFAULT, dialog.debug
  end

  # rfd derives Default for both file builders, and new is it
  # (src/file_dialog.rs:19, :38-42, :209, :215-218).
  def test_default_is_a_new_dialog
    [Ferro::Rfd::FileDialog, Ferro::Rfd::AsyncFileDialog].each do |builder|
      assert_instance_of builder, builder.default
      assert_equal builder.new.debug, builder.default.debug
      refute_same builder.default, builder.default
    end
  end

  def test_every_setter_reaches_rfd
    configured = dialog
      .add_filter("text", ["txt", "rs"])
      .set_directory("docs")
      .set_file_name("notes.txt")
      .set_title("Open notes")
      .set_can_create_directories(true)
      .set_show_hidden_files(false)
      .set_format_label("Save as:")

    assert_equal 'FileDialog { filters: [Filter { name: "text", extensions: ["txt", "rs"] }], ' \
      'starting_directory: Some("docs"), file_name: Some("notes.txt"), title: Some("Open notes"), parent: None, ' \
      "parent_display: None, can_create_directories: Some(true), show_hidden_files: Some(false), " \
      'format_label: Some("Save as:") }', configured.debug
  end

  def test_each_setter_returns_the_dialog
    subject = dialog
    calls = [
      -> { subject.add_filter("a", ["b"]) },
      -> { subject.set_directory("d") },
      -> { subject.set_file_name("f") },
      -> { subject.set_title("t") },
      -> { subject.set_can_create_directories(false) },
      -> { subject.set_show_hidden_files(true) },
      -> { subject.set_format_label("l") },
      -> { subject.set_parent(Parent.new(nil, nil)) },
    ]

    calls.each { |call| assert_same subject, call.call }
  end

  # Each extension is impl ToString in rfd, so any value formats.
  def test_filters_accumulate_in_order_and_extensions_become_strings
    configured = dialog.add_filter("text", ["txt"]).add_filter("rust", [:rs, 1])

    assert_includes configured.debug, 'filters: [Filter { name: "text", extensions: ["txt"] }, ' \
      'Filter { name: "rust", extensions: ["rs", "1"] }]'
  end

  def test_a_filter_name_must_be_a_string
    error = assert_raises(TypeError) { dialog.add_filter(:rust, ["rs"]) }

    assert_equal "no implicit conversion of Symbol into String", error.message
  end

  def test_extensions_must_be_an_array
    assert_raises(TypeError) { dialog.add_filter("text", "txt") }
  end

  # rfd's setter takes a NUL byte in a filter, and its Debug shows it, but
  # its portal backend unwraps CString::new on each filter name and
  # "*.extension" in the terminal call (src/backend/xdg_desktop_portal.rs:47-65).
  # So add_filter takes the byte in every build, and with the portal the
  # terminal method refuses it with that panic's text; a Rust test drives
  # the real panic. Elsewhere rfd takes the byte, and so does the gem.
  def test_a_nul_byte_in_a_filter_is_refused_by_the_terminal_method_only_where_rfd_panics
    {
      ["te\0xt", ["txt"]] => ["NulError(2, [116, 101, 0, 120, 116])", 'Filter { name: "te\\0xt", extensions: ["txt"] }'],
      ["text", ["t\0xt"]] => ["NulError(3, [42, 46, 116, 0, 120, 116])", 'Filter { name: "text", extensions: ["t\\0xt"] }'],
    }.each do |(name, extensions), (nul_error, debug)|
      [dialog, Ferro::Rfd::AsyncFileDialog.new].each do |subject|
        assert_same subject, subject.add_filter(name, extensions)
        assert_includes subject.debug, debug
        assert_includes subject.dup.debug, debug
        next unless PORTAL

        error = assert_raises(ArgumentError) { where_no_dialog_opens { subject.pick_file } }
        assert_equal "called `Result::unwrap()` on an `Err` value: #{nul_error}", error.message
        assert_raises(IOError) { subject.debug }
      end
    end
  end

  # The native layer's terminal call refuses it too, so a call that
  # bypasses the builder cannot reach rfd, and its Debug shows it.
  def test_the_native_layer_refuses_a_nul_byte_in_a_filter_with_the_portal
    skip_unless_portal
    native = Ferro::Rfd.const_get(:Native)
    settings = [[["te\0xt", ["txt"]]], nil, nil, nil, nil, nil, nil, nil]

    assert_includes native.file_dialog_debug(settings), 'Filter { name: "te\\0xt", extensions: ["txt"] }'
    error = assert_raises(ArgumentError) { where_no_dialog_opens { native.file_dialog(:pick_file, settings) } }
    assert_equal "called `Result::unwrap()` on an `Err` value: NulError(2, [116, 101, 0, 120, 116])", error.message
  end

  # rfd's GTK3 backend unwraps CString::new on the title
  # (src/backend/gtk3/file_dialog/dialog_ffi.rs:26) on GTK's thread, where
  # the panic aborts the process, so with GTK3 built the terminal method
  # refuses a NUL byte with that panic's text, and so does the native
  # layer's. set_title takes it in every build, as rfd's does. The test
  # calls an async dialog's terminal method, since a sync one under GTK3
  # without a display would wait forever were the refusal missing.
  def test_a_nul_byte_in_a_title_is_refused_by_the_terminal_method_only_where_rfd_panics
    text = "called `Result::unwrap()` on an `Err` value: NulError(2, [111, 112, 0, 101, 110])"
    native = Ferro::Rfd.const_get(:Native)
    settings = [[], nil, nil, "op\0en", nil, nil, nil, nil]

    [dialog, Ferro::Rfd::AsyncFileDialog.new].each do |subject|
      assert_includes subject.set_title("op\0en").debug, 'title: Some("op\\0en")'
    end
    assert_includes native.file_dialog_debug(settings), 'title: Some("op\\0en")'
    return unless GTK3

    subject = Ferro::Rfd::AsyncFileDialog.new.set_title("op\0en")
    assert_equal text, assert_raises(ArgumentError) { where_no_dialog_opens { subject.pick_file } }.message
    assert_equal text, assert_raises(ArgumentError) {
      where_no_dialog_opens { native.async_file_dialog(:pick_file, settings) }
    }.message
  end

  # Only the title reaches CString::new unwrapped under GTK3; it skips a
  # filter, a file name, or a directory it cannot convert
  # (dialog_ffi.rs:43-103), so those pass everywhere but the portal's
  # filters.
  def test_gtk3_takes_a_nul_byte_everywhere_but_the_title
    skip "rfd's GTK3 backend only; this extension was built with #{FEATURES.inspect}" unless GTK3
    configured = dialog.add_filter("te\0xt", ["t\0xt"]).set_file_name("a\0b").set_format_label("f\0")

    assert_includes configured.debug, 'Filter { name: "te\\0xt", extensions: ["t\\0xt"] }'
    assert_includes configured.debug, 'file_name: Some("a\\0b")'
  end

  # rfd clears the directory for an empty path (src/file_dialog.rs:68-76).
  def test_an_empty_directory_clears_it_as_rfd_does
    assert_includes dialog.set_directory("docs").set_directory("").debug, "starting_directory: None"
  end

  def test_a_directory_may_be_any_object_with_to_path
    assert_includes dialog.set_directory(Pathname.new("docs")).debug, 'starting_directory: Some("docs")'
  end

  def test_a_later_setting_replaces_an_earlier_one
    assert_includes dialog.set_title("first").set_title("second").debug, 'title: Some("second")'
  end

  def test_titles_file_names_and_format_labels_must_be_strings
    assert_raises(TypeError) { dialog.set_title(nil) }
    assert_raises(TypeError) { dialog.set_file_name(42) }
    error = assert_raises(TypeError) { dialog.set_format_label(:Format) }
    assert_equal "no implicit conversion of Symbol into String", error.message
  end

  # rfd's text arguments are impl Into<String>, which cannot hold text
  # that is not UTF-8, so each setter refuses it as magnus would when the
  # dialog runs, and the dialog stays usable (test_helper's NOT_UTF8).
  def test_text_that_is_not_utf8_is_refused_by_its_setter
    setters = {
      set_title: [NOT_UTF8],
      set_file_name: [NOT_UTF8],
      set_format_label: [NOT_UTF8],
      add_filter: [NOT_UTF8, ["md"]],
    }
    [Ferro::Rfd::FileDialog, Ferro::Rfd::AsyncFileDialog].each do |builder|
      setters.each do |setter, arguments|
        subject = builder.new
        error = assert_raises(EncodingError) { subject.public_send(setter, *arguments) }
        assert_equal "expected utf-8, got ASCII-8BIT", error.message
        assert_equal builder.new.debug, subject.debug
      end
      error = assert_raises(EncodingError) { builder.new.add_filter("Notes", ["md", BROKEN_UTF8]) }
      assert_equal "invalid byte sequence in UTF-8", error.message
    end
  end

  # rfd's GTK4 backend joins the directory and the file name into a path
  # for a pick dialog, and glib panics on a path with a NUL byte
  # (src/backend/gtk4.rs:160-169; glib 0.22.11 src/translate.rs:742), on
  # GTK's thread. So in the GTK4 build the pick methods refuse it with
  # glib's text, which a Rust test pins. save_file asks whether the joined
  # path exists first and passes the name alone (gtk4.rs:171-184), so it
  # takes the byte, as every other build does.
  def test_a_nul_byte_in_a_file_name_beside_a_directory_is_refused_only_under_gtk4
    skip "rfd's GTK4 backend only; this extension was built with #{FEATURES.inspect}" unless GTK4
    text = "Invalid path with NUL bytes: NulError(11, [47, 104, 111, 109, 101, 47, 97, 110, 97, 47, 97, 0, 98])"
    [Ferro::Rfd::FileDialog, Ferro::Rfd::AsyncFileDialog].each do |builder|
      named = -> { builder.new.set_directory("/home/ana").set_file_name("a\0b") }
      assert_includes named.call.debug, 'file_name: Some("a\\0b")'
      %i[pick_file pick_files pick_folder pick_folders].each do |call|
        subject = named.call
        error = assert_raises(ArgumentError) { where_no_dialog_opens { subject.public_send(call) } }
        assert_equal text, error.message
      end
      subject = named.call
      first_terminal_call { where_no_dialog_opens { subject.save_file } }
      subject = builder.new.set_directory("").set_file_name("a\0b")
      first_terminal_call { where_no_dialog_opens { subject.pick_file } }
    end
  end

  # Text in another encoding that converts to UTF-8 reaches rfd converted,
  # as magnus converts it.
  def test_text_in_another_encoding_reaches_rfd_as_utf8
    title = "Caf\xE9".dup.force_encoding(Encoding::ISO_8859_1)

    assert_includes dialog.set_title(title).debug, 'title: Some("Café")'
  end

  # rfd's GTK3 backend checks the title for a NUL byte after magnus
  # converts it to UTF-8, so UTF-16LE text, whose bytes hold zeros, reaches
  # rfd; only a NUL character in the converted text is refused.
  def test_a_title_whose_bytes_hold_zeros_reaches_rfd_in_every_build
    [dialog, Ferro::Rfd::AsyncFileDialog.new].each do |subject|
      assert_includes subject.set_title("Notes".encode(Encoding::UTF_16LE)).debug, 'title: Some("Notes")'
    end
    return unless GTK3

    subject = Ferro::Rfd::AsyncFileDialog.new.set_title("a\0b".encode(Encoding::UTF_16LE))
    error = assert_raises(ArgumentError) { where_no_dialog_opens { subject.pick_file } }
    assert_equal "called `Result::unwrap()` on an `Err` value: NulError(1, [97, 0, 98])", error.message
  end

  # Windows takes a path as UTF-8 text, so there set_directory refuses one
  # that is not; Linux and macOS take a path's bytes as they are.
  def test_a_directory_that_is_not_utf8_is_refused_only_on_windows
    if PLATFORM == :windows
      error = assert_raises(EncodingError) { dialog.set_directory(NOT_UTF8) }
      assert_equal "expected utf-8, got ASCII-8BIT", error.message
    else
      assert_includes dialog.set_directory(NOT_UTF8).debug, 'starting_directory: Some("Caf\xE9")'
    end
  end

  # rfd takes a bool (src/file_dialog.rs:110-115), and Rust's type
  # checker would refuse anything else.
  def test_can_create_directories_takes_true_or_false
    assert_includes dialog.set_can_create_directories(false).debug, "can_create_directories: Some(false)"
    assert_includes dialog.set_can_create_directories(true).debug, "can_create_directories: Some(true)"
    [nil, "yes", 1].each do |value|
      [dialog, Ferro::Rfd::AsyncFileDialog.new].each do |subject|
        error = assert_raises(TypeError) { subject.set_can_create_directories(value) }
        named = value.nil? ? "nil" : value.class
        assert_equal "no implicit conversion of #{named} into true or false", error.message
      end
    end
  end

  # rfd takes a bool here too (src/file_dialog.rs:117-125, :286-294).
  def test_show_hidden_files_takes_true_or_false
    assert_includes dialog.set_show_hidden_files(true).debug, "show_hidden_files: Some(true)"
    assert_includes dialog.set_show_hidden_files(false).debug, "show_hidden_files: Some(false)"
    [nil, "yes", 1].each do |value|
      [dialog, Ferro::Rfd::AsyncFileDialog.new].each do |subject|
        error = assert_raises(TypeError) { subject.set_show_hidden_files(value) }
        named = value.nil? ? "nil" : value.class
        assert_equal "no implicit conversion of #{named} into true or false", error.message
      end
    end
  end

  # rfd keeps the label as given, whatever the platform does with it
  # (src/file_dialog.rs:127-133).
  def test_a_format_label_reaches_rfd_as_given
    assert_includes dialog.set_format_label("").debug, 'format_label: Some("")'
    assert_includes dialog.set_format_label("Save \"as\":").debug, 'format_label: Some("Save \"as\":")'
  end

  # rfd's builder is Clone; a copy's setters leave the original alone.
  def test_a_copy_is_independent
    original = dialog.add_filter("text", ["txt"])
    copy = original.dup.add_filter("rust", ["rs"]).set_title("copy")

    refute_includes original.debug, "rust"
    refute_includes original.debug, "copy"
    assert_includes copy.debug, 'Filter { name: "text", extensions: ["txt"] }'
  end

  def test_a_frozen_dialog_refuses_its_setters
    frozen = dialog.set_title("kept").freeze

    assert_raises(FrozenError) { frozen.set_title("changed") }
    assert_raises(FrozenError) { frozen.add_filter("text", ["txt"]) }
    assert_raises(FrozenError) { frozen.set_show_hidden_files(true) }
    assert_raises(FrozenError) { frozen.set_format_label("l") }
    assert_includes frozen.debug, 'title: Some("kept")'
  end

  # inspect is Ruby's, naming the class
  # (docs/contributors/design/translation.md); rfd's Debug text is debug.
  def test_inspect_stays_rubys
    subject = dialog.set_title("Open")

    assert_match(/\A#<Ferro::Rfd::FileDialog:0x\h+ /, subject.inspect)
    refute_includes subject.inspect, "FileDialog {"
  end

  # A frozen dialog is not used up: Rust's move of a value nothing can
  # change cannot be told from a copy, and a frozen object cannot record
  # the mark (docs/contributors/design/translation.md, the consumed-value
  # row). So each terminal method runs rfd's call, as often as it is
  # called. Windows and GTK3 show a real dialog for a sync call, so
  # test/desktop checks both there (SYNC_SHOWS_A_DIALOG).
  unless SYNC_SHOWS_A_DIALOG
    def test_a_frozen_dialog_is_not_used_up
      [dialog.set_title("again").freeze, Ractor.make_shareable(dialog.set_title("again"))].each do |frozen|
        answers = where_no_dialog_opens do
          %i[pick_file pick_files pick_folder pick_folders save_file pick_file].map do |call|
            first_terminal_call { frozen.public_send(call) }
          end
        end

        assert_equal [nil] * 6, answers unless REFUSES_WITHOUT_A_DESKTOP
        assert_includes frozen.debug, 'title: Some("again")'
        assert_raises(FrozenError) { frozen.set_title("changed") }
      end
    end
  end

  # rfd's terminal methods take self (src/file_dialog.rs:144-201), so a
  # dialog works once. Where rfd refuses the first call, on macOS from a
  # Ruby thread with no running app and under GTK4 without a display, the
  # refusal still uses the dialog up, as Rust's move would; elsewhere
  # where_no_dialog_opens leaves rfd with no portal or zenity to ask, so
  # the call answers nil. Every terminal call runs there, so one the gem
  # failed to refuse meets the same answer, never a real dialog. Windows
  # and GTK3 show a real dialog for a sync call, so test/desktop checks
  # both there (SYNC_SHOWS_A_DIALOG).
  unless SYNC_SHOWS_A_DIALOG
    def test_a_terminal_method_uses_the_dialog_up_even_when_it_raises
      subject = dialog.set_title("once")

      messages = where_no_dialog_opens do
        first_terminal_call { subject.pick_file }
        calls = %i[pick_file pick_files pick_folder pick_folders save_file debug]
        # rfd has these two on macOS only (src/file_dialog.rs, cfg(target_os = "macos")).
        calls += %i[pick_file_or_folder pick_files_or_folders] if PLATFORM == :macos
        calls.map { |call| assert_raises(IOError, call.to_s) { subject.public_send(call) }.message }
      end

      assert_equal ["Ferro::Rfd::FileDialog consumed by FileDialog#pick_file"], messages.uniq
      assert_raises(IOError) { subject.set_title("again") }
      assert_raises(IOError) { subject.add_filter("text", ["txt"]) }
      assert_raises(IOError) { subject.set_directory("d") }
      assert_raises(IOError) { subject.set_file_name("f") }
      assert_raises(IOError) { subject.set_parent(Parent.new(nil, nil)) }
      assert_raises(IOError) { subject.set_can_create_directories(true) }
      assert_raises(IOError) { subject.set_show_hidden_files(true) }
      assert_raises(IOError) { subject.set_format_label("l") }
      assert_raises(IOError) { subject.dup.debug }
    end

    # A copy made before the terminal call is unused, as rfd's Clone is.
    def test_a_copy_made_first_shows_again
      subject = dialog.set_title("twice")
      copy = subject.dup

      where_no_dialog_opens { first_terminal_call { subject.save_file } }
      assert_includes copy.debug, 'title: Some("twice")'
    end
  end

  def test_the_native_module_and_platform_are_private
    assert_raises(NameError) { Ferro::Rfd::Native }
    assert_raises(NameError) { Ferro::Rfd::PLATFORM }
    assert_includes %i[linux macos windows], PLATFORM
  end
end
