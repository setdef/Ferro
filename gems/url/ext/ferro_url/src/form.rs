// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `form_urlencoded` 1.2.3, which url re-exports as `url::form_urlencoded`
//! (url 2.5.9 `src/lib.rs:151`): `Serializer` over a String target
//! (`gems/url/docs/contributors/design.md`, "Serializer"). Its iterators,
//! `parse` and `byte_serialize`, are in `iter.rs`.
//!
//! A `Serializer` operation crosses as `[name, args...]`, and runs on a
//! fresh `form_urlencoded` `Serializer` each time, as the Ruby `Serializer`
//! holds its target, its start position, and its encoding override itself.
//! Each operation but `clear` only pushes onto the target, so Ruby asks for
//! the text it pushes (`form_serialize_tail`) and appends it in place.

use std::borrow::Cow;
use std::cell::RefCell;
use std::collections::VecDeque;

use form_urlencoded::{Serializer, Target};
use magnus::{function, prelude::*, Error, RArray, RModule, RString, Ruby, Symbol};

use crate::{error, guarded};

/// One `Serializer` method (`form_urlencoded` `src/lib.rs:233-325`).
pub enum Operation {
    /// Nothing: `query_pairs_mut()` alone, which adds the `?` url writes
    /// when it makes the serializer (url `src/lib.rs:1700-1718`).
    None,
    Clear,
    AppendPair(String, String),
    AppendKeyOnly(String),
    ExtendPairs(Vec<(String, String)>),
    ExtendKeysOnly(Vec<String>),
}

impl Operation {
    /// The operation a Ruby `[name, args...]` names.
    pub fn from_ruby(ruby: &Ruby, operation: RArray) -> Result<Self, Error> {
        let name: Symbol = operation.entry(0)?;
        Ok(match name.name()?.as_ref() {
            "none" => Self::None,
            "clear" => Self::Clear,
            "append_pair" => Self::AppendPair(operation.entry(1)?, operation.entry(2)?),
            "append_key_only" => Self::AppendKeyOnly(operation.entry(1)?),
            "extend_pairs" => Self::ExtendPairs(operation.entry(1)?),
            "extend_keys_only" => Self::ExtendKeysOnly(operation.entry(1)?),
            other => {
                return Err(Error::new(
                    ruby.exception_arg_error(),
                    format!("no Serializer method {other}"),
                ))
            }
        })
    }

    /// The most the operation can lengthen its target by, with each text
    /// encoded as its UTF-8: `byte_serialize` writes at most three bytes for
    /// each byte (`src/lib.rs:135-163`), and a pair adds an `&` and an `=`,
    /// a name alone an `&` (`src/lib.rs:347-385`). `clear` only cuts. With
    /// an encoding override, `Encodings::growth` counts what it encodes.
    pub fn growth(&self) -> usize {
        const fn text(text: &str) -> usize {
            text.len().saturating_mul(3)
        }
        const fn pair(name: &str, value: &str) -> usize {
            text(name).saturating_add(text(value)).saturating_add(2)
        }
        const fn key(name: &str) -> usize {
            text(name).saturating_add(1)
        }
        match self {
            Self::None | Self::Clear => 0,
            Self::AppendPair(name, value) => pair(name, value),
            Self::AppendKeyOnly(name) => key(name),
            Self::ExtendPairs(pairs) => pairs.iter().fold(0, |sum, (name, value)| {
                sum.saturating_add(pair(name, value))
            }),
            Self::ExtendKeysOnly(names) => names
                .iter()
                .fold(0, |sum, name| sum.saturating_add(key(name))),
        }
    }

    /// Runs the operation on `serializer`, through `form_urlencoded`'s own
    /// method.
    pub fn apply<T: Target>(&self, serializer: &mut Serializer<'_, T>) {
        match self {
            Self::None => {}
            Self::Clear => {
                serializer.clear();
            }
            Self::AppendPair(name, value) => {
                serializer.append_pair(name, value);
            }
            Self::AppendKeyOnly(name) => {
                serializer.append_key_only(name);
            }
            Self::ExtendPairs(pairs) => {
                serializer.extend_pairs(pairs);
            }
            Self::ExtendKeysOnly(names) => {
                serializer.extend_keys_only::<_, String>(names);
            }
        }
    }
}

