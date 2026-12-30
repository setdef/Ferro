# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# set_parent reads a parent's window_handle and display_handle, as
# ferro-raw_window_handle's handles of every kind raw-window-handle 0.6.2
# has. A kind crosses as Integers only as far
# as rfd never follows it as a pointer; otherwise the gem resolves it
# itself: an AppKit window by its number, and a Wayland surface with its
# display refused where rfd would read both as libwayland objects
# (ext/ferro_rfd_core/src/handles.rs).
class TestHandles < Minitest::Test
  include RfdSuite

  RWH = Ferro::RawWindowHandle

  WIN32 = RWH::Win32WindowHandle.new(hwnd: 0x40A2C, hinstance: nil)
  XLIB = RWH::XlibWindowHandle.new(window: 0x3A00007, visual_id: 0)
  XCB = RWH::XcbWindowHandle.new(window: 0x3A00007, visual_id: 33)
  APPKIT = RWH::AppKitWindowHandle.new(window_number: 4242)
  WAYLAND = RWH::WaylandWindowHandle.new(surface: 0x10)
  WAYLAND_DISPLAY = RWH::WaylandDisplayHandle.new(display: 0x20)

  # Handles from another gem, named for raw-window-handle's structs as
  # Tokra's are (gems/rfd/docs/contributors/design.md, "The protocol, and handles
  # from any gem").
  module Elsewhere
    Win32WindowHandle = Data.define(:hwnd, :hinstance)
    XcbWindowHandle = Data.define(:window, :visual_id)
    XlibDisplayHandle = Data.define(:display, :screen)
    WindowsDisplayHandle = Data.define
    AppKitWindowHandle = Data.define(:ns_view)
    WaylandWindowHandle = Data.define(:surface)
    GbmWindowHandle = Data.define(:gbm_surface)
    MirWindowHandle = Data.define(:surface)
    UiKitWindowHandle = Data.define(:ui_view, :ui_view_controller)
    OrbitalWindowHandle = Data.define(:window)
    OhosNdkWindowHandle = Data.define(:native_window)
    WinRtWindowHandle = Data.define(:core_window)
    WebCanvasWindowHandle = Data.define(:obj)
    WebOffscreenCanvasWindowHandle = Data.define(:obj)
    AndroidNdkWindowHandle = Data.define(:a_native_window)
    HaikuWindowHandle = Data.define(:b_window, :b_direct_window)
    WaylandDisplayHandle = Data.define(:display)
    GbmDisplayHandle = Data.define(:gbm_device)
  end

  # The kinds no backend rfd builds for Linux, Windows, or macOS can use
  # (raw-window-handle 0.6.2 src/lib.rs:121-209, :274-343), each with the
  # text rfd's Debug prints for it inside RawWindowHandle or
  # RawDisplayHandle.
  OTHER_WINDOWS = {
    RWH::UiKitWindowHandle.new(ui_view: 0x10, ui_view_controller: 0x20) =>
      "UiKit(UiKitWindowHandle { ui_view: 0x10, ui_view_controller: Some(0x20) })",
    RWH::OrbitalWindowHandle.new(window: 0x10) => "Orbital(OrbitalWindowHandle { window: 0x10 })",
    RWH::OhosNdkWindowHandle.new(native_window: 0x10) =>
      "OhosNdk(OhosNdkWindowHandle { native_window: 0x10 })",
    RWH::DrmWindowHandle.new(plane: 0) => "Drm(DrmWindowHandle { plane: 0 })",
    RWH::GbmWindowHandle.new(gbm_surface: 0x10) => "Gbm(GbmWindowHandle { gbm_surface: 0x10 })",
    RWH::WinRtWindowHandle.new(core_window: 0x10) => "WinRt(WinRtWindowHandle { core_window: 0x10 })",
    RWH::WebWindowHandle.new(id: 1) => "Web(WebWindowHandle { id: 1 })",
    RWH::WebCanvasWindowHandle.new(obj: 0x10) => "WebCanvas(WebCanvasWindowHandle { obj: 0x10 })",
    RWH::WebOffscreenCanvasWindowHandle.new(obj: 0x10) =>
      "WebOffscreenCanvas(WebOffscreenCanvasWindowHandle { obj: 0x10 })",
    RWH::AndroidNdkWindowHandle.new(a_native_window: 0x10) =>
      "AndroidNdk(AndroidNdkWindowHandle { a_native_window: 0x10 })",
    RWH::HaikuWindowHandle.new(b_window: 0x10, b_direct_window: nil) =>
      "Haiku(HaikuWindowHandle { b_window: 0x10, b_direct_window: None })",
  }.freeze

  OTHER_DISPLAYS = {
    RWH::UiKitDisplayHandle.new => "UiKit(UiKitDisplayHandle)",
    RWH::OrbitalDisplayHandle.new => "Orbital(OrbitalDisplayHandle)",
    RWH::OhosDisplayHandle.new => "Ohos(OhosDisplayHandle)",
    RWH::DrmDisplayHandle.new(fd: -1) => "Drm(DrmDisplayHandle { fd: -1 })",
    RWH::GbmDisplayHandle.new(gbm_device: 0x10) => "Gbm(GbmDisplayHandle { gbm_device: 0x10 })",
    RWH::WebDisplayHandle.new => "Web(WebDisplayHandle)",
    RWH::AndroidDisplayHandle.new => "Android(AndroidDisplayHandle)",
    RWH::HaikuDisplayHandle.new => "Haiku(HaikuDisplayHandle)",
  }.freeze

  # A subclass keeps its kind through its ancestor's name.
  class MyWin32 < RWH::Win32WindowHandle
  end

  # What rfd panics with for a handle it cannot use here
  # (src/backend/win_cid/file_dialog/dialog_ffi.rs:171,
  # src/backend/macos/utils.rs:43), verbatim, as std's unreachable! words
  # it; a Rust test in the core drives the real panic.
  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2022 Bartłomiej Maryńczak
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: rfd 0.18.0's unreachable! messages, verbatim
  REFUSED = {
    windows: "internal error: entered unreachable code: unsupported window handle, expected: Windows",
    macos: "internal error: entered unreachable code: unsupported window handle, expected: MacOS",
  }.freeze
  # SPDX-SnippetEnd

  # Sets +parent+ on a new +builder+, whose Debug text then holds +debug+,
  # as rfd's set_parent takes any parent. On a platform outside +reaching+,
  # rfd's terminal method would panic on it with REFUSED's message, so the
  # gem's raises that as ArgumentError before rfd sees the parent.
  private def assert_parent(reaching, parent, debug, builder: Ferro::Rfd::FileDialog)
    subject = builder.new.set_parent(parent)
    assert_includes subject.debug, debug
    return if reaching.include?(PLATFORM)

    assert_refused REFUSED.fetch(PLATFORM), subject
  end

  # Calls +subject+'s terminal method where no dialog opens, and checks
  # that it raises ArgumentError with +message+. Where the gem failed to
  # refuse, rfd's own panic raises Ferro::Rfd::Error instead.
  private def assert_refused(message, subject)
    error = assert_raises(ArgumentError) do
      where_no_dialog_opens { subject.respond_to?(:show) ? subject.show : subject.pick_file }
    end
    assert_equal message, error.message
  end

  def test_a_win32_parent_reaches_rfd_where_rfd_takes_it
    parent = Parent.new(RWH::Win32WindowHandle.new(hwnd: 7, hinstance: 9), RWH::WindowsDisplayHandle.new)

    assert_parent %i[linux windows], parent, "parent: Some(Win32(Win32WindowHandle { hwnd: 7, hinstance: Some(9) })), " \
      "parent_display: Some(Windows(WindowsDisplayHandle))"
    assert_parent %i[linux windows], Parent.new(RWH::Win32WindowHandle.new(7), nil),
      "parent: Some(Win32(Win32WindowHandle { hwnd: 7, hinstance: None }))"
  end

  def test_x11_parents_reach_rfd_on_linux_and_are_refused_elsewhere
    xlib = Parent.new(XLIB, RWH::XlibDisplayHandle.new(display: nil, screen: 0))
    xcb = Parent.new(XCB, RWH::XcbDisplayHandle.new(connection: 0x10, screen: 1))

    assert_parent %i[linux], xlib, "parent: Some(Xlib(XlibWindowHandle { window: 60817415, visual_id: 0 })), " \
      "parent_display: Some(Xlib(XlibDisplayHandle { display: None, screen: 0 }))"
    assert_parent %i[linux], xcb, "parent: Some(Xcb(XcbWindowHandle { window: 60817415, visual_id: Some(33) }))",
      builder: Ferro::Rfd::MessageDialog
    assert_parent %i[linux], Parent.new(RWH::XlibWindowHandle.new(5), nil),
      "parent: Some(Xlib(XlibWindowHandle { window: 5, visual_id: 0 }))"
    assert_parent %i[linux], Parent.new(RWH::XcbWindowHandle.new(5), nil),
      "parent: Some(Xcb(XcbWindowHandle { window: 5, visual_id: None }))"
  end

  BUILDERS = [
    Ferro::Rfd::FileDialog,
    Ferro::Rfd::AsyncFileDialog,
    Ferro::Rfd::MessageDialog,
    Ferro::Rfd::AsyncMessageDialog,
  ].freeze

  FILE_BUILDERS = [Ferro::Rfd::FileDialog, Ferro::Rfd::AsyncFileDialog].freeze

  # rfd's portal built with wayland reads a Wayland window and display as
  # libwayland objects for a file dialog (src/backend/xdg_desktop_portal/
  # window_identifier/mod.rs:33-38), which no Integer can be checked to be,
  # so that build's file dialogs refuse the pair in their terminal methods
  # (gems/rfd/docs/contributors/design.md, "Wayland"). rfd's set_parent
  # copies the pair without reading it, so set_parent takes it and Debug
  # shows it.
  if READS_WAYLAND
    def test_the_portal_with_wayland_refuses_a_wayland_window_with_a_wayland_display
      FILE_BUILDERS.each do |builder|
        subject = builder.new.set_parent(Parent.new(WAYLAND, WAYLAND_DISPLAY))
        assert_includes subject.debug, "parent: Some(Wayland(WaylandWindowHandle { surface: 0x10 })), " \
          "parent_display: Some(Wayland(WaylandDisplayHandle { display: 0x20 }))"
        assert_refused "a Wayland window with a Wayland display is refused: rfd's portal backend would read " \
          "both addresses as libwayland objects, and Ruby cannot check that they are; ferro-rfd built " \
          "without its wayland feature, or with GTK, takes them", subject
      end
    end
  end

  # rfd's portal message dialogs run zenity, which takes no parent, and
  # never read the parent (src/backend/xdg_desktop_portal.rs:292-320), so
  # a message dialog takes the Wayland pair in every Linux build: with no
  # zenity on PATH, it answers Cancel.
  if PORTAL
    def test_a_message_dialog_takes_a_wayland_window_with_a_wayland_display
      parent = Parent.new(WAYLAND, WAYLAND_DISPLAY)
      pair = "parent: Some(Wayland(WaylandWindowHandle { surface: 0x10 })), " \
        "parent_display: Some(Wayland(WaylandDisplayHandle { display: 0x20 }))"
      sync = Ferro::Rfd::MessageDialog.new.set_parent(parent)
      async = Ferro::Rfd::AsyncMessageDialog.new.set_parent(parent)

      assert_includes sync.debug, pair
      assert_includes async.debug, pair
      assert_same Ferro::Rfd::MessageDialogResult::Cancel, where_no_dialog_opens { sync.show }
      assert_same Ferro::Rfd::MessageDialogResult::Cancel, where_no_dialog_opens { async.show.value }
    end
  end

  # Every other Linux build compares the surface (GTK3) or ignores it, and
  # the portal with wayland matches no other pair with a Wayland window
  # (window_identifier/mod.rs:39-41), so these reach rfd as they are;
  # Windows and macOS refuse a Wayland window. A Wayland display alone is
  # no window, so every platform takes it.
  def test_wayland_handles_reach_rfd_wherever_it_takes_them
    alone = Parent.new(WAYLAND, nil)
    beside_x11 = Parent.new(Elsewhere::WaylandWindowHandle.new(surface: 0x30),
      RWH::XlibDisplayHandle.new(display: nil, screen: 0))

    assert_parent %i[linux], alone, "parent: Some(Wayland(WaylandWindowHandle { surface: 0x10 })), parent_display: None"
    assert_parent %i[linux], beside_x11, "parent: Some(Wayland(WaylandWindowHandle { surface: 0x30 }))",
      builder: Ferro::Rfd::MessageDialog
    assert_parent %i[linux macos windows], Parent.new(nil, WAYLAND_DISPLAY),
      "parent: None, parent_display: Some(Wayland(WaylandDisplayHandle { display: 0x20 }))"
    taking_the_pair = READS_WAYLAND ? BUILDERS - FILE_BUILDERS : BUILDERS
    taking_the_pair.each do |builder|
      assert_parent %i[linux], Parent.new(WAYLAND, WAYLAND_DISPLAY),
        "parent: Some(Wayland(WaylandWindowHandle { surface: 0x10 })), " \
          "parent_display: Some(Wayland(WaylandDisplayHandle { display: 0x20 }))", builder:
    end
  end

  # Windows and macOS panic on a window handle of another system. Linux
  # takes every kind, which the portal and GTK ignore if they cannot use
  # it, so there nothing is refused.
  def test_a_handle_rfd_would_panic_on_is_refused_with_rfds_message
    refused = {
      windows: [XLIB, XCB, WAYLAND, APPKIT],
      macos: [WIN32, XLIB, XCB, WAYLAND],
      linux: [],
    }.fetch(PLATFORM)
    # AppKit's window is no kind macOS takes by number alone (it must name a window of the app).
    taken = { windows: [WIN32], macos: [], linux: [WIN32, XLIB, XCB, WAYLAND, APPKIT] }.fetch(PLATFORM)

    refused.each do |handle|
      BUILDERS.each { |builder| assert_refused REFUSED.fetch(PLATFORM), builder.new.set_parent(Parent.new(handle, nil)) }
    end
    taken.each do |handle|
      BUILDERS.each { |builder| assert_instance_of builder, builder.new.set_parent(Parent.new(handle, nil)) }
    end
  end

  # rfd's portal and GTK backends ignore a window of these kinds
  # (src/backend/xdg_desktop_portal/window_identifier/mod.rs:39-41,
  # src/backend/gtk3/utils.rs:179, src/backend/gtk4.rs:251), and its
  # Windows and macOS backends panic on one before they read it. So Linux
  # takes each as it is, and Windows and macOS refuse each with rfd's text.
  def test_a_window_of_another_kind_reaches_rfd_on_linux_and_is_refused_elsewhere
    OTHER_WINDOWS.each do |handle, debug|
      BUILDERS.each do |builder|
        assert_parent %i[linux], Parent.new(handle, nil), "parent: Some(#{debug}), parent_display: None", builder:
      end
    end
    assert_parent %i[linux], Parent.new(Elsewhere::GbmWindowHandle.new(gbm_surface: 0x30), nil),
      "parent: Some(Gbm(GbmWindowHandle { gbm_surface: 0x30 }))"
  end

  # rfd reads a display only beside a Wayland window, in the portal built
  # with wayland, so a display of any of these kinds reaches rfd anywhere.
  def test_a_display_of_another_kind_reaches_rfd_everywhere
    OTHER_DISPLAYS.each do |handle, debug|
      assert_parent %i[linux macos windows], Parent.new(nil, handle), "parent: None, parent_display: Some(#{debug})"
    end
  end

  # Each address raw-window-handle holds as a NonNull pointer is not zero
  # in Rust; the handle is converted before the platform's refusal, so
  # every platform says so. The gem's classes can't hold a zero, so these
  # are a project's own.
  def test_a_zero_address_of_another_kind_raises_range_error
    windows = [
      Elsewhere::UiKitWindowHandle.new(ui_view: 0, ui_view_controller: nil),
      Elsewhere::UiKitWindowHandle.new(ui_view: 0x10, ui_view_controller: 0),
      Elsewhere::OrbitalWindowHandle.new(window: 0),
      Elsewhere::OhosNdkWindowHandle.new(native_window: 0),
      Elsewhere::GbmWindowHandle.new(gbm_surface: 0),
      Elsewhere::WinRtWindowHandle.new(core_window: 0),
      Elsewhere::WebCanvasWindowHandle.new(obj: 0),
      Elsewhere::WebOffscreenCanvasWindowHandle.new(obj: 0),
      Elsewhere::AndroidNdkWindowHandle.new(a_native_window: 0),
      Elsewhere::HaikuWindowHandle.new(b_window: 0, b_direct_window: nil),
      Elsewhere::HaikuWindowHandle.new(b_window: 0x10, b_direct_window: 0),
    ]

    windows.each do |handle|
      error = assert_raises(RangeError) { Ferro::Rfd::FileDialog.new.set_parent(Parent.new(handle, nil)) }
      assert_equal "number would be zero for non-zero type", error.message
    end
    error = assert_raises(RangeError) do
      Ferro::Rfd::FileDialog.new.set_parent(Parent.new(nil, Elsewhere::GbmDisplayHandle.new(gbm_device: 0)))
    end
    assert_equal "number would be zero for non-zero type", error.message
  end

  # A nil handle is rfd's None, which every platform takes.
  def test_a_parent_without_handles_leaves_rfd_with_none
    debug = Ferro::Rfd::FileDialog.new.set_parent(Parent.new(nil, nil)).debug

    assert_includes debug, "parent: None, parent_display: None"
  end

  # raw-window-handle holds these as NonZero integers. The handle is
  # converted before the platform's refusal, so every platform says so.
  def test_a_zero_where_rust_needs_non_zero_raises_range_error
    zeroes = [
      Elsewhere::Win32WindowHandle.new(hwnd: 0, hinstance: nil),
      Elsewhere::Win32WindowHandle.new(hwnd: 1, hinstance: 0),
      Elsewhere::XcbWindowHandle.new(window: 0, visual_id: nil),
      Elsewhere::XcbWindowHandle.new(window: 1, visual_id: 0),
      Elsewhere::WaylandWindowHandle.new(surface: 0),
    ]

    zeroes.each do |handle|
      error = assert_raises(RangeError) { Ferro::Rfd::FileDialog.new.set_parent(Parent.new(handle, nil)) }
      assert_equal "number would be zero for non-zero type", error.message
    end
    error = assert_raises(RangeError) do
      Ferro::Rfd::FileDialog.new.set_parent(Parent.new(nil, Elsewhere::WaylandDisplayHandle.new(display: 0)))
    end
    assert_equal "number would be zero for non-zero type", error.message
  end

  def test_a_value_that_is_no_handle_raises_type_error
    assert_raises(TypeError) { Ferro::Rfd::FileDialog.new.set_parent(Parent.new(0x40A2C, nil)) }
    assert_raises(TypeError) { Ferro::Rfd::FileDialog.new.set_parent(Parent.new(nil, WIN32)) }
  end

  # The portal ignores an AppKit window, so it is no parent there, and
  # nothing looks it up (gems/rfd/docs/contributors/design.md, "AppKit windows by
  # number"); Windows refuses it, and macOS looks the number up when rfd's
  # Debug text or dialog needs it, so one that names no window of the app
  # is a wrong argument.
  def test_an_appkit_window_is_looked_up_on_macos_and_no_parent_elsewhere
    parent = Parent.new(APPKIT, RWH::AppKitDisplayHandle.new)

    case PLATFORM
    when :linux
      assert_includes Ferro::Rfd::FileDialog.new.set_parent(parent).debug,
        "parent: None, parent_display: Some(AppKit(AppKitDisplayHandle))"
    when :windows
      assert_refused REFUSED[:windows], Ferro::Rfd::FileDialog.new.set_parent(parent)
    when :macos
      error = assert_raises(ArgumentError) { Ferro::Rfd::FileDialog.new.set_parent(parent).debug }
      assert_equal "no window of this app has window number 4242", error.message
    end
  end

  # On macOS rfd refuses these kinds, and the refusal names the kind the
  # gem read: rfd's message, not a TypeError.
  def test_handles_from_another_gem_are_read_by_kind
    win32 = Parent.new(Elsewhere::Win32WindowHandle.new(hwnd: 7, hinstance: nil), Elsewhere::WindowsDisplayHandle.new)
    subclass = Parent.new(MyWin32.new(hwnd: 8, hinstance: 9), nil)
    xcb = Parent.new(Elsewhere::XcbWindowHandle.new(window: 5, visual_id: nil),
      Elsewhere::XlibDisplayHandle.new(display: nil, screen: 2))

    case PLATFORM
    when :windows
      assert_includes Ferro::Rfd::FileDialog.new.set_parent(win32).debug,
        "parent: Some(Win32(Win32WindowHandle { hwnd: 7, hinstance: None })), " \
          "parent_display: Some(Windows(WindowsDisplayHandle))"
      assert_includes Ferro::Rfd::FileDialog.new.set_parent(subclass).debug,
        "Win32WindowHandle { hwnd: 8, hinstance: Some(9) }"
    when :macos
      [win32, subclass, xcb].each do |parent|
        assert_refused REFUSED[:macos], Ferro::Rfd::FileDialog.new.set_parent(parent)
      end
    else
      assert_includes Ferro::Rfd::FileDialog.new.set_parent(xcb).debug,
        "parent: Some(Xcb(XcbWindowHandle { window: 5, visual_id: None })), " \
          "parent_display: Some(Xlib(XlibDisplayHandle { display: None, screen: 2 }))"
      assert_includes Ferro::Rfd::FileDialog.new.set_parent(subclass).debug,
        "parent: Some(Win32(Win32WindowHandle { hwnd: 8, hinstance: Some(9) })), parent_display: None"
    end
  end

  # raw-window-handle 0.6.2 has no Mir window, and a kind needs a name.
  def test_a_handle_of_no_kind_or_no_name_raises_type_error
    unnamed = Data.define(:hwnd, :hinstance).new(hwnd: 7, hinstance: nil)

    [Elsewhere::MirWindowHandle.new(surface: 0x10), unnamed].each do |handle|
      error = assert_raises(TypeError) { Ferro::Rfd::FileDialog.new.set_parent(Parent.new(handle, nil)) }
      assert_equal "wrong argument type #{handle.class} (expected a window handle)", error.message
    end
    error = assert_raises(TypeError) { Ferro::Rfd::FileDialog.new.set_parent(Parent.new(nil, BasicObject.new)) }
    assert_equal "wrong argument type BasicObject (expected a display handle)", error.message
  end

  # Tokra's AppKit value answers ns_view; ferro-rfd reads window_number.
  def test_a_handle_missing_a_field_of_its_kind_raises_no_method_error
    handle = Elsewhere::AppKitWindowHandle.new(ns_view: 0x10)

    error = assert_raises(NoMethodError) { Ferro::Rfd::FileDialog.new.set_parent(Parent.new(handle, nil)) }
    assert_equal :window_number, error.name
  end

  def test_a_parent_must_answer_both_handles
    assert_raises(NoMethodError) { Ferro::Rfd::FileDialog.new.set_parent(Object.new) }
  end

  # ferro-rfd's handle classes are ferro-raw_window_handle's, so it has none.
  def test_the_gem_has_no_handle_classes_of_its_own
    assert_empty Ferro::Rfd.constants.grep(/(?:Window|Display)Handle\z/)
  end

  # A parent may answer the crate's borrowed or raw handles, as another Ferro
  # gem's window does.
  def test_the_crates_borrowed_and_raw_handles_are_parents
    raw = RWH::RawWindowHandle.from(WIN32)
    display = RWH::DisplayHandle.windows
    [RWH::WindowHandle.borrow_raw(raw), raw].each do |window|
      [display, display.as_raw].each do |shown|
        subject = Ferro::Rfd::FileDialog.new.set_parent(Parent.new(window, shown))

        assert_includes subject.debug, "parent: Some(Win32(Win32WindowHandle { hwnd: 264748, hinstance: None })), " \
          "parent_display: Some(Windows(WindowsDisplayHandle))"
      end
    end
  end

  # rfd reads each handle with the trait's method and keeps none that answers
  # Err (src/file_dialog.rs:105-106). A Ruby parent answers Err by raising the
  # crate's HandleError.
  def test_a_handle_error_is_no_handle
    parent = Object.new
    def parent.window_handle = raise(Ferro::RawWindowHandle::HandleError::Unavailable)
    def parent.display_handle = raise(Ferro::RawWindowHandle::HandleError::NotSupported)

    BUILDERS.each do |builder|
      assert_includes builder.new.set_parent(parent).debug, "parent: None, parent_display: None"
    end
  end

  def test_any_other_error_from_a_parent_is_raised
    parent = Object.new
    def parent.window_handle = raise(IOError, "closed")
    def parent.display_handle = nil

    error = assert_raises(IOError) { Ferro::Rfd::FileDialog.new.set_parent(parent) }
    assert_equal "closed", error.message
  end

  # rfd's set_parent copies the raw handles, so a change to the object the
  # parent answered reaches no dialog.
  def test_set_parent_copies_the_handle_as_it_is_then
    handle = Struct.new(:hwnd, :hinstance)
    stub = Class.new(handle) do
      def self.name = "Win32WindowHandle"
    end
    answered = stub.new(7, nil)
    subject = Ferro::Rfd::FileDialog.new.set_parent(Parent.new(answered, nil))
    answered.hwnd = 9

    assert_includes subject.debug, "Win32WindowHandle { hwnd: 7, hinstance: None }"
  end

  # A frozen dialog with a parent is shareable between Ractors.
  def test_a_dialog_with_a_parent_can_be_made_shareable
    subject = Ferro::Rfd::FileDialog.new.set_parent(Parent.new(WIN32, RWH::WindowsDisplayHandle.new))

    assert Ractor.shareable?(Ractor.make_shareable(subject))
  end
end
