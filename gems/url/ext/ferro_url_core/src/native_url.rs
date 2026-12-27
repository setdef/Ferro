// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The lock a `Url` sits behind, the changes made under it, `PathSegmentsMut`
//! operations, and slicing (url 2.5.9 `src/lib.rs`, `src/path_segments.rs`,
//! `src/slicing.rs`).

use std::sync::{Mutex, MutexGuard, OnceLock, PoisonError};

use url::{Position, Url};

use crate::{capture, cloned, Failure, Panic};
use ferro_form_urlencoded_core::form::{self, Encodings};

/// url's `Url`, which is `Send` and `Sync`, behind a `Mutex`, since a Ruby
/// object may be reached from several threads.
///
/// The lock is held only around url's own work, which touches nothing of
/// Ruby's (`gems/url/docs/contributors/design.md`, "Nothing of Ruby's under
/// a Url's lock").
pub struct UrlCell(Mutex<Url>);

impl UrlCell {
    #[must_use]
    pub const fn new(url: Url) -> Self {
        Self(Mutex::new(url))
    }

    /// The `Url`, recovering a lock a panic poisoned: `mutate` restores the
    /// value a panic interrupted before the lock is released, so the value
    /// is always whole.
    pub fn lock(&self) -> MutexGuard<'_, Url> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// A copy of the `Url`, as its `Clone` (`src/lib.rs:225`) makes one,
    /// or the panic that raised.
    ///
    /// # Errors
    ///
    /// The panic url's `Clone` raised.
    pub fn snapshot(&self) -> Result<Url, Panic> {
        cloned(&*self.lock())
    }

    /// Runs `read` on the `Url` under `catch_unwind`, with the lock held
    /// only for the call. `read` touches nothing of Ruby's.
    ///
    /// # Errors
    ///
    /// The panic `read` raised.
    pub fn read<T>(&self, read: impl FnOnce(&Url) -> T) -> Result<T, Failure> {
        let url = self.lock();
        capture(|| read(&url)).map_err(Failure::Panic)
    }

    /// Runs `change` on the `Url` under `catch_unwind`, with the lock held
    /// only for the call. If url panics, the `Url` is put back as it was, so
    /// no broken offsets survive (`gems/url/docs/contributors/design.md`,
    /// "Url is an entity"). `change` touches nothing of Ruby's.
    ///
    /// # Errors
    ///
    /// What `change` returns, or the panic it raised.
    pub fn mutate<T>(
        &self,
        change: impl FnOnce(&mut Url) -> Result<T, Failure>,
    ) -> Result<T, Failure> {
        let mut url = self.lock();
        change_or_restore(&mut url, change).unwrap_or_else(|panic| Err(Failure::Panic(panic)))
    }

    /// Runs `change`, a `PathSegmentsMut` or `Serializer` operation that
    /// lengthens the serialization by at most `growth` bytes, as `mutate`
    /// does, but copies the `Url` first only when the result could reach
    /// `LONGEST` (`change_within`).
    ///
    /// # Errors
    ///
    /// What `change` returns, or the panic it raised.
    pub fn grow<T>(
        &self,
        growth: usize,
        change: impl FnOnce(&mut Url) -> Result<T, Failure>,
    ) -> Result<T, Failure> {
        let mut url = self.lock();
        change_within(&mut url, growth, change).unwrap_or_else(|panic| Err(Failure::Panic(panic)))
    }
}

/// The `Url` a Ruby allocator makes, the `placeholder`.
impl Default for UrlCell {
    fn default() -> Self {
        Self::new(placeholder())
    }
}

/// The `Url` that `placeholder` copies, parsed once by `prepare`.
static PLACEHOLDER: OnceLock<Url> = OnceLock::new();

/// How many times `parse_placeholder` has run, which the test
/// `an_allocator_makes_no_crate_parse` reads.
#[cfg(test)]
static PARSES: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);

/// `about:blank`, parsed under `catch_unwind`.
fn parse_placeholder() -> Result<Url, Panic> {
    #[cfg(test)]
    PARSES.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
    capture(|| Url::parse("about:blank"))?
        .map_err(|error| Panic(format!("about:blank is not a URL: {error}")))
}

