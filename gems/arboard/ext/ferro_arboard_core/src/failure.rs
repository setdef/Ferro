// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Why a call into arboard failed, and what Ruby raises for it.

use std::any::Any;
use std::panic::{self, AssertUnwindSafe};

/// Why a call into arboard failed.
#[derive(Debug)]
pub enum Failure {
    /// arboard returned an error.
    Arboard(arboard::Error),
    /// arboard panicked, with this message.
    Panic(String),
}

/// Runs `operation`, catching a panic as `Failure::Panic`.
///
/// # Errors
///
/// `Failure::Arboard` with the error `operation` returned, and
/// `Failure::Panic` for a panic in it.
pub fn capture<T>(operation: impl FnOnce() -> Result<T, arboard::Error>) -> Result<T, Failure> {
    match panic::catch_unwind(AssertUnwindSafe(operation)) {
        Ok(result) => result.map_err(Failure::Arboard),
        Err(payload) => Err(Failure::Panic(panic_message(payload.as_ref()))),
    }
}

/// The message a panic carried, worded as Rust's default panic hook words
/// a payload that is not a string.
#[must_use]
pub fn panic_message(payload: &(dyn Any + Send)) -> String {
    payload
        .downcast_ref::<&str>()
        .map(|message| (*message).to_owned())
        .or_else(|| payload.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "Box<dyn Any>".to_owned())
}

/// The Ruby class a failure raises, as a name under `Ferro::Arboard::Error`
/// (`None` for the base class), and the argument its constructor takes.
///
/// Unit variants get the crate's `Display` text as their message.
/// `Unknown` gets its description, and its Ruby class formats the message
/// as arboard does (`src/common.rs:62`). `Error` is `#[non_exhaustive]`
/// (`src/common.rs:19`), so a variant a later arboard adds raises the base
/// class with its `Display` text; arboard 3.7.0 has no such variant, so the
/// fallback arm cannot be reached or tested until one exists. A panic
/// raises the base class too, since arboard never returned it.
#[must_use]
pub fn class_and_message(failure: &Failure) -> (Option<&'static str>, String) {
    let error = match failure {
        Failure::Panic(message) => return (None, format!("arboard panicked: {message}")),
        Failure::Arboard(error) => error,
    };
    let variant = match error {
        arboard::Error::ContentNotAvailable => "ContentNotAvailable",
        arboard::Error::ClipboardNotSupported => "ClipboardNotSupported",
        arboard::Error::ClipboardOccupied => "ClipboardOccupied",
        arboard::Error::ConversionFailure => "ConversionFailure",
        arboard::Error::Unknown { description } => return (Some("Unknown"), description.clone()),
        _ => return (None, error.to_string()),
    };
    (Some(variant), error.to_string())
}

/// What the three methods of std's `Error` answer for `error`, each error
/// as its `Display` text.
///
/// `description` and `cause` are deprecated, and
/// bound all the same, as the translation table's row for std's `Error`
/// has it.
#[allow(deprecated)]
#[must_use]
pub fn std_answers(error: &dyn std::error::Error) -> (String, Option<String>, Option<String>) {
    (
        error.description().to_owned(),
        error.source().map(ToString::to_string),
        error.cause().map(ToString::to_string),
    )
}

#[cfg(test)]
mod tests {
    use super::{capture, class_and_message, std_answers, Failure};
    use std::borrow::Cow;

    #[test]
    fn capture_passes_values_and_errors_through() {
        assert!(matches!(capture(|| Ok(7)), Ok(7)));
        assert!(matches!(
            capture::<()>(|| Err(arboard::Error::ClipboardOccupied)),
            Err(Failure::Arboard(arboard::Error::ClipboardOccupied))
        ));
    }

    #[test]
    fn capture_turns_panics_into_failures() {
        let literal = capture::<()>(|| panic!("boom"));
        assert!(matches!(literal, Err(Failure::Panic(message)) if message == "boom"));

        // A message built at run time is a String payload; literal arguments
        // would be folded into a &'static str.
        let built = capture::<()>(|| {
            panic!(
                "{} {}",
                std::hint::black_box("bad"),
                std::hint::black_box(7)
            )
        });
        assert!(matches!(built, Err(Failure::Panic(message)) if message == "bad 7"));

        let other = capture::<()>(|| std::panic::panic_any(7_u8));
        assert!(matches!(other, Err(Failure::Panic(message)) if message == "Box<dyn Any>"));
    }

    #[test]
    fn each_variant_raises_its_own_class_with_the_display_text() {
        for (error, name) in [
            (arboard::Error::ContentNotAvailable, "ContentNotAvailable"),
            (
                arboard::Error::ClipboardNotSupported,
                "ClipboardNotSupported",
            ),
            (arboard::Error::ClipboardOccupied, "ClipboardOccupied"),
            (arboard::Error::ConversionFailure, "ConversionFailure"),
        ] {
            let message = error.to_string();
            assert_eq!(
                class_and_message(&Failure::Arboard(error)),
                (Some(name), message)
            );
        }
    }

    #[test]
    fn unknown_raises_its_class_with_the_description() {
        let failure = Failure::Arboard(arboard::Error::Unknown {
            description: "pasteboard unavailable".to_owned(),
        });
        assert_eq!(
            class_and_message(&failure),
            (Some("Unknown"), "pasteboard unavailable".to_owned())
        );
    }

