// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib

//! What a Ruby handle holds: raw-window-handle's fields, each as a number.
//!
//! A `RawWindowHandle` holds pointers, so it can't leave its thread, and a
//! Ruby handle is made of Integers that anyone may write. So a handle from
//! Ruby is a [`WindowNumbers`] or a [`DisplayNumbers`], which can cross to
//! the main thread, and whose pointers are numbers nobody has checked.
//!
//! The two tables below list every struct of raw-window-handle 0.6.2
//! (`src/lib.rs:121-209`, `:274-343`) with its fields and their types, and
//! the conversions come from them: to and from the crate's type, and to and
//! from Ruby's Integers, which the shared library reads and makes
//! ([`Source`], [`Written`]).

use std::ffi::{c_int, c_ulong, c_void};
use std::fmt::Debug;
use std::num::{NonZeroIsize, NonZeroU32, NonZeroUsize};
use std::ptr::NonNull;

use raw_window_handle::{
    AndroidDisplayHandle, AndroidNdkWindowHandle, AppKitDisplayHandle, DisplayHandle,
    DrmDisplayHandle, DrmWindowHandle, GbmDisplayHandle, GbmWindowHandle, HaikuDisplayHandle,
    HaikuWindowHandle, OhosDisplayHandle, OhosNdkWindowHandle, OrbitalDisplayHandle,
    OrbitalWindowHandle, RawDisplayHandle, RawWindowHandle, UiKitDisplayHandle, UiKitWindowHandle,
    WaylandDisplayHandle, WaylandWindowHandle, WebCanvasWindowHandle, WebDisplayHandle,
    WebOffscreenCanvasWindowHandle, WebWindowHandle, Win32WindowHandle, WinRtWindowHandle,
    WindowHandle, WindowsDisplayHandle, XcbDisplayHandle, XcbWindowHandle, XlibDisplayHandle,
    XlibWindowHandle,
};

use crate::Refusal;

/// Where a handle's numbers are read from: a Ruby object, by the names of
/// raw-window-handle's fields.
pub trait Source {
    /// A field's value, before it is a number.
    type Value: Copy;
    /// What a read fails with.
    type Error;

    /// The value of the field `name`.
    ///
    /// # Errors
    ///
    /// What the source raises.
    fn value(&self, name: &str) -> Result<Self::Value, Self::Error>;
    /// Whether `value` stands for `None`.
    fn is_none(&self, value: Self::Value) -> bool;
    /// `value` as an `i32`.
    ///
    /// # Errors
    ///
    /// The source's error for a value that isn't one.
    fn i32(&self, value: Self::Value) -> Result<i32, Self::Error>;
    /// `value` as a `u32`.
    ///
    /// # Errors
    ///
    /// The source's error for a value that isn't one.
    fn u32(&self, value: Self::Value) -> Result<u32, Self::Error>;
    /// `value` as a `u64`.
    ///
    /// # Errors
    ///
    /// The source's error for a value that isn't one.
    fn u64(&self, value: Self::Value) -> Result<u64, Self::Error>;
    /// `value` as an `isize`.
    ///
    /// # Errors
    ///
    /// The source's error for a value that isn't one.
    fn isize(&self, value: Self::Value) -> Result<isize, Self::Error>;
    /// `value` as a `usize`.
    ///
    /// # Errors
    ///
    /// The source's error for a value that isn't one.
    fn usize(&self, value: Self::Value) -> Result<usize, Self::Error>;
    /// The error for a zero where raw-window-handle holds a number that
    /// can't be zero.
    fn zero(&self) -> Self::Error;
}

/// A number for Ruby to make an Integer of, or `nil`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Written {
    /// `nil`, for `None`.
    Nothing,
    /// An `i32`.
    I32(i32),
    /// A `u32`.
    U32(u32),
    /// A `u64`.
    U64(u64),
    /// An `isize`.
    Isize(isize),
    /// A `usize`.
    Usize(usize),
}