/// Parses the `placeholder` once, as the extension is initialized, so that
/// no allocator calls into url
/// (`gems/url/docs/contributors/design.md`, "Ractors").
///
/// # Errors
///
/// The panic url raised.
pub fn prepare() -> Result<(), Panic> {
    if PLACEHOLDER.get().is_none() {
        // A second thread that gets here first has set the same value.
        let _ = PLACEHOLDER.set(parse_placeholder()?);
    }
    Ok(())
}

/// A `Url` Ruby 4.1 allocates before it loads the copy it makes of another
/// Ractor's `Url` into it (`copy.rs`): a clone of `about:blank`, which
/// `prepare` parsed.
///
/// Ruby's own code never makes one: the functions here do.
///
/// # Panics
///
/// If `prepare` has not run, which `init` does before it defines a class.
pub fn placeholder() -> Url {
    PLACEHOLDER
        .get()
        .expect("`prepare` ran as the extension was initialized")
        .clone()
}

/// `Err(())` as a `Failure` naming `function`
/// (`docs/contributors/design/translation.md`, the `Result<T, ()>` row).
///
/// # Errors
///
/// `Failure::Unit` for `Err(())`.
pub const fn unit(result: Result<(), ()>, function: &'static str) -> Result<(), Failure> {
    match result {
        Ok(()) => Ok(()),
        Err(()) => Err(Failure::Unit(function)),
    }
}

/// Runs `change` on `url` under `catch_unwind`, putting `url` back as it
/// was before when `change` panics, or leaves a serialization longer than
/// `u32::MAX`, which raises as the `Overflow` url's `to_u32(..).unwrap()`
/// panics with.
///
/// url keeps each offset as a `u32`, and some changes (`restore_after_path`,
/// `src/lib.rs:1803-1817`, and the like) move offsets with plain `u32`
/// arithmetic after checking only one length, so a release build wraps
/// them past 4 GiB with no panic. Every offset is at most the
/// serialization's length, so a serialization within `u32::MAX` holds none
/// that wrapped, and this check is exact
/// (`gems/url/docs/contributors/design.md`, "Url is an entity").
fn change_or_restore<T>(url: &mut Url, change: impl FnOnce(&mut Url) -> T) -> Result<T, Panic> {
    let before = cloned(&*url)?;
    let outcome = capture(|| change(url));
    if outcome.is_err() {
        *url = before;
        return outcome;
    }
    if url.as_str().len() > u32::MAX as usize {
        *url = before;
        return Err(Panic::overflow());
    }
    outcome
}

/// The longest serialization a `PathSegmentsMut` or `Serializer` operation
/// can leave without a panic: url converts its offsets to `u32` through
/// `to_u32(..).unwrap()` (`src/parser.rs:1751-1757`), and a `String` whose
/// capacity would double past `isize::MAX` panics, which only a 32-bit
/// system reaches first. `usize::MAX / 4` is `isize::MAX / 2`.
const LONGEST: usize = {
    let offsets = u32::MAX as usize;
    let capacity = usize::MAX / 4;
    if offsets < capacity {
        offsets
    } else {
        capacity
    }
};

/// Runs `change` on `url` under `catch_unwind`, as `change_or_restore`
/// does, with the copy taken only when `url`'s length and `growth`, the most
/// `change` can add to it, come to more than `LONGEST`.
///
/// A `PathSegmentsMut` or `Serializer` operation can panic only where url
/// converts a length to `u32` (`src/lib.rs:1610`, `:1709`, `:1804`;
/// `src/path_segments.rs:52`) and where a `String` grows, and none of those
/// lengths passes the `Url`'s length before the change plus `growth`. So an
/// operation within `LONGEST` cannot panic, and needs no copy to put back
/// (`gems/url/docs/contributors/design.md`, "Url is an entity", gives the
/// rest of the proof).
fn change_within<T>(
    url: &mut Url,
    growth: usize,
    change: impl FnOnce(&mut Url) -> T,
) -> Result<T, Panic> {
    if url.as_str().len().saturating_add(growth) <= LONGEST {
        capture(|| change(url))
    } else {
        change_or_restore(url, change)
    }
}

/// One `PathSegmentsMut` method (`src/path_segments.rs:77-267`), or
/// `None` for `path_segments_mut()` alone.
pub enum PathOperation {
    None,
    Clear,
    PopIfEmpty,
    Pop,
    Push(String),
    Extend(Vec<String>),
}