/// Makes `encode` an encoding override for every lifetime of its input,
/// as `form_urlencoded`'s `EncodingOverride` asks (`src/lib.rs:425`).
pub const fn encoder<F: for<'b> Fn(&'b str) -> Cow<'b, [u8]>>(encode: F) -> F {
    encode
}

/// The encodings a Ruby callable gave for an operation's names and values,
/// computed before `form_urlencoded` runs, in the order it encodes them
/// (`gems/url/docs/contributors/design.md`, "`ParseOptions` and callbacks"),
/// so no Ruby code runs while a `Url` is locked.
pub struct Encodings {
    given: bool,
    queue: RefCell<VecDeque<(String, Vec<u8>)>>,
    mismatch: RefCell<Option<String>>,
}

impl Encodings {
    /// The encodings, as `[[input, bytes], ...]`, or `None` for no
    /// encoding override. Each entry is copied out of Ruby at once.
    pub fn from_ruby(encodings: Option<RArray>) -> Result<Self, Error> {
        let mut queue = VecDeque::new();
        if let Some(entries) = encodings {
            for entry in entries {
                let entry = RArray::try_convert(entry)?;
                let input: String = entry.entry(0)?;
                let bytes: RString = entry.entry(1)?;
                queue.push_back((input, bytes.to_bytes().to_vec()));
            }
        }
        Ok(Self {
            given: encodings.is_some(),
            queue: RefCell::new(queue),
            mismatch: RefCell::new(None),
        })
    }

    /// No encoding override, for the tests that run an operation on a `Url`
    /// without Ruby.
    #[cfg(test)]
    pub const fn none() -> Self {
        Self {
            given: false,
            queue: RefCell::new(VecDeque::new()),
            mismatch: RefCell::new(None),
        }
    }

    /// Whether there is an encoding override.
    pub const fn is_some(&self) -> bool {
        self.given
    }

    /// The most the encodings can add beyond what `Operation::growth`
    /// counts: `form_urlencoded` writes each text as `encoder` answers it,
    /// either a queued encoding or the text itself, which the operation
    /// already counts, at most three bytes for each byte.
    pub fn growth(&self) -> usize {
        self.queue.borrow().iter().fold(0, |sum, (_, bytes)| {
            sum.saturating_add(bytes.len().saturating_mul(3))
        })
    }

    /// The override `form_urlencoded` calls: the next encoding, checked
    /// against the text `form_urlencoded` asks for.
    pub fn encoder(&self) -> impl for<'b> Fn(&'b str) -> Cow<'b, [u8]> + '_ {
        encoder(move |text| {
            let next = self.queue.borrow_mut().pop_front();
            match next {
                Some((input, bytes)) if input == text => Cow::Owned(bytes),
                other => {
                    self.mismatch.borrow_mut().get_or_insert_with(|| {
                        format!(
                            "form_urlencoded encoded {text:?} where ferro-url expected {:?}",
                            other.map(|(input, _)| input)
                        )
                    });
                    Cow::Borrowed(text.as_bytes())
                }
            }
        })
    }

    /// `Ok`, unless `form_urlencoded` asked for other texts than the ones
    /// encoded for it, which would mean a `form_urlencoded` this gem does not
    /// know: then the message for `Error`. Rust values only, as it runs
    /// under a `Url`'s lock.
    pub fn finish(&self) -> Result<(), String> {
        let mismatch = self.mismatch.borrow_mut().take().or_else(|| {
            self.queue
                .borrow()
                .front()
                .map(|(input, _)| format!("form_urlencoded never encoded {input:?}"))
        });
        mismatch.map_or(Ok(()), Err)
    }
}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: 2013-2016 The rust-url developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the expression form_urlencoded 1.2.3's
//   Serializer::for_suffix clamps its start with (src/lib.rs:222-224)