/// The number a field holds.
pub trait Number: Copy {
    /// Reads the number `source`'s `value` stands for.
    ///
    /// # Errors
    ///
    /// The source's error for a value the field can't hold.
    fn read<S: Source>(source: &S, value: S::Value) -> Result<Self, S::Error>;
    /// The number for Ruby.
    fn write(self) -> Written;
}

macro_rules! number {
    ($($type:ident $written:ident)*) => ($(
        impl Number for $type {
            fn read<S: Source>(source: &S, value: S::Value) -> Result<Self, S::Error> {
                source.$type(value)
            }

            fn write(self) -> Written {
                Written::$written(self)
            }
        }
    )*);
}

number!(i32 I32 u32 U32 u64 U64 isize Isize usize Usize);

macro_rules! non_zero {
    ($type:ty, $inner:ty) => {
        impl Number for $type {
            fn read<S: Source>(source: &S, value: S::Value) -> Result<Self, S::Error> {
                Self::new(<$inner>::read(source, value)?).ok_or_else(|| source.zero())
            }

            fn write(self) -> Written {
                self.get().write()
            }
        }
    };
}

non_zero!(NonZeroU32, u32);
non_zero!(NonZeroIsize, isize);
non_zero!(NonZeroUsize, usize);

impl<N: Number> Number for Option<N> {
    fn read<S: Source>(source: &S, value: S::Value) -> Result<Self, S::Error> {
        if source.is_none(value) {
            Ok(None)
        } else {
            N::read(source, value).map(Some)
        }
    }

    fn write(self) -> Written {
        self.map_or(Written::Nothing, N::write)
    }
}

/// A field of raw-window-handle's, and the number it is in Ruby.
pub trait Field: Copy {
    /// The number.
    type Number: Number + Debug + Eq;
    /// Whether a crate could follow the number as a pointer.
    const POINTER: bool = false;

    /// The field's number.
    fn number(self) -> Self::Number;
    /// The field a number stands for.
    fn field(number: Self::Number) -> Self;
}

macro_rules! same {
    ($($type:ty)*) => ($(
        impl Field for $type {
            type Number = Self;

            fn number(self) -> Self {
                self
            }

            fn field(number: Self) -> Self {
                number
            }
        }
    )*);
}

same!(i32 u32 NonZeroU32 NonZeroIsize);
// A `c_ulong` is a `u32` on Windows.
#[cfg(not(windows))]
same!(u64);

impl Field for NonNull<c_void> {
    type Number = NonZeroUsize;
    const POINTER: bool = true;

    fn number(self) -> NonZeroUsize {
        self.expose_provenance()
    }

    fn field(number: NonZeroUsize) -> Self {
        Self::with_exposed_provenance(number)
    }
}

impl<F: Field> Field for Option<F> {
    type Number = Option<F::Number>;
    const POINTER: bool = F::POINTER;

    fn number(self) -> Self::Number {
        self.map(F::number)
    }

    fn field(number: Self::Number) -> Self {
        number.map(F::field)
    }
}

