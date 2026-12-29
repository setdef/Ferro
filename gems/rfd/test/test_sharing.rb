# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "dependent_extension"

# Another Ferro gem's extension loads once ferro-rfd is loaded and fails
# without it: the system's loader gives it the copy of rfd that ferro-rfd put
# in the process, and it calls rfd's code there. It takes each value ferro-rfd
# made as rfd's, and ferro-rfd takes those it makes. Where ferro-rfd was built
# with other features than the extension, requiring it raises before the
# extension loads (gems/rfd/docs/contributors/design.md, "A gem that uses
# ferro-rfd"). test/test_sharing_dialogs.rb shows dialogs through it.
class TestSharing < Minitest::Test
  include RfdSuite

  LibraryFeatures = Ferro::Std.const_get(:LibraryFeatures)

  # Runs +script+ in a child Ruby that requires each of +features+ first, and
  # answers its standard error and status.
  private def load_in_child(*features)
    includes = LIBS.flat_map { |lib| ["-I", lib] }
    requires = features.map { |feature| "require #{feature.dump}" }.join("\n")
    _, errors, status = Open3.capture3(UNBUNDLED.merge("PATH" => RfdSuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: requires)
    [errors, status]
  end

  # What +script+ answers in a child that has loaded the fixture's gem.
  private def with_dependent(script)
    in_child("require #{DependentExtension.loader.dump}\nR = Ferro::Rfd\nD = FerroRfdDependent\n#{script}").first
  end

  # ferro-rfd's needed gems put every library but rfd's in the process.
  def test_the_extension_without_ferro_rfd_finds_no_rfd
    errors, status = load_in_child(*NEEDED_FEATURES, File.join(DependentExtension.folder, "dependent"))

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension records the library it imports by its file name,
  # which is ferro-rfd's.
  def test_the_extension_imports_the_library_ferro_rfd_carries
    extension = File.join(DependentExtension.folder, "dependent.#{RbConfig::CONFIG['DLEXT']}")

    assert_includes File.binread(extension), RfdSuite.dylib
  end

  # A gem built with another of ferro-rfd's option sets, as after ferro-rfd
  # was installed again with another: requiring it gives both and says to
  # install the gem again, before the extension, whose symbols the library
  # may lack, loads.
  def test_requiring_a_gem_built_with_another_option_set_says_to_install_it_again
    ([%w[xdg-portal wayland], %w[gtk3], %w[xdg-portal]] - [FEATURES]).each do |other|
      Dir.mktmpdir("ferro-rfd-stale") do |folder|
        FileUtils.cp(DependentExtension.loader, folder)
        LibraryFeatures.new("ferro-rfd", other).write(folder)
        errors, status = load_in_child(DependentExtension.loader(folder))

        refute_predicate status, :success?
        assert_includes errors, "ferro-rfd is installed with #{FEATURES.join(', ')}, " \
          "and ferro-rfd_dependent was built with #{other.join(', ')}: " \
          "install ferro-rfd_dependent again, from source (LoadError)"
      end
    end
  end

  # rfd's MessageDialogResult has an equality, and a FileHandle its path; the
  # rest have rfd's Debug text, which holds every field, and their class.
  def test_every_value_crosses_with_its_fields_and_comes_back
    crossed = with_dependent(<<~RUBY)
      values = {
        "FileHandle" => [R::FileHandle.from("/notes/Caf\\u00E9.md"), R::FileHandle.from("")],
        "MessageLevel" => [R::MessageLevel::Info, R::MessageLevel::Warning, R::MessageLevel::Error],
        "MessageButtons" => [
          R::MessageButtons::Ok, R::MessageButtons::OkCancel, R::MessageButtons::YesNo, R::MessageButtons::YesNoCancel,
          R::MessageButtons::OkCustom.new("Got it"), R::MessageButtons::OkCancelCustom.new("Save", ""),
          R::MessageButtons::YesNoCancelCustom.new("Caf\\u00E9", "N\\0", "C"),
        ],
        "MessageDialogResult" => [
          R::MessageDialogResult::Yes, R::MessageDialogResult::No, R::MessageDialogResult::Ok,
          R::MessageDialogResult::Cancel, R::MessageDialogResult::Custom.new("Save"),
        ],
      }
      values.to_h do |name, each|
        [name, each.map do |value|
          back = D.pass(name, value)
          [value.debug == D.debug(name, value), back.debug == value.debug, back.class == value.class, back.frozen?]
        end.uniq]
      end
    RUBY

    assert_equal %w[FileHandle MessageLevel MessageButtons MessageDialogResult], crossed.keys
    crossed.each { |name, seen| assert_equal [[true] * 4], seen, name }
  end

  # A constant is the variant's one object, so Ruby code may compare a value
  # that another gem made with equal?.
  def test_a_variant_without_fields_comes_back_as_its_constant
    same = with_dependent(<<~RUBY)
      [
        D.pass("MessageLevel", R::MessageLevel::Error).equal?(R::MessageLevel::Error),
        D.pass("MessageButtons", R::MessageButtons::YesNo).equal?(R::MessageButtons::YesNo),
        D.pass("MessageDialogResult", R::MessageDialogResult::No).equal?(R::MessageDialogResult::No),
      ]
    RUBY

    assert_equal [true] * 3, same
  end

  # Ruby for a dialog of each kind with every setting, over a parent whose
  # window and display another system has, so that no lookup runs.
  DIALOGS = <<~RUBY
    Parent = Data.define(:window_handle, :display_handle)
    RWH = Ferro::RawWindowHandle
    parent = Parent.new(RWH::XcbWindowHandle.new(5, 33), RWH::XcbDisplayHandle.new(connection: 0x10, screen: 1))
    files = [R::FileDialog, R::AsyncFileDialog].map do |klass|
      klass.new.add_filter("Notes", ["md", "txt"]).add_filter("All", []).set_directory("notes").set_file_name("a.md")
        .set_title("Open").set_parent(parent).set_can_create_directories(false).set_show_hidden_files(true)
        .set_format_label("Kind:")
    end
    messages = [R::MessageDialog, R::AsyncMessageDialog].map do |klass|
      klass.new.set_level(R::MessageLevel::Error).set_title("Unsaved").set_description("Save?")
        .set_buttons(R::MessageButtons::YesNoCancelCustom.new("Y", "N", "C")).set_parent(parent)
    end
    dialogs = [*files, *messages, R::FileDialog.new, R::AsyncFileDialog.new, R::MessageDialog.new, R::AsyncMessageDialog.new]
    kind = -> (dialog) { dialog.class.name.delete_prefix("Ferro::Rfd::") }
  RUBY

  # rfd's Debug text of a builder shows every setting. A dialog that crosses
  # is copied, so the one Ruby has stays usable, frozen or not.
  def test_a_dialog_crosses_with_every_setting_and_stays_usable
    seen = with_dependent(DIALOGS + <<~RUBY)
      dialogs.flat_map { |dialog| [dialog, dialog.dup.freeze] }.map do |dialog|
        back = D.pass(kind.(dialog), dialog)
        [back.debug == dialog.debug, back.class == dialog.class, back.frozen?, back.set_title("again").equal?(back)]
      end.uniq
    RUBY

    assert_equal [[true, true, false, true]], seen
  end

  def test_a_dialog_already_used_up_is_refused_as_ferro_rfds_methods_refuse_it
    messages = with_dependent(DIALOGS + <<~RUBY)
      dialogs.first(4).map do |dialog|
        dialog.__send__(:consume, "Test#show")
        D.pass(kind.(dialog), dialog)
      rescue IOError => e
        e.message
      end
    RUBY

    assert_equal %w[FileDialog AsyncFileDialog MessageDialog AsyncMessageDialog]
      .map { |name| "Ferro::Rfd::#{name} consumed by Test#show" }, messages
  end

  # ferro-rfd takes a dialog another gem made, with each setting as Ruby's
  # setter keeps it: the same debug text, and frozen, so that Ractors can
  # share the dialog.
  def test_ruby_takes_a_dialog_the_extension_made
    file, message, shared = with_dependent(DIALOGS + <<~RUBY)
      made = [D.made_file_dialog(parent), D.made_message_dialog(parent)]
      ruby = [
        R::FileDialog.new.add_filter("Notes", ["md", "txt"]).set_directory("notes").set_file_name("groceries.md")
          .set_title("Open a note").set_parent(parent).set_can_create_directories(false).set_show_hidden_files(true)
          .set_format_label("Kind:"),
        R::MessageDialog.new.set_level(R::MessageLevel::Warning).set_title("Unsaved changes")
          .set_description("Save groceries.md?").set_parent(parent)
          .set_buttons(R::MessageButtons::OkCancelCustom.new("Save", "Discard")),
      ]
      settings = made.first.__send__(:settings)
      [*made.zip(ruby).map { |ours, theirs| ours.debug == theirs.debug }, settings.all? { |setting| Ractor.shareable?(setting) }]
    RUBY

    assert file, "a FileDialog's settings changed as it crossed"
    assert message, "a MessageDialog's settings changed as it crossed"
    assert shared, "a setting the extension made is not frozen"
  end

  # A Rust path may hold a NUL byte, and Ruby refuses one wherever it takes a
  # path.
  def test_a_directory_ruby_cannot_name_is_refused
    message = with_dependent("D.nul_directory\nrescue ArgumentError => e\n  e.message".then { |body| "begin\n  #{body}\nend" })

    assert_equal "path name contains null byte", message
  end

  def test_an_object_of_another_class_is_refused_as_a_wrong_argument
    names = %w[FileHandle MessageLevel MessageButtons MessageDialogResult FileDialog AsyncFileDialog MessageDialog AsyncMessageDialog]
    messages, future = with_dependent(<<~RUBY)
      messages = #{names.inspect}.map do |name|
        D.pass(name, Object.new)
      rescue TypeError => e
        e.message
      end
      future = begin
        D.value(Object.new)
      rescue TypeError => e
        e.message
      end
      [messages, future]
    RUBY

    assert_equal names.map { |name| "wrong argument type Object (expected Ferro::Rfd::#{name})" }, messages
    assert_equal "wrong argument type Object (expected Ferro::Rfd::Future)", future
  end

  # An instance of a subclass stands for the crate's value its class does.
  def test_an_instance_of_a_subclass_crosses_as_its_class_does
    texts = with_dependent(<<~RUBY)
      [
        D.debug("FileHandle", Class.new(R::FileHandle).from("a.md")),
        D.debug("MessageButtons", Class.new(R::MessageButtons::OkCustom).new("Got it")),
        D.debug("FileDialog", Class.new(R::FileDialog).new.set_title("Open")).include?('title: Some("Open")'),
      ]
    RUBY

    assert_equal ['"a.md"', 'OkCustom("Got it")', true], texts
  end

  # The one type record of the native future is the library's
  # (docs/contributors/adr/010.md), so each gem waits on the other's.
  def test_a_future_that_either_gem_made_is_one_the_other_takes
    bytes = with_dependent(<<~RUBY)
      handle = R::FileHandle.from(#{__FILE__.dump})
      expected = File.binread(#{__FILE__.dump})
      futures = [handle.read, D.read(handle)]
      [D.value(futures.first) == expected, futures.last.value == expected, futures.map(&:class).uniq == [R::Future]]
    RUBY

    assert_equal [true] * 3, bytes
  end
end