/// The start `Serializer::for_suffix` keeps for `start_position` over a
/// target of `target_len` bytes: past the end is the end
/// (`src/lib.rs:222-224`).
pub fn suffix_start(target_len: usize, start_position: usize) -> usize {
    start_position.min(target_len)
}

// SPDX-SnippetEnd

/// What `Serializer::clear` panics with for a start position inside a
/// character of its target: std's `String::truncate` asserts a character
/// boundary (`form_urlencoded` `src/lib.rs:236-239`), or `None`. Only
/// `clear` truncates, so only `clear` panics on such a start; `for_suffix`
/// and the appends accept it.
pub fn clear_refusal(target: &str, start_position: usize) -> Option<String> {
    (!target.is_char_boundary(start_position))
        .then(|| "assertion failed: self.is_char_boundary(new_len)".to_owned())
}

/// Why `operation` would panic on `target` from `start_position`, or
/// `None`: a start inside a character panics in `clear`, and only there.
/// The operation's `for_suffix` clamps the start first, which matters
/// only for a String the Ruby caller has shortened since.
fn refusal(target: &str, start_position: usize, operation: &Operation) -> Option<String> {
    match operation {
        Operation::Clear => clear_refusal(target, suffix_start(target.len(), start_position)),
        _ => None,
    }
}

/// The start a `Serializer::for_suffix(target, start_position)` keeps, which
/// the Ruby `Serializer` stores (`gems/url/docs/contributors/design.md`,
/// "Serializer").
fn form_suffix_start(target: RString, start_position: usize) -> usize {
    suffix_start(target.len(), start_position)
}

/// One `Serializer::for_suffix(&mut target, start_position)` operation
/// (`src/lib.rs:208-345`): the target's text afterwards.
fn form_serialize(
    ruby: &Ruby,
    target: String,
    start_position: usize,
    operation: RArray,
    encodings: Option<RArray>,
) -> Result<String, Error> {
    let operation = Operation::from_ruby(ruby, operation)?;
    if let Some(message) = refusal(&target, start_position, &operation) {
        return Err(Error::new(ruby.exception_arg_error(), message));
    }
    let encodings = Encodings::from_ruby(encodings)?;
    guarded(ruby, move || {
        let mut target = target;
        {
            let encode = encodings.encoder();
            let mut serializer = Serializer::for_suffix(&mut target, start_position);
            if encodings.is_some() {
                serializer.encoding_override(Some(&encode));
            }
            operation.apply(&mut serializer);
        }
        encodings.finish().map_err(|message| error(ruby, message))?;
        Ok(target)
    })
}

/// The text one `Serializer` operation but `clear` appends
/// (`form_urlencoded` `src/lib.rs:247-325`), for a target whose suffix from
/// the start position is empty or not, so that Ruby appends it to the
/// target in place. Every such operation only pushes, and pushes a `&`
/// first only when the target is longer than the start position
/// (`src/lib.rs:366-370`), so a target of one byte or none, with the start
/// at 0, gets the same `&` as the real one.
fn form_serialize_tail(
    ruby: &Ruby,
    has_suffix: bool,
    operation: RArray,
    encodings: Option<RArray>,
) -> Result<String, Error> {
    let operation = Operation::from_ruby(ruby, operation)?;
    if matches!(operation, Operation::Clear) {
        return Err(Error::new(
            ruby.exception_arg_error(),
            "clear appends nothing",
        ));
    }
    let encodings = Encodings::from_ruby(encodings)?;
    guarded(ruby, move || {
        tail(has_suffix, &operation, &encodings).map_err(|message| error(ruby, message))
    })
}

/// What `operation` appends, run on `form_urlencoded` over a stand-in for
/// the target, or why it cannot run.
fn tail(has_suffix: bool, operation: &Operation, encodings: &Encodings) -> Result<String, String> {
    let mut target = String::from(if has_suffix { "x" } else { "" });
    let prefix = target.len();
    {
        let encode = encodings.encoder();
        let mut serializer = Serializer::for_suffix(&mut target, 0);
        if encodings.is_some() {
            serializer.encoding_override(Some(&encode));
        }
        operation.apply(&mut serializer);
    }
    encodings.finish()?;
    target.drain(..prefix);
    Ok(target)
}

pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("form_suffix_start", function!(form_suffix_start, 2))?;
    native.define_singleton_method("form_serialize", function!(form_serialize, 4))?;
    native.define_singleton_method("form_serialize_tail", function!(form_serialize_tail, 3))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{clear_refusal, refusal, suffix_start, tail, Encodings, Operation};
    use form_urlencoded::Serializer;
    use std::cell::RefCell;
    use std::collections::VecDeque;

    fn encodings(pairs: &[(&str, &[u8])]) -> Encodings {
        Encodings {
            given: true,
            queue: RefCell::new(
                pairs
                    .iter()
                    .map(|(input, bytes)| ((*input).to_owned(), bytes.to_vec()))
                    .collect(),
            ),
            mismatch: RefCell::new(None),
        }
    }

    fn serialize(operation: &Operation, encodings: &Encodings) -> String {
        let mut target = String::new();
        {
            let encode = encodings.encoder();
            let mut serializer = Serializer::new(&mut target);
            serializer.encoding_override(Some(&encode));
            operation.apply(&mut serializer);
        }
        target
    }

    /// An override's answer can be longer than the text, and
    /// `Encodings::growth` counts it, three bytes for each byte.
    #[test]
    fn an_override_writes_no_more_than_the_growth_counted() {
        let operation = Operation::AppendPair("x".to_owned(), "y".to_owned());
        let encoded = encodings(&[("x", &[0xFF; 8]), ("y", b" ")]);
        let growth = operation.growth() + encoded.growth();
        let written = serialize(&operation, &encoded).len();
        assert_eq!(written, 26);
        assert!(written <= growth, "{written} > {growth}");
    }

    #[test]
    fn replayed_encodings_reach_form_urlencoded_in_its_order() {
        let replay = encodings(&[("a", b"A"), ("b", b"B"), ("c", b"C"), ("d", b"D")]);
        let operation = Operation::ExtendPairs(vec![
            ("a".to_owned(), "b".to_owned()),
            ("c".to_owned(), "d".to_owned()),
        ]);
        assert_eq!(serialize(&operation, &replay), "A=B&C=D");
        assert!(replay.mismatch.borrow().is_none());
        assert!(replay.queue.borrow().is_empty());
    }

    #[test]
    fn an_encoding_for_other_text_is_a_mismatch() {
        let replay = encodings(&[("x", b"X")]);
        let operation = Operation::AppendKeyOnly("a".to_owned());
        assert_eq!(serialize(&operation, &replay), "a");
        assert_eq!(
            replay.mismatch.borrow().as_deref(),
            Some("form_urlencoded encoded \"a\" where ferro-url expected Some(\"x\")")
        );
    }

    #[test]
    fn an_encoding_never_asked_for_is_a_failure() {
        let replay = encodings(&[("a", b"A"), ("b", b"B")]);
        let operation = Operation::AppendKeyOnly("a".to_owned());
        assert_eq!(serialize(&operation, &replay), "A");
        assert_eq!(
            replay.finish(),
            Err("form_urlencoded never encoded \"b\"".to_owned())
        );
        let exact = encodings(&[("a", b"A")]);
        serialize(&operation, &exact);
        assert_eq!(exact.finish(), Ok(()));
    }

    #[test]
    fn a_start_inside_a_character_is_refused_only_for_clear_with_its_panic() {
        assert_eq!(clear_refusal("é", 0), None);
        assert_eq!(clear_refusal("é", 2), None);
        let message = clear_refusal("é", 1).expect("refused");
        let payload = std::panic::catch_unwind(|| {
            let mut target = "é".to_owned();
            Serializer::for_suffix(&mut target, 1).clear();
        })
        .expect_err("form_urlencoded panics in clear");
        assert_eq!(crate::panic_of(&payload).0, message);
        let appended = std::panic::catch_unwind(|| {
            let mut target = "é".to_owned();
            Serializer::for_suffix(&mut target, 1).append_pair("q", "1");
            target
        });
        assert_eq!(appended.ok().as_deref(), Some("é&q=1"));
        assert_eq!(
            refusal("é", 1, &Operation::Clear).as_deref(),
            Some(message.as_str())
        );
        assert_eq!(
            refusal("é", 1, &Operation::AppendKeyOnly("q".to_owned())),
            None
        );
        assert_eq!(
            refusal("é", 3, &Operation::AppendKeyOnly("q".to_owned())),
            None
        );
        // Past the end, for_suffix clamps to the end, a boundary.
        assert_eq!(refusal("é", 3, &Operation::Clear), None);
        let mut shortened = "é".to_owned();
        Serializer::for_suffix(&mut shortened, 3).clear();
        assert_eq!(shortened, "é");
    }

    #[test]
    fn the_tail_is_what_the_real_target_gains() {
        let operations = [
            Operation::AppendPair("a b".to_owned(), "é".to_owned()),
            Operation::AppendKeyOnly("flag".to_owned()),
            Operation::ExtendPairs(vec![
                ("a".to_owned(), "1".to_owned()),
                ("b".to_owned(), "2".to_owned()),
            ]),
            Operation::ExtendKeysOnly(vec!["x".to_owned(), "y".to_owned()]),
            Operation::ExtendPairs(Vec::new()),
            Operation::None,
        ];
        let no_override = Encodings {
            given: false,
            queue: RefCell::new(VecDeque::new()),
            mismatch: RefCell::new(None),
        };
        for operation in &operations {
            for (target, start_position) in [("", 0), ("?", 1), ("?", 0), ("a=1", 0), ("/p?q=1", 3)]
            {
                let mut expected = target.to_owned();
                {
                    let mut serializer = Serializer::for_suffix(&mut expected, start_position);
                    operation.apply(&mut serializer);
                }
                let has_suffix = target.len() > start_position;
                let appended = tail(has_suffix, operation, &no_override).expect("a tail");
                assert_eq!(
                    format!("{target}{appended}"),
                    expected,
                    "{target:?} from {start_position}"
                );
            }
        }
    }

    #[test]
    fn the_tail_uses_the_encodings_in_form_urlencodeds_order() {
        let replay = encodings(&[("a", b"A"), ("b", b"B")]);
        let operation = Operation::AppendPair("a".to_owned(), "b".to_owned());
        assert_eq!(tail(true, &operation, &replay), Ok("&A=B".to_owned()));
        let unused = encodings(&[("a", b"A"), ("b", b"B"), ("c", b"C")]);
        assert_eq!(
            tail(false, &operation, &unused),
            Err("form_urlencoded never encoded \"c\"".to_owned())
        );
    }

    #[test]
    fn the_suffix_start_is_the_one_form_urlencoded_keeps() {
        for start_position in 0..=4 {
            let mut target = "ab".to_owned();
            Serializer::for_suffix(&mut target, start_position).clear();
            assert_eq!(
                suffix_start(2, start_position),
                target.len(),
                "start {start_position}"
            );
        }
    }

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2013-2016 The rust-url developers
    // SPDX-License-Identifier: MIT OR Apache-2.0
    // SPDX-SnippetComment: the panic messages of form_urlencoded 1.2.3's
    //   finished Serializer (src/lib.rs:338-358), which Ruby's Serializer
    //   copies

    #[test]
    fn a_finished_serializer_panics_with_the_texts_ruby_copies() {
        let double = std::panic::catch_unwind(|| {
            let mut serializer = Serializer::new(String::new());
            serializer.finish();
            serializer.finish();
        })
        .expect_err("a second finish panics");
        assert_eq!(
            crate::panic_of(&double).0,
            "url::form_urlencoded::Serializer double finish"
        );
        let after = std::panic::catch_unwind(|| {
            let mut serializer = Serializer::new(String::new());
            serializer.finish();
            serializer.append_pair("a", "b");
        })
        .expect_err("an append after finish panics");
        assert_eq!(
            crate::panic_of(&after).0,
            "url::form_urlencoded::Serializer finished"
        );
    }

    // SPDX-SnippetEnd
}