impl PathOperation {
    /// The most the operation can lengthen the serialization by. url
    /// writes a segment percent-encoded (`src/parser.rs:1180-1200`), three
    /// bytes at most for each byte, and a few bytes more of its own around
    /// it: the slash before it (`src/path_segments.rs:250-255`), and on a
    /// `file:` URL a slash after a drive letter and one where it rewrites
    /// the path's start (`src/parser.rs:1274-1290`, `:1352-1360`). The
    /// other operations only cut.
    #[must_use]
    pub fn growth(&self) -> usize {
        const fn segment(text: &str) -> usize {
            text.len().saturating_mul(3).saturating_add(8)
        }
        match self {
            Self::None | Self::Clear | Self::PopIfEmpty | Self::Pop => 0,
            Self::Push(text) => segment(text),
            Self::Extend(texts) => texts
                .iter()
                .fold(0, |sum, text| sum.saturating_add(segment(text))),
        }
    }

    /// Runs the operation on `path`, through url's own method.
    pub fn apply(&self, path: &mut url::PathSegmentsMut<'_>) {
        match self {
            Self::None => {}
            Self::Clear => {
                path.clear();
            }
            Self::PopIfEmpty => {
                path.pop_if_empty();
            }
            Self::Pop => {
                path.pop();
            }
            Self::Push(segment) => {
                path.push(segment);
            }
            Self::Extend(segments) => {
                path.extend(segments);
            }
        }
    }
}

/// What url's `Debug` panics with for a `PathSegmentsMut` made on `start`
/// with `operations` run on it, or `None` where it formats, rightly or
/// not, or where `start` is cannot-be-a-base.
///
/// `path_segments::new` cuts the query and fragment from the serialization
/// with `take_after_path`, which keeps `query_start` and `fragment_start`
/// (`src/lib.rs:1720-1729`), and no `PathSegmentsMut` method moves them
/// (`src/path_segments.rs:77-267`). The guard's derived `Debug`
/// (`src/path_segments.rs:41`) formats `Url`'s `Debug`, whose fields
/// (`src/lib.rs:2809-2824`) slice the serialization, in this order, at
/// `path` (`path_start..` the query or fragment start, `:1391-1398`),
/// `query` (`query_start + 1..` the fragment start or the end,
/// `:1471-1483`), and `fragment` (`fragment_start + 1..`, `:1545-1550`).
/// The fields before `path` read only offsets before the path, which the
/// guard keeps. The offsets come from `start` through `Position`, which
/// reads them on a whole URL (`src/slicing.rs:185-205`), and the
/// serialization the guard holds from a copy of `start` without its query
/// and fragment, the bytes `take_after_path` leaves, with `operations` run
/// on it. The first slice std refuses is url's panic in a release build;
/// a debug build trips url's `debug_assert!`s on `query` and `fragment`
/// first, but the gem is built in release.
#[must_use]
pub fn guard_debug_panic(start: &Url, operations: &[PathOperation]) -> Option<String> {
    let query_start = start.query().map(|_| offset(start, Position::AfterPath));
    let fragment_start = start
        .fragment()
        .map(|_| offset(start, Position::AfterQuery));
    let cut = query_start.or(fragment_start)?;
    let mut guarded = start.clone();
    guarded.set_query(None);
    guarded.set_fragment(None);
    {
        let mut path = guarded.path_segments_mut().ok()?;
        for operation in operations {
            operation.apply(&mut path);
        }
    }
    let text = guarded.as_str();
    let len = text.len();
    slice_panic(text, offset(start, Position::BeforePath), cut)
        .or_else(|| {
            query_start
                .and_then(|query| slice_panic(text, query + 1, fragment_start.unwrap_or(len)))
        })
        .or_else(|| fragment_start.and_then(|fragment| slice_panic(text, fragment + 1, len)))
}

// `slice_panic` calls `floor_char_boundary` and `ceil_char_boundary`,
// which are stable from Rust 1.91.0, so the README names 1.91 as the lowest
// Rust that builds the gem, though the locked crates ask for less.

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: The Rust Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the panic text of std's str slicing,
//   slice_error_fail_rt in library/core/src/str/mod.rs