/// Defines an enum of numbers, with a variant for each of the crate's, from
/// a table of `Variant(Struct) new(the fields its `new` takes) set(the fields
/// it leaves for the caller to assign)`. The variants after `by hand` are
/// those whose numbers don't stand for the crate's fields one for one.
macro_rules! handles {
    (
        $(#[$doc:meta])*
        $numbers:ident of $raw:ident {
            $($variant:ident($struct:ident)
                new($($field:ident: $type:ty),*) set($($optional:ident: $optional_type:ty),*);)*
        }
        by hand {
            $($hand:ident($hand_struct:ident)($($hand_field:ident: $hand_type:ty),*);)?
        }
    ) => {
        $(#[$doc])*
        #[derive(Clone, Copy, Debug, PartialEq, Eq)]
        pub enum $numbers {
            $(
                #[doc = concat!("raw-window-handle's `", stringify!($struct), "`.")]
                #[allow(missing_docs)]
                $variant {
                    $($field: <$type as Field>::Number,)*
                    $($optional: <$optional_type as Field>::Number,)*
                },
            )*
            $(
                #[doc = concat!("What stands for raw-window-handle's `", stringify!($hand_struct), "`.")]
                #[allow(missing_docs)]
                $hand { $($hand_field: $hand_type,)* },
            )?
        }

        impl $numbers {
            /// The name of raw-window-handle's struct.
            #[must_use]
            pub const fn struct_name(&self) -> &'static str {
                match self {
                    $(Self::$variant { .. } => stringify!($struct),)*
                    $(Self::$hand { .. } => stringify!($hand_struct),)?
                }
            }

            /// The name of raw-window-handle's variant.
            #[must_use]
            pub const fn variant_name(&self) -> &'static str {
                match self {
                    $(Self::$variant { .. } => stringify!($variant),)*
                    $(Self::$hand { .. } => stringify!($hand),)?
                }
            }

            /// The numbers of the struct named `name` that `source` holds,
            /// or `None` where raw-window-handle has no such struct.
            ///
            /// # Errors
            ///
            /// The source's error for a field it lacks, or whose value the
            /// field can't hold.
            pub fn read<S: Source>(name: &str, source: &S) -> Result<Option<Self>, S::Error> {
                $(
                    if name == stringify!($struct) {
                        return Ok(Some(Self::$variant {
                            $($field: Number::read(source, source.value(stringify!($field))?)?,)*
                            $($optional: Number::read(source, source.value(stringify!($optional))?)?,)*
                        }));
                    }
                )*
                $(
                    if name == stringify!($hand_struct) {
                        return Ok(Some(Self::$hand {
                            $($hand_field: Number::read(source, source.value(stringify!($hand_field))?)?,)*
                        }));
                    }
                )?
                Ok(None)
            }

            /// The numbers, in the order of raw-window-handle's fields.
            #[must_use]
            pub fn write(self) -> Vec<Written> {
                match self {
                    $(Self::$variant { $($field,)* $($optional,)* } => {
                        vec![$($field.write(),)* $($optional.write(),)*]
                    })*
                    $(Self::$hand { $($hand_field,)* } => vec![$($hand_field.write(),)*],)?
                }
            }

            /// raw-window-handle's raw handle with these fields, or `None`
            /// where the numbers don't stand for its fields. As with any raw
            /// handle, nothing guarantees its pointers, which nobody has
            /// checked: hand it only to a crate that doesn't follow them.
            #[must_use]
            pub fn raw(self) -> Option<$raw> {
                match self {
                    $(Self::$variant { $($field,)* $($optional,)* } => {
                        #[allow(unused_mut)]
                        let mut handle = $struct::new($(Field::field($field)),*);
                        $(handle.$optional = Field::field($optional);)*
                        Some($raw::$variant(handle))
                    })*
                    $(Self::$hand { .. } => None,)?
                }
            }

            /// The numbers of `raw`'s fields, or `None` for a variant whose
            /// fields they can't stand for.
            fn of_raw(raw: $raw) -> Option<Self> {
                match raw {
                    $($raw::$variant(handle) => {
                        let _ = handle;
                        Some(Self::$variant {
                            $($field: Field::number(handle.$field),)*
                            $($optional: Field::number(handle.$optional),)*
                        })
                    })*
                    _ => None,
                }
            }

            /// Whether a field that isn't `None` is a pointer in
            /// raw-window-handle.
            #[must_use]
            pub fn has_pointer(self) -> bool {
                match self {
                    $(Self::$variant { $($field,)* $($optional,)* } => {
                        $(let _ = $field;)*
                        false
                            $(|| <$type as Field>::POINTER && $field.write() != Written::Nothing)*
                            $(|| <$optional_type as Field>::POINTER && $optional.write() != Written::Nothing)*
                    })*
                    $(Self::$hand { .. } => false,)?
                }
            }

            /// raw-window-handle's derived `Debug` of the struct in `raw`,
            /// without the variant around it.
            #[must_use]
            pub fn struct_debug(raw: $raw) -> String {
                match raw {
                    $($raw::$variant(handle) => format!("{handle:?}"),)*
                    $($raw::$hand(handle) => format!("{handle:?}"),)?
                    other => format!("{other:?}"),
                }
            }
        }
    };
}

