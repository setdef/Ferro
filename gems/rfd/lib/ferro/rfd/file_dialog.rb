# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/rfd/ferro_rfd"
require_relative "builder"
require_relative "handles"

module Ferro
  module Rfd
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2022 Bartłomiej Maryńczak
    # SPDX-SnippetComment: FileDialog and its docs from rfd 0.18.0
    #   src/file_dialog.rs:15-202, and the crate docs in src/lib.rs:38-86
    #++

    # The system's dialog for opening and saving files.
    #
    # Asking the user for a file is easy to get wrong. A path typed at a
    # prompt has no folder browser, no preview, and none of the shortcuts
    # the user already knows. Each system has its own native dialog, with a
    # different API on each: NSOpenPanel on macOS, IFileDialog on Windows,
    # the XDG desktop portal on Linux.
    #
    # This builder shows whichever one you run on. Set its options, then
    # call a terminal method: #pick_file, #pick_files, #pick_folder,
    # #pick_folders, or #save_file (and on macOS, #pick_file_or_folder and
    # #pick_files_or_folders). Each waits for the user and returns the
    # chosen path as a String, or an Array of them, or +nil+ if the user
    # cancels.
    #
    # Use it to let the user open a document, choose where to save an
    # export, or point your tool at a folder.
    #
    # === Behavior
    #
    # Each setter returns the dialog, so calls chain. rfd's terminal
    # methods take the builder, so a dialog works once: here any call on a
    # dialog a terminal method has used, even one that raised, raises
    # +IOError+, as a closed IO does. +dup+ an unused dialog first to show
    # it again, as rfd's +Clone+ lets you. A frozen dialog refuses its
    # setters, and its terminal methods, which use it up. #debug shows
    # rfd's own view of the options, its +Debug+ text; +inspect+ is Ruby's.
    #
    # The dialog waits for a person, so it releases Ruby's global VM lock
    # while it is open: other Ruby threads run meanwhile. rfd cannot cancel
    # a dialog, so Ctrl-C, <tt>Thread#raise</tt>, and <tt>Thread#kill</tt>
    # take effect when it closes, and the process does not exit until it
    # does. One that arrives while the dialog is open raises as it closes,
    # and the user's answer is lost, as with Ruby's own blocking calls.
    #
    # On macOS, a dialog runs on the main thread. From another thread rfd
    # hands it to the main thread, which works only while an application
    # runs its event loop there (a windowed app); otherwise rfd would panic,
    # and this raises the Error a caught panic raises,
    # <tt>rfd panicked: ...</tt>, before rfd creates the application on the
    # wrong thread. AsyncFileDialog shows how to
    # start a dialog on the main thread and wait for it elsewhere.
    #
    # On Linux, rfd asks the XDG desktop portal over D-Bus, which shows the
    # desktop's own dialog (GTK, GNOME, or KDE). That needs the
    # <tt>libdbus-1</tt> library and a portal backend at run time; the
    # wlroots portal does not implement the file chooser. When the portal
    # is unreachable, rfd runs +zenity+ instead, and without +zenity+
    # either, the dialog returns +nil+ at once. If you package an app, ship
    # a portal backend and +zenity+ with it.
    #
    # Mirrors rfd's +FileDialog+ (<tt>src/file_dialog.rs:15-202</tt>).
    #
    # === Examples
    #
    #   path = Ferro::Rfd::FileDialog.new
    #     .add_filter("text", ["txt", "rs"])
    #     .add_filter("rust", ["rs", "toml"])
    #     .set_directory("/")
    #     .pick_file
    #   puts "The user chose: #{path.inspect}"
    #
    #   path = Ferro::Rfd::FileDialog.new
    #     .set_file_name("foo.txt")
    #     .set_directory(Dir.pwd)
    #     .save_file
    #
    #   folders = Ferro::Rfd::FileDialog.new.set_title("Import folders").pick_folders
    class FileDialog
      include Builder

      # Creates a dialog with rfd's defaults: no filters, no starting
      # directory or file name, the system's title, and no parent.
      #
      # Mirrors rfd's <tt>FileDialog::new</tt>
      # (<tt>src/file_dialog.rs:38-42</tt>), which is its +Default+.
      #
      # === Example
      #
      #   dialog = Ferro::Rfd::FileDialog.new
      def initialize
        @consumed_by = nil
        @filters = [] #: Array[native_filter]
        @filters.freeze
        @directory = nil
        @file_name = nil
        @title = nil
        @parent = nil
        @can_create_directories = nil
        @show_hidden_files = nil
        @format_label = nil
      end

      # A dialog with rfd's defaults, the same as +new+ gives.
      #
      # Mirrors rfd's derived +Default+ for +FileDialog+
      # (<tt>src/file_dialog.rs:19</tt>), which <tt>FileDialog::new</tt> calls
      # (<tt>src/file_dialog.rs:38-42</tt>).
      #
      # === Example
      #
      #   dialog = Ferro::Rfd::FileDialog.default
      def self.default
        new
      end

      # Adds a file type filter named +name+, matching the file extensions
      # in +extensions+ (without the dot, such as <tt>"txt"</tt>). Returns
      # the dialog.
      #
      # Windows and Linux show the filter's name. macOS shows the names
      # only in #save_file with two or more filters, in a format picker;
      # everywhere else there it merges every filter into one list of
      # file types. Each element of +extensions+ becomes a String with
      # +to_s+, as Rust's +ToString+ formats any value. On Linux, a NUL
      # byte in the name or an extension raises +ArgumentError+ with the
      # text rfd's portal backend would panic with; elsewhere rfd takes
      # it. AsyncFileDialog#add_filter
      # refuses the same way, although rfd's async portal dialog panics on
      # a thread of its own and its future then resolves to +nil+: no Ruby
      # input may panic the crate, and that panic prints to standard error.
      #
      # Mirrors rfd's <tt>FileDialog::add_filter</tt>
      # (<tt>src/file_dialog.rs:44-62</tt>).
      #
      # === Example
      #
      #   Ferro::Rfd::FileDialog.new.add_filter("Images", ["png", "jpg"]).pick_file
      def add_filter(name, extensions)
        live!
        @filters = [*@filters, Rfd.__send__(:filter, name, extensions)].freeze
        self
      end

      # Starts the dialog in +path+, a String or an object with +to_path+.
      # An empty path clears it, as rfd does. Returns the dialog.
      #
      # Supported on Linux, Windows, and macOS.
      #
      # Mirrors rfd's <tt>FileDialog::set_directory</tt>
      # (<tt>src/file_dialog.rs:64-76</tt>).
      #
      # === Example
      #
      #   Ferro::Rfd::FileDialog.new.set_directory(Dir.home).pick_file
      def set_directory(path)
        live!
        @directory = -File.path(path)
        self
      end

      # Fills in +file_name+ as the starting file name. Returns the dialog.
      #
      # Supported on Windows, Linux, and macOS.
      #
      # Mirrors rfd's <tt>FileDialog::set_file_name</tt>
      # (<tt>src/file_dialog.rs:78-85</tt>).
      #
      # === Example
      #
      #   Ferro::Rfd::FileDialog.new.set_file_name("report.csv").save_file
      def set_file_name(file_name)
        live!
        @file_name = Rfd.__send__(:string, file_name)
        self
      end

      # Titles the dialog +title+. Returns the dialog.
      #
      # Supported on Windows, Linux, and macOS (where it shows as the
      # panel's message). With rfd's GTK3 backend built (FEATURES), a NUL
      # byte raises +ArgumentError+ with the text rfd would panic with on
      # GTK's thread, where its panic would abort the process
      # (<tt>src/backend/gtk3/file_dialog/dialog_ffi.rs:26</tt>). GTK4
      # ends the title at the NUL byte instead, and the other backends pass
      # it on.
      #
      # Mirrors rfd's <tt>FileDialog::set_title</tt>
      # (<tt>src/file_dialog.rs:87-94</tt>).
      #
      # === Example
      #
      #   Ferro::Rfd::FileDialog.new.set_title("Choose a backup").pick_file
      def set_title(title)
        live!
        @title = Rfd.__send__(:text, title)
        self
      end

      # Keeps the dialog in front of +parent+'s window. Returns the dialog.
      #
      # rfd takes any value that can name its window and display. In Ruby
      # that is any object that answers +window_handle+ and
      # +display_handle+, each returning a handle value or +nil+ for one
      # it cannot give (rfd then has none). The handle values are
      # Win32WindowHandle, XlibWindowHandle, XcbWindowHandle,
      # WaylandWindowHandle, and AppKitWindowHandle for the window, and
      # WindowsDisplayHandle, XlibDisplayHandle, XcbDisplayHandle,
      # WaylandDisplayHandle, and AppKitDisplayHandle for the display. A value from another gem works too when its class is
      # named for the same raw-window-handle struct and answers that
      # struct's fields, so a window library's own handles cross as they
      # are. AppKitWindowHandle is the exception: ferro-rfd reads its
      # +window_number+, not raw-window-handle's +ns_view+ pointer, so a
      # library's own AppKit handle does not cross. Both are read now, as
      # rfd reads them.
      #
      # ferro-rfd binds only handles that cannot crash your process when
      # wrong. On Windows, Win32WindowHandle: an +HWND+, which Windows
      # checks. On Linux, XlibWindowHandle and XcbWindowHandle: an X11
      # window ID, which the portal receives as text. On macOS,
      # AppKitWindowHandle: a window number, which AppKit looks up when the
      # dialog runs. On Linux, WaylandWindowHandle too, which rfd compares
      # or ignores, except that the default build, the portal with Wayland,
      # would read a Wayland window with a Wayland display as libwayland
      # objects, so that build refuses the pair with +ArgumentError+
      # (WaylandWindowHandle says more). A handle rfd cannot use here
      # raises +ArgumentError+ with rfd's message: on Windows, any but
      # Win32WindowHandle; on macOS, any but AppKitWindowHandle. On Linux,
      # rfd ignores a handle it cannot use. Without a parent, rfd's macOS
      # async dialogs attach to the app's main window anyway.
      #
      # On macOS the window is looked up on the main thread, when the
      # dialog runs or #debug describes it. On the main thread that
      # happens at once. From another thread, the lookup and the dialog
      # run on the main thread through your running app, as rfd runs any
      # dialog from another thread, and wait for its run loop; with no
      # running app, the dialog raises Error, as rfd's panic would, and
      # #debug raises +ThreadError+. The main thread has to be in
      # its run loop for that wait to end: if it is blocked in Ruby
      # instead, say joining this thread, the call never returns, and
      # neither Ctrl-C nor Thread#kill reaches it, as with rfd's own hop. A number that names none of
      # your app's windows, or a window without a content view, raises
      # +ArgumentError+, where rfd would crash.
      #
      # The parent counts only while its window exists. Keep it open until
      # the dialog closes.
      #
      # Mirrors rfd's <tt>FileDialog::set_parent</tt>
      # (<tt>src/file_dialog.rs:96-108</tt>).
      #
      # === Example
      #
      #   Parent = Data.define(:window_handle, :display_handle)
      #   window = Parent.new(Ferro::Rfd::Win32WindowHandle.new(hwnd: my_hwnd),
      #     Ferro::Rfd::WindowsDisplayHandle.new)
      #   Ferro::Rfd::FileDialog.new.set_parent(window).pick_file
      def set_parent(parent)
        live!
        @parent = Rfd.__send__(:parent_pair, parent)
        self
      end

      # Lets the user create folders from the dialog when +can+ is +true+,
      # or forbids it when +false+. Returns the dialog. Anything else
      # raises +TypeError+, as Rust's type checker refuses anything but a
      # +bool+.
      #
      # Supported on macOS. Folder pickers there allow it unless you
      # forbid it.
      #
      # Mirrors rfd's <tt>FileDialog::set_can_create_directories</tt>
      # (<tt>src/file_dialog.rs:110-115</tt>).
      #
      # === Example
      #
      #   Ferro::Rfd::FileDialog.new.set_can_create_directories(false).pick_folder
      def set_can_create_directories(can)
        live!
        @can_create_directories = Rfd.__send__(:bool, can)
        self
      end

      # Shows hidden files in the dialog when +show+ is +true+, or hides
      # them when +false+. Returns the dialog. Anything else raises
      # +TypeError+, as Rust's type checker refuses anything but a +bool+.
      #
      # Supported on Windows, macOS, and Linux with the GTK3 backend. The
      # XDG portal and GTK4 backends ignore it. On Windows only +true+ has
      # an effect: it adds +FOS_FORCESHOWHIDDEN+, and +false+ leaves the
      # setting as Windows has it
      # (<tt>src/backend/win_cid/file_dialog/dialog_ffi.rs:290-297</tt>).
      #
      # Mirrors rfd's <tt>FileDialog::set_show_hidden_files</tt>
      # (<tt>src/file_dialog.rs:117-125</tt>).
      #
      # === Example
      #
      #   Ferro::Rfd::FileDialog.new.set_show_hidden_files(true).pick_file
      def set_show_hidden_files(show)
        live!
        @show_hidden_files = Rfd.__send__(:bool, show)
        self
      end

      # Labels the format picker that #save_file shows when two or more
      # filters are added. Returns the dialog. The label is
      # <tt>"Format:"</tt> unless you set one.
      #
      # Supported on macOS, the only platform with the picker; elsewhere
      # rfd ignores it.
      #
      # Mirrors rfd's <tt>FileDialog::set_format_label</tt>
      # (<tt>src/file_dialog.rs:127-133</tt>).
      #
      # === Example
      #
      #   Ferro::Rfd::FileDialog.new
      #     .add_filter("PNG", ["png"])
      #     .add_filter("JPEG", ["jpg", "jpeg"])
      #     .set_format_label("Save as:")
      #     .save_file
      def set_format_label(label)
        live!
        @format_label = Rfd.__send__(:string, label)
        self
      end

      # Asks the user for one file. Returns its path, or +nil+ if the user
      # cancels.
      #
      # Mirrors rfd's <tt>FileDialog::pick_file</tt>
      # (<tt>src/file_dialog.rs:144-147</tt>).
      #
      # === Example
      #
      #   path = Ferro::Rfd::FileDialog.new.pick_file
      #   puts File.read(path) if path
      def pick_file
        consume("FileDialog#pick_file")
        Native.file_dialog(:pick_file, settings)
      end

      # Asks the user for one or more files. Returns their paths, or +nil+
      # if the user cancels.
      #
      # Mirrors rfd's <tt>FileDialog::pick_files</tt>
      # (<tt>src/file_dialog.rs:149-152</tt>).
      #
      # === Example
      #
      #   Ferro::Rfd::FileDialog.new.pick_files&.each { |path| puts path }
      def pick_files
        consume("FileDialog#pick_files")
        Native.file_dialog(:pick_files, settings)
      end

      # Asks the user for one folder. Returns its path, or +nil+ if the
      # user cancels.
      #
      # Mirrors rfd's <tt>FileDialog::pick_folder</tt>
      # (<tt>src/file_dialog.rs:154-157</tt>).
      #
      # === Example
      #
      #   folder = Ferro::Rfd::FileDialog.new.pick_folder
      def pick_folder
        consume("FileDialog#pick_folder")
        Native.file_dialog(:pick_folder, settings)
      end

      # Asks the user for one or more folders. Returns their paths, or
      # +nil+ if the user cancels.
      #
      # Mirrors rfd's <tt>FileDialog::pick_folders</tt>
      # (<tt>src/file_dialog.rs:159-162</tt>).
      #
      # === Example
      #
      #   folders = Ferro::Rfd::FileDialog.new.pick_folders
      def pick_folders
        consume("FileDialog#pick_folders")
        Native.file_dialog(:pick_folders, settings)
      end

      # Asks the user where to save a file. Returns the path, or +nil+ if
      # the user cancels. Nothing is written; the path is yours to use.
      #
      # Filters work differently here on each platform:
      #
      # - On macOS, with one filter, every other file type is grayed out,
      #   whatever its extension. With two or more, a picker in the panel,
      #   labelled <tt>"Format:"</tt> unless you call
      #   #set_format_label, lists each filter by name, and choosing one
      #   sets the types allowed. If the user types no extension, macOS
      #   appends the first one of the chosen filter. If they type one it
      #   lacks, macOS says so.
      # - On Linux, filters only choose which existing files show. No
      #   extension is appended, and the user may type any.
      # - On Windows, a name without an extension gets the selected
      #   filter's. A name with the selected extension stays as typed. A
      #   name with another extension gets the selected one appended, as in
      #   <tt>test.png.txt</tt>.
      #
      # Mirrors rfd's <tt>FileDialog::save_file</tt>
      # (<tt>src/file_dialog.rs:180-201</tt>).
      #
      # === Example
      #
      #   path = Ferro::Rfd::FileDialog.new.add_filter("CSV", ["csv"]).save_file
      #   File.write(path, csv) if path
      def save_file
        consume("FileDialog#save_file")
        Native.file_dialog(:save_file, settings)
      end

      # rfd's +Debug+ text for this dialog, formatted by Rust, which shows
      # every option as rfd holds it. +inspect+ stays Ruby's.
      #
      # On macOS, with an AppKitWindowHandle parent, it looks the window up
      # as the dialog would, to show the content view rfd gets, and raises
      # what the dialog would. From another thread it waits for the
      # main thread's run loop, uninterruptibly, as #set_parent explains;
      # with no running app there, it raises +ThreadError+.
      #
      # Mirrors rfd's derived +Debug+ (<tt>src/file_dialog.rs:19</tt>).
      #
      # === Example
      #
      #   Ferro::Rfd::FileDialog.new.set_title("Open").debug
      #   # => "FileDialog { filters: [], starting_directory: None, file_name: None, title: Some(\"Open\"), ... }"
      def debug
        live!
        Native.file_dialog_debug(settings)
      end

      # The options, in the order the native layer takes them.
      private def settings
        [@filters, @directory, @file_name, @title, @parent, @can_create_directories, @show_hidden_files, @format_label]
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