/// What std panics with for `&text[begin..end]`, or `None` where the slice
/// is valid.
///
/// `text[begin..]` panics as `text[begin..text.len()]` does. The text and
/// the order of its checks are std's `slice_error_fail_rt`
/// (`library/core/src/str/mod.rs`), which a test drives against the
/// toolchain's own panic.
#[must_use]
pub fn slice_panic(text: &str, begin: usize, end: usize) -> Option<String> {
    if text.get(begin..end).is_some() {
        return None;
    }
    let len = text.len();
    Some(if begin > len {
        format!("start byte index {begin} is out of bounds for string of length {len}")
    } else if end > len {
        format!("end byte index {end} is out of bounds for string of length {len}")
    } else if begin > end {
        format!("byte range starts at {begin} but ends at {end}")
    } else {
        let (side, index) = if text.is_char_boundary(begin) {
            ("end", end)
        } else {
            ("start", begin)
        };
        let range = text.floor_char_boundary(index)..text.ceil_char_boundary(index);
        let inside = text[range.clone()].chars().next().unwrap_or_default();
        format!(
            "{side} byte index {index} is not a char boundary; it is inside {inside:?} (bytes {range:?} of string)"
        )
    })
}

// SPDX-SnippetEnd

/// The most a `Serializer` operation over a `UrlQuery` can add to a URL.
///
/// That is the `?` that `query_pairs_mut` adds to a URL with no query
/// (`src/lib.rs:1700-1718`), and what the operation writes, each text
/// encoded as given or as the override encoded it.
pub fn query_growth(operation: &form::Operation, encodings: &Encodings) -> usize {
    1_usize
        .saturating_add(operation.growth())
        .saturating_add(encodings.growth())
}

/// url's `Position` variant named `name` (`src/slicing.rs:104-122`).
#[must_use]
pub fn position_named(name: &str) -> Option<Position> {
    Some(match name {
        "BeforeScheme" => Position::BeforeScheme,
        "AfterScheme" => Position::AfterScheme,
        "BeforeUsername" => Position::BeforeUsername,
        "AfterUsername" => Position::AfterUsername,
        "BeforePassword" => Position::BeforePassword,
        "AfterPassword" => Position::AfterPassword,
        "BeforeHost" => Position::BeforeHost,
        "AfterHost" => Position::AfterHost,
        "BeforePort" => Position::BeforePort,
        "AfterPort" => Position::AfterPort,
        "BeforePath" => Position::BeforePath,
        "AfterPath" => Position::AfterPath,
        "BeforeQuery" => Position::BeforeQuery,
        "AfterQuery" => Position::AfterQuery,
        "BeforeFragment" => Position::BeforeFragment,
        "AfterFragment" => Position::AfterFragment,
        _ => return None,
    })
}

/// The byte offset of `position` in `url`, found through url's own
/// `Index<RangeTo<Position>>`, which panics only where `past_the_end`
/// refuses, so callers ask it first, or name no password position.
fn offset(url: &Url, position: Position) -> usize {
    url[..position].len()
}

/// What Rust's indexing panics with for a password position past the end.
///
/// That is `BeforePassword` or `AfterPassword` on a URL that has an
/// authority and nothing after its `//`, such as `x://`: url reads
/// `byte_at(username_end)`, and `username_end` is the serialization's length
/// (`src/slicing.rs:145`, `:154`; `src/lib.rs:2770-2772`). Every slice that names such a position reaches it, so `url_slice` checks
/// both ends first (`gems/url/docs/contributors/design.md`, "Inputs url
/// panics on").
#[must_use]
pub fn past_the_end(url: &Url, position: Position) -> Option<String> {
    let password = matches!(position, Position::BeforePassword | Position::AfterPassword);
    let nothing_after_slashes = url.as_str().len() == url.scheme().len() + "://".len();
    (password && url.has_authority() && nothing_after_slashes).then(|| {
        let len = url.as_str().len();
        format!("index out of bounds: the len is {len} but the index is {len}")
    })
}

/// What Rust's string slicing panics with when `url[start..end]` runs backward.
///
/// url's `Index<Range<Position>>` slices its serialization so
/// (`src/slicing.rs:34-39`). `None` where it runs forward
/// (`gems/url/docs/contributors/design.md`, "Inputs url panics on"). The text is std's, which a test drives.
#[must_use]
pub fn backward(url: &Url, start: Position, end: Position) -> Option<String> {
    let (from, to) = (offset(url, start), offset(url, end));
    (from > to).then(|| format!("byte range starts at {from} but ends at {to}"))
}