type Pointer = NonNull<c_void>;

handles! {
    /// The numbers a window's Ruby handle holds. An `AppKit` window is its
    /// `windowNumber`, which `AppKit` looks up, where the crate's handle is a
    /// pointer to its view (`appkit.rs`).
    WindowNumbers of RawWindowHandle {
    UiKit(UiKitWindowHandle) new(ui_view: Pointer) set(ui_view_controller: Option<Pointer>);
    Orbital(OrbitalWindowHandle) new(window: Pointer) set();
    OhosNdk(OhosNdkWindowHandle) new(native_window: Pointer) set();
    Xlib(XlibWindowHandle) new(window: c_ulong) set(visual_id: c_ulong);
    Xcb(XcbWindowHandle) new(window: NonZeroU32) set(visual_id: Option<NonZeroU32>);
    Wayland(WaylandWindowHandle) new(surface: Pointer) set();
    Drm(DrmWindowHandle) new(plane: u32) set();
    Gbm(GbmWindowHandle) new(gbm_surface: Pointer) set();
    Win32(Win32WindowHandle) new(hwnd: NonZeroIsize) set(hinstance: Option<NonZeroIsize>);
    WinRt(WinRtWindowHandle) new(core_window: Pointer) set();
    Web(WebWindowHandle) new(id: u32) set();
    WebCanvas(WebCanvasWindowHandle) new(obj: Pointer) set();
    WebOffscreenCanvas(WebOffscreenCanvasWindowHandle) new(obj: Pointer) set();
    AndroidNdk(AndroidNdkWindowHandle) new(a_native_window: Pointer) set();
    Haiku(HaikuWindowHandle) new(b_window: Pointer) set(b_direct_window: Option<Pointer>);
    } by hand {
    AppKit(AppKitWindowHandle)(window_number: isize);
    }
}

handles! {
    /// The numbers a display's Ruby handle holds.
    DisplayNumbers of RawDisplayHandle {
    UiKit(UiKitDisplayHandle) new() set();
    AppKit(AppKitDisplayHandle) new() set();
    Orbital(OrbitalDisplayHandle) new() set();
    Ohos(OhosDisplayHandle) new() set();
    Xlib(XlibDisplayHandle) new(display: Option<Pointer>, screen: c_int) set();
    Xcb(XcbDisplayHandle) new(connection: Option<Pointer>, screen: c_int) set();
    Wayland(WaylandDisplayHandle) new(display: Pointer) set();
    Drm(DrmDisplayHandle) new(fd: i32) set();
    Gbm(GbmDisplayHandle) new(gbm_device: Pointer) set();
    Windows(WindowsDisplayHandle) new() set();
    Web(WebDisplayHandle) new() set();
    Android(AndroidDisplayHandle) new() set();
    Haiku(HaikuDisplayHandle) new() set();
    } by hand {}
}

/// The refusal of a variant that a later raw-window-handle adds, which
/// Cargo.toml's exact version keeps out.
fn unknown(raw: impl Debug) -> Refusal {
    Refusal::Argument(format!("no Ruby class stands for {raw:?}"))
}

