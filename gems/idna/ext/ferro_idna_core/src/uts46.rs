// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What the extension's bindings of idna's `uts46` module need that calls
//! nothing in Ruby (idna 1.1.0 `src/uts46.rs`).

use idna::uts46::{ProcessingError, ProcessingSuccess};

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the assertions of idna 1.1.0's AsciiDenyList::new
//   (src/uts46.rs:294-322), checked here before idna would panic

/// The assertion idna's `AsciiDenyList::new` would fail on `deny_list`, in
/// the order it checks each byte (`src/uts46.rs:301-321`), or `None`.
#[must_use]
pub fn refusal(deny_list: &str) -> Option<&'static str> {
    deny_list.bytes().find_map(|b| {
        if b >= 0x80 {
            Some("ASCII deny list must be ASCII.")
        } else if b == b'.' {
            Some("ASCII deny list must not contain the dot.")
        } else if b == b'-' {
            Some("ASCII deny list must not contain the hyphen.")
        } else if b.is_ascii_digit() {
            Some("ASCII deny list must not contain digits.")
        } else if b.is_ascii_alphabetic() {
            Some("ASCII deny list must not contain letters.")
        } else {
            None
        }
    })
}

// SPDX-SnippetEnd

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the message of the panic in idna 1.1.0's
//   From<PunycodeEncodeError> for ProcessingError (src/uts46.rs:441-447)

/// What idna 1.1.0 panics with when a write fails among a label's Punycode
/// digits.
///
/// `write_punycode_label` converts the failure with a `From` impl
/// that is `unreachable!` (`src/uts46.rs:108-115`, `:441-447`), where any
/// other failed write is `SinkError` (`:435-439`).
pub const FAILED_PUNYCODE_WRITE: &str = "internal error: entered unreachable code: \
    Punycode overflows should not be possible due to PUNYCODE_ENCODE_MAX_INPUT_LENGTH";

// SPDX-SnippetEnd

/// The name of the variant `ProcessingError::from(fmt::Error)` answers.
#[must_use]
pub fn from_fmt_error() -> &'static str {
    outcome_name(Err(ProcessingError::from(std::fmt::Error)))
}

/// The path, under `Uts46`, of the value or class `outcome` names.
#[must_use]
pub const fn outcome_name(outcome: Result<ProcessingSuccess, ProcessingError>) -> &'static str {
    match outcome {
        Ok(ProcessingSuccess::Passthrough) => "ProcessingSuccess::Passthrough",
        Ok(ProcessingSuccess::WroteToSink) => "ProcessingSuccess::WroteToSink",
        Err(ProcessingError::ValidityError) => "ProcessingError::ValidityError",
        Err(ProcessingError::SinkError) => "ProcessingError::SinkError",
    }
}

#[cfg(test)]
mod tests {
    use super::{from_fmt_error, outcome_name, refusal, FAILED_PUNYCODE_WRITE};
    use crate::{capture, debug_text, panic_of, Panic};
    use idna::uts46::{
        AsciiDenyList, DnsLength, ErrorPolicy, Hyphens, ProcessingError, ProcessingSuccess, Uts46,
    };

    /// The message `AsciiDenyList::new` panics with for `deny_list`.
    fn idnas_panic(deny_list: &str) -> String {
        let payload = std::panic::catch_unwind(|| AsciiDenyList::new(false, deny_list))
            .err()
            .expect("idna panics");
        panic_of(&payload).0
    }

    #[test]
    fn each_refusal_is_idnas_own_panic() {
        for list in ["é", ".", "-", "7", "q", "Q", "%-", "%a."] {
            assert_eq!(refusal(list), Some(idnas_panic(list).as_str()), "{list}");
        }
    }

    #[test]
    fn idna_accepts_what_is_not_refused() {
        assert_eq!(refusal(""), None);
        assert_eq!(refusal("%#/:<>?@[\\]^|"), None);
        assert!(AsciiDenyList::new(true, "%#/:<>?@[\\]^|") == AsciiDenyList::URL);
    }

    #[test]
    fn debug_texts_are_idnas_own() {
        let text = |value: &dyn std::fmt::Debug| debug_text(value).expect("no panic");
        assert_eq!(text(&ProcessingSuccess::Passthrough), "Passthrough");
        assert_eq!(text(&ProcessingSuccess::WroteToSink), "WroteToSink");
        assert_eq!(text(&ProcessingError::ValidityError), "ValidityError");
        assert_eq!(text(&ProcessingError::SinkError), "SinkError");
        for success in [
            ProcessingSuccess::Passthrough,
            ProcessingSuccess::WroteToSink,
        ] {
            assert_eq!(text(&success), format!("{success:?}"));
        }
        for error in [ProcessingError::ValidityError, ProcessingError::SinkError] {
            assert_eq!(text(&error), format!("{error:?}"));
        }
    }

    /// A sink that refuses every write.
    struct FailingSink;

    impl std::fmt::Write for FailingSink {
        fn write_str(&mut self, _: &str) -> std::fmt::Result {
            Err(std::fmt::Error)
        }
    }