#[cfg(test)]
mod tests {
    use super::{
        backward, change_or_restore, change_within, guard_debug_panic, past_the_end, placeholder,
        prepare, query_growth, slice_panic, PathOperation, UrlCell, LONGEST, PARSES,
    };
    use crate::Panic;
    use ferro_form_urlencoded_core::form::{Encodings, Operation};
    use std::fs::File;
    use url::{ParseError, Position, Url};

    /// A lock each test that makes a URL of 4 GiB holds, on a file in the
    /// temporary folder, so that one runs at a time among every test run of
    /// the machine's that shares that folder, such as the pre-push hook's
    /// on each Ruby, and they hold the memory of one.
    fn four_gib() -> File {
        let alone = File::options()
            .create(true)
            .truncate(false)
            .write(true)
            .open(std::env::temp_dir().join("ferro-url-four-gib.lock"))
            .expect("a lock file");
        alone.lock().expect("the lock");
        alone
    }

    #[test]
    fn the_placeholder_is_a_url_and_a_copy_replaces_it() {
        prepare().expect("about:blank is a URL");
        assert_eq!(placeholder().as_str(), "about:blank");
        let cell = UrlCell::default();
        let url = Url::parse("https://example.com/a?b#c").expect("a URL");
        *cell.lock() = url.clone();
        assert_eq!(cell.snapshot().expect("a clone"), url);
    }

    #[test]
    fn an_allocator_makes_no_crate_parse() {
        prepare().expect("about:blank is a URL");
        let before = PARSES.load(std::sync::atomic::Ordering::SeqCst);
        drop(UrlCell::default());
        assert_eq!(PARSES.load(std::sync::atomic::Ordering::SeqCst), before);
    }

    #[test]
    fn a_backward_slice_is_refused_with_the_panic_rusts_slicing_raises() {
        let url = Url::parse("https://example.com/a?b#c").expect("a URL");
        assert!(backward(&url, Position::BeforePath, Position::AfterQuery).is_none());
        // Without a password, both positions are the same byte.
        assert!(backward(&url, Position::AfterPassword, Position::BeforePassword).is_none());
        let message = backward(&url, Position::AfterPath, Position::BeforePath).expect("refused");
        assert_eq!(message, "byte range starts at 21 but ends at 19");
        let payload =
            std::panic::catch_unwind(|| url[Position::AfterPath..Position::BeforePath].len())
                .expect_err("Rust's slicing panics where the gem refuses");
        assert_eq!(crate::panic_of(&payload).0, message);
    }

    #[test]
    fn a_password_position_past_the_end_is_refused_where_and_as_url_panics() {
        let everywhere = [
            Position::BeforeScheme,
            Position::AfterScheme,
            Position::BeforeUsername,
            Position::AfterUsername,
            Position::BeforePassword,
            Position::AfterPassword,
            Position::BeforeHost,
            Position::AfterHost,
            Position::BeforePort,
            Position::AfterPort,
            Position::BeforePath,
            Position::AfterPath,
            Position::BeforeQuery,
            Position::AfterQuery,
            Position::BeforeFragment,
            Position::AfterFragment,
        ];
        let mut refused = 0;
        for text in [
            "x://",
            "foo://",
            "x://h",
            "x://@h",
            "x://u:p@h",
            "x:///",
            "x://?q",
            "x://#f",
            "file:///",
            "x:a",
            "https://example.com/a?b#c",
        ] {
            let url = Url::parse(text).expect("a URL");
            for position in everywhere {
                let panic = std::panic::catch_unwind(|| url[..position].len()).err();
                let refusal = past_the_end(&url, position);
                assert_eq!(
                    refusal,
                    panic.map(|payload| crate::panic_of(&payload).0),
                    "{text} at {position:?}"
                );
                refused += usize::from(refusal.is_some());
            }
        }
        assert_eq!(refused, 4, "x:// and foo://, at two positions each");
        let url = Url::parse("x://").expect("a URL");
        assert_eq!(
            past_the_end(&url, Position::AfterPassword).as_deref(),
            Some("index out of bounds: the len is 4 but the index is 4")
        );
    }

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    // SPDX-License-Identifier: MIT OR Apache-2.0
    // SPDX-SnippetComment: the Debug text of url 2.5.9's PathSegmentsMut
    //   (src/path_segments.rs:41-47), which this test pins