impl WindowNumbers {
    /// The numbers of a window's handle, for Ruby. An `AppKit` window's is
    /// the `windowNumber` of the window its view is the content view of.
    ///
    /// # Errors
    ///
    /// For an `AppKit` handle, [`Refusal::OffMain`] off the main thread, and
    /// [`Refusal::Argument`] for a view that is no window's content view, or
    /// off macOS.
    pub fn of(handle: WindowHandle<'_>) -> Result<Self, Refusal> {
        match handle.as_raw() {
            #[cfg(target_os = "macos")]
            RawWindowHandle::AppKit(view) => crate::appkit::window_number(handle, view)
                .map(|window_number| Self::AppKit { window_number }),
            #[cfg(not(target_os = "macos"))]
            RawWindowHandle::AppKit(_) => Err(Refusal::Argument(crate::NO_APPKIT.to_owned())),
            raw => Self::of_raw(raw).ok_or_else(|| unknown(raw)),
        }
    }
}

impl DisplayNumbers {
    /// The numbers of a display's handle, for Ruby.
    ///
    /// # Errors
    ///
    /// [`Refusal::Argument`] for a kind of display this version of
    /// raw-window-handle lacks.
    pub fn of(handle: DisplayHandle<'_>) -> Result<Self, Refusal> {
        let raw = handle.as_raw();
        Self::of_raw(raw).ok_or_else(|| unknown(raw))
    }
}

#[cfg(test)]
mod tests {
    use super::{
        DisplayNumbers, NonZeroIsize, NonZeroU32, NonZeroUsize, Source, WindowNumbers, Written,
    };
    use std::cell::RefCell;

    /// Answers 5 for a field, 6 for the next, and so on, or each of `values`
    /// in turn, and keeps the names it was asked for.
    struct Fake {
        names: RefCell<Vec<String>>,
        value: fn(usize) -> Option<i32>,
    }

    impl Fake {
        fn new(value: fn(usize) -> Option<i32>) -> Self {
            Self {
                names: RefCell::default(),
                value,
            }
        }
    }

    fn counting(at: usize) -> Option<i32> {
        i32::try_from(at + 5).ok()
    }

    impl Source for Fake {
        type Value = Option<i32>;
        type Error = &'static str;

        fn value(&self, name: &str) -> Result<Option<i32>, &'static str> {
            let mut names = self.names.borrow_mut();
            names.push(name.to_owned());
            Ok((self.value)(names.len() - 1))
        }

        fn is_none(&self, value: Option<i32>) -> bool {
            value.is_none()
        }