    #[test]
    fn a_panic_raises_the_base_class_with_its_message() {
        assert_eq!(
            class_and_message(&Failure::Panic("boom".to_owned())),
            (None, "arboard panicked: boom".to_owned())
        );
    }

    /// arboard's `impl std::error::Error for Error {}` is empty
    /// (`src/common.rs:67`), so each variant answers the trait's defaults:
    /// std's `description` text, and no source or cause.
    #[test]
    fn every_error_answers_the_defaults_of_stds_error() {
        for error in [
            arboard::Error::ContentNotAvailable,
            arboard::Error::ClipboardNotSupported,
            arboard::Error::ClipboardOccupied,
            arboard::Error::ConversionFailure,
            arboard::Error::Unknown {
                description: "pasteboard unavailable".to_owned(),
            },
        ] {
            assert_eq!(
                std_answers(&error),
                (
                    "description() is deprecated; use Display".to_owned(),
                    None,
                    None
                ),
                "{error:?}"
            );
        }
    }

    /// An error that holds another answers it from `source`, and `cause`
    /// follows it, so the gem raises where it has no Ruby value for one.
    #[test]
    fn an_error_with_a_source_answers_it_for_source_and_cause() {
        #[derive(Debug)]
        struct Outer;
        impl std::fmt::Display for Outer {
            fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
                write!(f, "outer")
            }
        }
        impl std::error::Error for Outer {
            fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
                Some(&arboard::Error::ClipboardOccupied)
            }
        }
        let (_, source, cause) = std_answers(&Outer);
        assert_eq!(
            source.as_deref(),
            Some("The native clipboard is not accessible due to being held by another party.")
        );
        assert_eq!(cause, source);
    }

    #[test]
    fn error_debug_is_arboards_debug_text() {
        // arboard's hand-written Debug: the variant, then the Display text
        // in quotes, and `Unknown { .. }` for the struct variant
        // (`src/common.rs:69-90`).
        let cases = [
            (
                arboard::Error::ContentNotAvailable,
                "ContentNotAvailable - \"The clipboard contents were not available in the requested format or the clipboard is empty.\"",
            ),
            (
                arboard::Error::ClipboardNotSupported,
                "ClipboardNotSupported - \"The selected clipboard is not supported with the current system configuration.\"",
            ),
            (
                arboard::Error::ClipboardOccupied,
                "ClipboardOccupied - \"The native clipboard is not accessible due to being held by another party.\"",
            ),
            (
                arboard::Error::ConversionFailure,
                "ConversionFailure - \"The image or the text that was about the be transferred to/from the clipboard could not be converted to the appropriate format.\"",
            ),
            (
                arboard::Error::Unknown {
                    description: "x".to_owned(),
                },
                "Unknown { .. } - \"Unknown error while interacting with the clipboard: x\"",
            ),
        ];
        for (error, text) in cases {
            assert_eq!(format!("{error:?}"), text);
        }
    }

    #[test]
    fn image_data_debug_is_arboards_derived_debug() {
        let bytes = [255, 0, 0, 255, 0, 255, 0, 255];
        let image = arboard::ImageData {
            width: 2,
            height: 1,
            bytes: Cow::Borrowed(&bytes),
        };
        assert_eq!(
            format!("{image:?}"),
            "ImageData { width: 2, height: 1, bytes: [255, 0, 0, 255, 0, 255, 0, 255] }"
        );
    }

    #[cfg(all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    ))]
    #[test]
    fn linux_clipboard_kind_debug_is_arboards_derived_debug() {
        use arboard::LinuxClipboardKind;
        assert_eq!(format!("{:?}", LinuxClipboardKind::Clipboard), "Clipboard");
        assert_eq!(format!("{:?}", LinuxClipboardKind::Primary), "Primary");
        assert_eq!(format!("{:?}", LinuxClipboardKind::Secondary), "Secondary");
    }

    /// `LinuxClipboardKind#to_i` answers what `as u8` gives for each
    /// variant, in the order arboard declares them
    /// (`src/platform/linux/mod.rs:104-122`), so an arboard release that
    /// reorders them fails here.
    #[cfg(all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    ))]
    #[test]
    fn linux_clipboard_kind_as_u8_counts_the_variants_from_zero() {
        use arboard::LinuxClipboardKind;
        assert_eq!(
            [
                LinuxClipboardKind::Clipboard as u8,
                LinuxClipboardKind::Primary as u8,
                LinuxClipboardKind::Secondary as u8,
            ],
            [0, 1, 2]
        );
    }

    /// The Ruby error classes copy these messages (`lib/ferro/arboard/error.rb`);
    /// this pins them to the crate, so an arboard upgrade that rewords one
    /// fails here.
    #[test]
    fn display_text_matches_the_ruby_defaults() {
        assert_eq!(
            arboard::Error::ContentNotAvailable.to_string(),
            "The clipboard contents were not available in the requested format or the clipboard is empty."
        );
        assert_eq!(
            arboard::Error::ClipboardNotSupported.to_string(),
            "The selected clipboard is not supported with the current system configuration."
        );
        assert_eq!(
            arboard::Error::ClipboardOccupied.to_string(),
            "The native clipboard is not accessible due to being held by another party."
        );
        assert_eq!(
            arboard::Error::ConversionFailure.to_string(),
            "The image or the text that was about the be transferred to/from the clipboard could not be converted to the appropriate format."
        );
        assert_eq!(
            arboard::Error::Unknown {
                description: "x".to_owned()
            }
            .to_string(),
            "Unknown error while interacting with the clipboard: x"
        );
    }
}