    #[test]
    fn a_replayed_guard_debugs_as_the_long_lived_one() {
        let mut url = Url::parse("https://example.com/a").expect("a URL");
        let mut live = url.path_segments_mut().expect("a base");
        live.push("d");
        let expected = format!("{live:?}");
        drop(live);
        assert_eq!(
            expected,
            "PathSegmentsMut { url: Url { scheme: \"https\", cannot_be_a_base: false, username: \"\", \
             password: None, host: Some(Domain(\"example.com\")), port: None, path: \"/a/d\", query: None, \
             fragment: None }, after_first_slash: 20, after_path: \"\", old_after_path_position: 21 }"
        );
        let mut start = Url::parse("https://example.com/a").expect("a URL");
        let mut replayed = start.path_segments_mut().expect("a base");
        PathOperation::Push("d".to_owned()).apply(&mut replayed);
        assert_eq!(format!("{replayed:?}"), expected);
    }

    // SPDX-SnippetEnd

    /// The message `catch_unwind` takes from `operation`'s panic, or `None`.
    fn panic_text<T>(operation: impl FnOnce() -> T) -> Option<String> {
        std::panic::catch_unwind(std::panic::AssertUnwindSafe(operation))
            .err()
            .map(|payload| crate::panic_of(&payload).0)
    }

    #[test]
    fn slice_panic_words_stds_own_panic() {
        let cases: [(&str, usize, usize); 9] = [
            ("abcdef", 1, 4),
            ("abcdef", 6, 6),
            ("abcdef", 7, 9),
            ("abcdef", 2, 9),
            ("abcdef", 5, 3),
            ("a\u{e9}b", 2, 3),
            ("a\u{e9}b", 0, 2),
            ("a\u{1f600}", 3, 5),
            ("a\u{e9}", 9, 1),
        ];
        for (text, begin, end) in cases {
            assert_eq!(
                slice_panic(text, begin, end),
                panic_text(|| text[begin..end].len()),
                "{text:?}[{begin}..{end}]"
            );
            assert_eq!(
                slice_panic(text, begin, text.len()),
                panic_text(|| text[begin..].len()),
                "{text:?}[{begin}..]"
            );
        }
    }

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    // SPDX-License-Identifier: MIT OR Apache-2.0
    // SPDX-SnippetComment: the Debug text of url 2.5.9's PathSegmentsMut
    //   (src/path_segments.rs:41-47) over a URL with a query or fragment,
    //   which this test pins

    /// Where url's `Debug` reads a field, so which `debug_assert!` a debug
    /// build trips before the release build's slice.
    #[derive(PartialEq, Eq)]
    enum Field {
        Path,
        QueryOrFragment,
        None,
    }

    #[test]
    fn guard_debug_panic_predicts_urls_own_debug() {
        let cases = [
            (
                "https://example.com/a?b",
                vec![],
                Field::QueryOrFragment,
                Some("start byte index 22 is out of bounds for string of length 21"),
            ),
            (
                "https://example.com/abc?q",
                vec![PathOperation::Pop],
                Field::Path,
                Some("end byte index 23 is out of bounds for string of length 20"),
            ),
            (
                "https://example.com/abc#f",
                vec![PathOperation::Clear],
                Field::Path,
                Some("end byte index 23 is out of bounds for string of length 20"),
            ),
            (
                "https://example.com/a#c",
                vec![],
                Field::QueryOrFragment,
                Some("start byte index 22 is out of bounds for string of length 21"),
            ),
            (
                "https://example.com/a?b#c",
                vec![PathOperation::Push("x".to_owned())],
                Field::QueryOrFragment,
                Some("start byte index 24 is out of bounds for string of length 23"),
            ),
            (
                "https://example.com/a?bcd#e",
                vec![PathOperation::Push("x".to_owned())],
                Field::QueryOrFragment,
                Some("end byte index 25 is out of bounds for string of length 23"),
            ),
            (
                "https://example.com/a?b",
                vec![PathOperation::Push("xyz".to_owned())],
                Field::QueryOrFragment,
                None,
            ),
            (
                "https://example.com/a",
                vec![PathOperation::Push("d".to_owned())],
                Field::None,
                None,
            ),
        ];
        for (input, operations, field, expected) in cases {
            let start = Url::parse(input).expect("a URL");
            let predicted = guard_debug_panic(&start, &operations);
            assert_eq!(predicted.as_deref(), expected, "{input}");
            let mut url = start;
            let real = panic_text(|| {
                let mut path = url.path_segments_mut().expect("a base");
                for operation in &operations {
                    operation.apply(&mut path);
                }
                format!("{path:?}")
            });
            // url's `debug_assert!(self.byte_at(..) == ..)` in `query` and
            // `fragment` (src/lib.rs:1474-1478, :1547) panics before their
            // slice in a debug build, as `cargo test` builds; `path` has
            // none. So the release build's panic is compared wherever a
            // debug build reaches it, and everywhere under `--release`.
            if cfg!(debug_assertions) && field == Field::QueryOrFragment {
                assert!(
                    real.is_some(),
                    "{input}: a debug build trips url's debug_assert!"
                );
            } else {
                assert_eq!(real, predicted, "{input}");
            }
        }
    }