        fn i32(&self, value: Option<i32>) -> Result<i32, &'static str> {
            value.ok_or("nil")
        }

        fn u32(&self, value: Option<i32>) -> Result<u32, &'static str> {
            self.i32(value)?.try_into().map_err(|_| "range")
        }

        fn u64(&self, value: Option<i32>) -> Result<u64, &'static str> {
            self.i32(value)?.try_into().map_err(|_| "range")
        }

        fn isize(&self, value: Option<i32>) -> Result<isize, &'static str> {
            self.i32(value)?.try_into().map_err(|_| "range")
        }

        fn usize(&self, value: Option<i32>) -> Result<usize, &'static str> {
            self.i32(value)?.try_into().map_err(|_| "range")
        }

        fn zero(&self) -> &'static str {
            "zero"
        }
    }

    /// Each window struct of raw-window-handle 0.6.2 but `AppKit`'s, with
    /// its fields in order, its text with the fields 5 and 6, and whether a
    /// field is a pointer (`src/lib.rs:128-208`).
    const WINDOWS: [(&str, &[&str], &str, bool); 15] = [
        (
            "UiKitWindowHandle",
            &["ui_view", "ui_view_controller"],
            "{ ui_view: 0x5, ui_view_controller: Some(0x6) }",
            true,
        ),
        ("OrbitalWindowHandle", &["window"], "{ window: 0x5 }", true),
        (
            "OhosNdkWindowHandle",
            &["native_window"],
            "{ native_window: 0x5 }",
            true,
        ),
        (
            "XlibWindowHandle",
            &["window", "visual_id"],
            "{ window: 5, visual_id: 6 }",
            false,
        ),
        (
            "XcbWindowHandle",
            &["window", "visual_id"],
            "{ window: 5, visual_id: Some(6) }",
            false,
        ),
        (
            "WaylandWindowHandle",
            &["surface"],
            "{ surface: 0x5 }",
            true,
        ),
        ("DrmWindowHandle", &["plane"], "{ plane: 5 }", false),
        (
            "GbmWindowHandle",
            &["gbm_surface"],
            "{ gbm_surface: 0x5 }",
            true,
        ),
        (
            "Win32WindowHandle",
            &["hwnd", "hinstance"],
            "{ hwnd: 5, hinstance: Some(6) }",
            false,
        ),
        (
            "WinRtWindowHandle",
            &["core_window"],
            "{ core_window: 0x5 }",
            true,
        ),
        ("WebWindowHandle", &["id"], "{ id: 5 }", false),
        ("WebCanvasWindowHandle", &["obj"], "{ obj: 0x5 }", true),
        (
            "WebOffscreenCanvasWindowHandle",
            &["obj"],
            "{ obj: 0x5 }",
            true,
        ),
        (
            "AndroidNdkWindowHandle",
            &["a_native_window"],
            "{ a_native_window: 0x5 }",
            true,
        ),
        (
            "HaikuWindowHandle",
            &["b_window", "b_direct_window"],
            "{ b_window: 0x5, b_direct_window: Some(0x6) }",
            true,
        ),
    ];

    #[test]
    fn each_window_struct_crosses_with_every_field() {
        for (name, fields, text, pointer) in WINDOWS {
            let source = Fake::new(counting);
            let numbers = WindowNumbers::read(name, &source).expect(name).expect(name);
            assert_eq!(*source.names.borrow(), fields, "{name}");
            assert_eq!(numbers.struct_name(), name);
            assert_eq!(numbers.write().len(), fields.len(), "{name}");
            let raw = numbers.raw().expect(name);
            assert_eq!(WindowNumbers::struct_debug(raw), format!("{name} {text}"));
            assert_eq!(
                format!("{raw:?}"),
                format!("{}({name} {text})", numbers.variant_name())
            );
            assert_eq!(WindowNumbers::of_raw(raw), Some(numbers));
            assert_eq!(numbers.has_pointer(), pointer, "{name}");
            assert_eq!(numbers.look_up().is_ok(), !pointer, "{name}");
        }
    }

    /// As `WINDOWS`, for the displays (`src/lib.rs:281-342`).
    const DISPLAYS: [(&str, &[&str], &str, bool); 13] = [
        ("UiKitDisplayHandle", &[], "", false),
        ("AppKitDisplayHandle", &[], "", false),
        ("OrbitalDisplayHandle", &[], "", false),
        ("OhosDisplayHandle", &[], "", false),
        (
            "XlibDisplayHandle",
            &["display", "screen"],
            " { display: Some(0x5), screen: 6 }",
            true,
        ),
        (
            "XcbDisplayHandle",
            &["connection", "screen"],
            " { connection: Some(0x5), screen: 6 }",
            true,
        ),
        (
            "WaylandDisplayHandle",
            &["display"],
            " { display: 0x5 }",
            true,
        ),
        ("DrmDisplayHandle", &["fd"], " { fd: 5 }", false),
        (
            "GbmDisplayHandle",
            &["gbm_device"],
            " { gbm_device: 0x5 }",
            true,
        ),
        ("WindowsDisplayHandle", &[], "", false),
        ("WebDisplayHandle", &[], "", false),
        ("AndroidDisplayHandle", &[], "", false),
        ("HaikuDisplayHandle", &[], "", false),
    ];

    #[test]
    fn each_display_struct_crosses_with_every_field() {
        for (name, fields, text, pointer) in DISPLAYS {
            let source = Fake::new(counting);
            let numbers = DisplayNumbers::read(name, &source)
                .expect(name)
                .expect(name);
            assert_eq!(*source.names.borrow(), fields, "{name}");
            assert_eq!(numbers.struct_name(), name);
            assert_eq!(numbers.write().len(), fields.len(), "{name}");
            let raw = numbers.raw().expect(name);
            assert_eq!(DisplayNumbers::struct_debug(raw), format!("{name}{text}"));
            assert_eq!(
                format!("{raw:?}"),
                format!("{}({name}{text})", numbers.variant_name())
            );
            assert_eq!(DisplayNumbers::of_raw(raw), Some(numbers));
            assert_eq!(numbers.has_pointer(), pointer, "{name}");
            assert_eq!(numbers.look_up().is_ok(), !pointer, "{name}");
        }
    }

    #[test]
    fn a_name_of_no_struct_reads_nothing() {
        let source = Fake::new(counting);
        assert_eq!(WindowNumbers::read("MirWindowHandle", &source), Ok(None));
        assert_eq!(DisplayNumbers::read("XlibWindowHandle", &source), Ok(None));
        assert!(source.names.borrow().is_empty());
    }

    #[test]
    fn an_appkit_window_is_its_number_and_no_raw_handle() {
        let numbers = WindowNumbers::read("AppKitWindowHandle", &Fake::new(|_| Some(-1)));
        assert_eq!(
            numbers,
            Ok(Some(WindowNumbers::AppKit { window_number: -1 }))
        );
        let numbers = WindowNumbers::AppKit { window_number: 7 };
        assert_eq!(numbers.write(), [Written::Isize(7)]);
        assert_eq!(
            (numbers.struct_name(), numbers.variant_name()),
            ("AppKitWindowHandle", "AppKit")
        );
        assert_eq!(numbers.raw(), None);
        assert!(!numbers.has_pointer());
    }

    /// Rust's types refuse a zero where a field is `NonZero` or `NonNull`,
    /// and take a missing number only where it is an `Option`.
    #[test]
    fn a_field_refuses_what_its_type_cannot_hold() {
        let window = |name, value| WindowNumbers::read(name, &Fake::new(value));
        assert_eq!(window("Win32WindowHandle", |_| Some(0)), Err("zero"));
        assert_eq!(window("XcbWindowHandle", |_| Some(0)), Err("zero"));
        assert_eq!(window("WaylandWindowHandle", |_| Some(0)), Err("zero"));
        assert_eq!(window("WaylandWindowHandle", |_| None), Err("nil"));
        assert_eq!(
            window("Win32WindowHandle", |at| (at == 0).then_some(9)),
            Ok(Some(WindowNumbers::Win32 {
                hwnd: NonZeroIsize::new(9).expect("9"),
                hinstance: None
            }))
        );
        assert_eq!(
            window("XlibWindowHandle", |_| Some(0)),
            Ok(Some(WindowNumbers::Xlib {
                window: 0,
                visual_id: 0
            }))
        );
        assert_eq!(
            DisplayNumbers::read("XlibDisplayHandle", &Fake::new(|at| (at == 1).then_some(0))),
            Ok(Some(DisplayNumbers::Xlib {
                display: None,
                screen: 0
            }))
        );
    }

    /// A display whose pointer is `None` holds none.
    #[test]
    fn a_missing_pointer_is_no_pointer() {
        let display = DisplayNumbers::Xlib {
            display: None,
            screen: 0,
        };
        assert!(!display.has_pointer());
        assert!(display.look_up().is_ok());
    }

    #[test]
    fn each_number_is_written_as_what_it_is() {
        let numbers = WindowNumbers::Xcb {
            window: NonZeroU32::new(5).expect("5"),
            visual_id: None,
        };
        assert_eq!(numbers.write(), [Written::U32(5), Written::Nothing]);
        let surface = NonZeroUsize::new(16).expect("16");
        assert_eq!(
            WindowNumbers::Wayland { surface }.write(),
            [Written::Usize(16)]
        );
        assert_eq!(DisplayNumbers::Drm { fd: -1 }.write(), [Written::I32(-1)]);
    }
}