    // A failed write is idna's SinkError (src/uts46.rs:428-439), which the
    // gem raises as the exception the Ruby sink raised, and its name is the
    // class that exception is for an object sink.
    #[test]
    fn a_failing_sink_is_idnas_sink_error() {
        let outcome = Uts46::new().process(
            "Bücher.example".as_bytes(),
            AsciiDenyList::URL,
            Hyphens::Allow,
            ErrorPolicy::FailFast,
            |_, _, _| true,
            &mut FailingSink,
            None,
        );
        assert_eq!(outcome, Err(ProcessingError::SinkError));
        assert_eq!(outcome_name(outcome), "ProcessingError::SinkError");
    }

    /// The numbers a Rust caller reads with `as`, which Ruby's `to_i`
    /// answers for each variant.
    #[test]
    fn integer_values_are_idnas_own_casts() {
        assert_eq!(Hyphens::Allow as isize, 0);
        assert_eq!(Hyphens::CheckFirstLast as isize, 1);
        assert_eq!(Hyphens::Check as isize, 2);
        assert_eq!(DnsLength::Ignore as isize, 0);
        assert_eq!(DnsLength::VerifyAllowRootDot as isize, 1);
        assert_eq!(DnsLength::Verify as isize, 2);
        assert_eq!(ErrorPolicy::FailFast as isize, 0);
        assert_eq!(ErrorPolicy::MarkErrors as isize, 1);
        assert_eq!(ProcessingSuccess::Passthrough as isize, 0);
        assert_eq!(ProcessingSuccess::WroteToSink as isize, 1);
        assert_eq!(ProcessingError::ValidityError as isize, 0);
        assert_eq!(ProcessingError::SinkError as isize, 1);
    }

    /// A sink that fails its `fail_at`th write, counted from 1, as a Ruby
    /// sink does whose `write` raises there.
    struct FailingAt {
        writes: Vec<String>,
        fail_at: usize,
    }

    impl std::fmt::Write for FailingAt {
        fn write_str(&mut self, piece: &str) -> std::fmt::Result {
            self.writes.push(piece.to_owned());
            if self.writes.len() == self.fail_at {
                Err(std::fmt::Error)
            } else {
                Ok(())
            }
        }
    }

    /// `bücher.example` converted to ASCII, into a sink that fails its
    /// `fail_at`th write: what idna answered or the panic it made, and the
    /// writes.
    fn to_ascii_failing_at(
        fail_at: usize,
    ) -> (
        Result<Result<ProcessingSuccess, ProcessingError>, Panic>,
        Vec<String>,
    ) {
        let mut sink = FailingAt {
            writes: Vec::new(),
            fail_at,
        };
        let outcome = capture(|| {
            Uts46::new().process(
                "bücher.example".as_bytes(),
                AsciiDenyList::URL,
                Hyphens::Allow,
                ErrorPolicy::FailFast,
                |_, _, _| false,
                &mut sink,
                None,
            )
        });
        (outcome, sink.writes)
    }

    // idna writes "xn--" itself and then its Punycode encoder writes the
    // label's letters, so a failure of the second write is SinkError and a
    // failure of the third, the "b", panics with the message the gem knows.
    #[test]
    fn a_failed_write_inside_punycode_panics_with_the_known_message() {
        let (outcome, writes) = to_ascii_failing_at(2);
        assert_eq!(outcome, Ok(Err(ProcessingError::SinkError)));
        assert_eq!(writes, ["", "xn--"]);

        let (outcome, writes) = to_ascii_failing_at(3);
        assert_eq!(outcome, Err(Panic(FAILED_PUNYCODE_WRITE.to_owned())));
        assert_eq!(writes, ["", "xn--", "b"]);
    }

    // `From<fmt::Error> for ProcessingError` (src/uts46.rs:435-439) is what
    // `?` applies to a failed write, so it answers what the failing sink
    // above drives idna to.
    #[test]
    fn a_fmt_error_becomes_idnas_sink_error() {
        assert_eq!(
            ProcessingError::from(std::fmt::Error),
            ProcessingError::SinkError
        );
        assert_eq!(from_fmt_error(), "ProcessingError::SinkError");
    }

    #[test]
    fn outcomes_name_their_variants() {
        assert_eq!(
            outcome_name(Ok(ProcessingSuccess::Passthrough)),
            "ProcessingSuccess::Passthrough"
        );
        assert_eq!(
            outcome_name(Ok(ProcessingSuccess::WroteToSink)),
            "ProcessingSuccess::WroteToSink"
        );
        assert_eq!(
            outcome_name(Err(ProcessingError::ValidityError)),
            "ProcessingError::ValidityError"
        );
        assert_eq!(
            outcome_name(Err(ProcessingError::SinkError)),
            "ProcessingError::SinkError"
        );
    }

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    // SPDX-License-Identifier: MIT OR Apache-2.0
    // SPDX-SnippetComment: the Debug texts of idna 1.1.0's ProcessingError
    //   (src/uts46.rs:421-433), which Ruby's messages copy

    #[test]
    fn processing_errors_debug_as_their_names() {
        assert_eq!(
            format!("{:?}", ProcessingError::ValidityError),
            "ValidityError"
        );
        assert_eq!(format!("{:?}", ProcessingError::SinkError), "SinkError");
    }

    // SPDX-SnippetEnd
}