    // SPDX-SnippetEnd

    /// url's real panic for a URL of 4 GiB or more, which the gem raises as
    /// url's `ParseError::Overflow` (`gems/url/docs/contributors/design.md`,
    /// "Inputs url panics on"). A query takes 256 pairs of 16 MiB, which
    /// puts the serialization past `u32::MAX`, and putting the fragment
    /// back when the serializer drops reads its length through
    /// `to_u32(..).unwrap()` (`src/lib.rs:1610`). The pairs go in one at
    /// a time, so only the serialization holds 4 GiB, and the change runs
    /// as `NativeUrl::grow` runs one, with the growth the gem counts for
    /// the pairs, so the copy it takes puts the Url back. The test runs on
    /// every system, and a system without the memory fails it.
    #[test]
    fn a_change_to_4_gib_panics_with_the_overflow_the_gem_raises() {
        const PAIR: usize = 16 << 20;
        const PAIRS: usize = 256;
        let _alone = four_gib();
        let mut url = Url::parse("https://example.com/?q#top").expect("a URL");
        let name = "a".repeat(PAIR);
        let growth = Operation::AppendKeyOnly(name.clone()).growth() * PAIRS;
        let panic = change_within(&mut url, growth, |url| {
            let mut query = url.query_pairs_mut();
            for _ in 0..PAIRS {
                query.append_key_only(&name);
            }
        })
        .expect_err("url panics past u32::MAX");
        assert_eq!(
            panic,
            Panic("called `Result::unwrap()` on an `Err` value: Overflow".to_owned())
        );
        assert_eq!(panic.parse_error(), Some(ParseError::Overflow));
        assert_eq!(url.as_str(), "https://example.com/?q#top");
    }

    /// A change that leaves a serialization longer than `u32::MAX` with no
    /// panic in url: `set_fragment` to a fragment of 4 GiB makes no offset
    /// arithmetic that can wrap. `change_or_restore` puts the Url back and
    /// answers the `Overflow` url's real panic gives. The wrap itself
    /// (`restore_after_path`, `src/lib.rs:1803-1817`) is a release build's:
    /// a debug build, which this test runs in, panics at the addition, so
    /// the Ruby tests drive it through `set_path` and `path_segments_mut`.
    #[test]
    fn a_change_past_4_gib_with_no_panic_puts_the_url_back() {
        let _alone = four_gib();
        let kept = "http://h/?q#frag";
        let mut url = Url::parse(kept).expect("a URL");
        let fragment = "a".repeat(u32::MAX as usize);
        let panic = change_or_restore(&mut url, |url| url.set_fragment(Some(&fragment)))
            .expect_err("a serialization past u32::MAX");
        assert_eq!(panic.parse_error(), Some(ParseError::Overflow));
        assert_eq!(url.as_str(), kept);
        assert_eq!(url.query(), Some("q"));
        assert_eq!(url.fragment(), Some("frag"));
    }

    #[test]
    fn a_panic_mid_mutation_puts_the_url_back() {
        let mut url = Url::parse("https://example.com/").expect("a URL");
        let outcome = change_or_restore(&mut url, |url| {
            url.set_path("/changed");
            panic!("mid-change");
        });
        assert!(outcome.is_err());
        assert_eq!(url.as_str(), "https://example.com/");

        let changed = change_or_restore(&mut url, |url| url.set_path("/kept"));
        assert!(changed.is_ok());
        assert_eq!(url.as_str(), "https://example.com/kept");
    }

    /// A change whose result could pass `LONGEST` runs on a copy, so a
    /// panic in it puts the Url back, as `change_or_restore` does.
    #[test]
    fn a_change_that_could_pass_the_longest_puts_the_url_back() {
        let mut url = Url::parse("https://example.com/").expect("a URL");
        let growth = LONGEST - url.as_str().len() + 1;
        let outcome = change_within(&mut url, growth, |url| {
            url.set_path("/changed");
            panic!("mid-change");
        });
        assert!(outcome.is_err());
        assert_eq!(url.as_str(), "https://example.com/");
    }

    /// A change whose result stays within `LONGEST` takes no copy, which is
    /// what makes a loop of them cost what url's loop costs: so a panic in
    /// it, which url's source rules out for the changes that run this way,
    /// would leave the change half made.
    #[test]
    fn a_change_within_the_longest_takes_no_copy() {
        let mut url = Url::parse("https://example.com/").expect("a URL");
        let growth = LONGEST - url.as_str().len();
        let outcome = change_within(&mut url, growth, |url| {
            url.set_path("/changed");
            panic!("mid-change");
        });
        assert!(outcome.is_err());
        assert_eq!(url.as_str(), "https://example.com/changed");
    }

    /// Segments whose every byte url percent-encodes, and the segments
    /// url rewrites (dots, drive letters, tabs), on special, `file:`, and
    /// other URLs, with and without a path, query, or fragment.
    const URLS: [&str; 10] = [
        "http://h/",
        "http://h/a/b?q#f",
        "file:///",
        "file:///C:",
        "file:///C:/",
        "file://host/",
        "foo://h",
        "foo://h/?q",
        "foo:/",
        "foo://h#f",
    ];

    #[test]
    fn a_path_operation_lengthens_a_url_by_no_more_than_its_growth() {
        let worst = "\u{10FFFF}".repeat(8);
        let segments = [
            "",
            ".",
            "..",
            ".\t.",
            "\t.",
            "a/b\\c?d#e%",
            " ",
            &worst,
            "C:",
            "c|",
            "C:/x",
            "%2e%2e",
        ];
        for input in URLS {
            for segment in segments {
                let operations = [
                    PathOperation::Push(segment.to_owned()),
                    PathOperation::Extend(vec![
                        segment.to_owned(),
                        worst.clone(),
                        segment.to_owned(),
                    ]),
                    PathOperation::None,
                    PathOperation::Pop,
                ];
                for operation in operations {
                    let mut url = Url::parse(input).expect("a URL");
                    let before = url.as_str().len();
                    operation.apply(&mut url.path_segments_mut().expect("a base"));
                    let grew = url.as_str().len().saturating_sub(before);
                    assert!(
                        grew <= operation.growth(),
                        "{input} grew {grew} > {} for {segment:?}",
                        operation.growth()
                    );
                }
            }
        }
    }

    #[test]
    fn a_query_operation_lengthens_a_url_by_no_more_than_its_growth() {
        let worst = "\u{10FFFF}".repeat(8);
        let operations = [
            Operation::None,
            Operation::Clear,
            Operation::AppendPair(worst.clone(), worst.clone()),
            Operation::AppendKeyOnly(worst.clone()),
            Operation::ExtendPairs(vec![
                (worst.clone(), String::new()),
                (String::new(), worst.clone()),
            ]),
            Operation::ExtendKeysOnly(vec![worst, " ".to_owned()]),
        ];
        let none = Encodings::none();
        for input in URLS {
            for operation in &operations {
                let mut url = Url::parse(input).expect("a URL");
                let before = url.as_str().len();
                operation.apply(&mut url.query_pairs_mut());
                let grew = url.as_str().len().saturating_sub(before);
                let growth = query_growth(operation, &none);
                assert!(grew <= growth, "{input} grew {grew} > {growth}");
            }
        }
    }
}
