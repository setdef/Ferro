// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `form_urlencoded`'s iterators, `Parse` and `ByteSerialize`
//! (`form_urlencoded` 1.2.3 `src/lib.rs:31-172`), each with the bytes it
//! reads, so that it can outlive the call that made it.
//!
//! Each item is copied into an owned `String` before it leaves, so nothing
//! borrowed escapes.

use std::fmt::Debug;
use std::sync::{Arc, OnceLock};

use form_urlencoded::{ByteSerialize, Parse};
use url::Url;

use crate::native_url::placeholder;
use crate::{capture, Panic};

/// An iterator together with what it borrows from.
///
/// `iter` is declared first, so it is dropped before `owner`.
pub struct Owned<I> {
    iter: I,
    owner: Arc<dyn Send + Sync>,
}

impl<I> Owned<I> {
    /// The iterator `make` builds over `owner`, kept with `owner`, or the
    /// panic `make` raised: `make` calls into `form_urlencoded` or url, and
    /// every such call runs under `catch_unwind`.
    ///
    /// # Safety
    ///
    /// `make` is handed a `&'static O` that lives only as long as `Self`,
    /// so it must not let that borrow escape: it may only build the
    /// iterator, and must not store the reference, or anything borrowed
    /// from it, anywhere but in the `I` it returns. `I` must not hand the
    /// borrow out either, since `Self` keeps `I` private and returns only
    /// owned values. The iterators here, `Parse` and `ByteSerialize`, hold
    /// just the slice (`form_urlencoded` 1.2.3 `src/lib.rs:43-46`,
    /// `:126-129`).
    #[allow(unsafe_code)]
    unsafe fn new<O: Send + Sync + 'static>(
        owner: Arc<O>,
        make: impl FnOnce(&'static O) -> I,
    ) -> Result<Self, Panic> {
        // SAFETY: `Arc::as_ptr` points at the value inside the `Arc`'s
        // allocation, which neither moves nor is freed while a strong count
        // remains (std's `Arc::as_ptr` docs: "The pointer is valid as long
        // as there are strong counts"). `Self` keeps a strong count in
        // `owner` for as long as `iter` exists, and drops `iter` first,
        // since fields drop in declaration order. The value is never
        // changed: an `Arc` gives only shared access, and the owners here,
        // a `Vec<u8>` and a `Url`, have no interior mutability. The
        // `'static` borrow never leaves `Self`: the caller promises `make`
        // only builds the iterator (this function's `# Safety`), the fields
        // are private, and every method returns owned values.
        #[allow(unsafe_code)]
        let borrowed: &'static O = unsafe { &*Arc::as_ptr(&owner) };
        let iter = capture(|| make(borrowed))?;
        Ok(Self { iter, owner })
    }
}

impl<I: Iterator> Owned<I> {
    /// The iterator's `size_hint`, or the panic it raised.
    ///
    /// # Errors
    ///
    /// The panic `size_hint` raised.
    pub fn size_hint(&self) -> Result<(usize, Option<usize>), Panic> {
        capture(|| self.iter.size_hint())
    }
}

impl<I: Debug> Owned<I> {
    /// The iterator's derived `Debug` text, or the panic it raised.
    ///
    /// # Errors
    ///
    /// The panic `Debug` raised.
    pub fn debug(&self) -> Result<String, Panic> {
        capture(|| format!("{:?}", self.iter))
    }
}

/// A copy that shares the bytes and starts where this one is, as a `Copy`
/// iterator's copy does.
impl<I: Copy> Clone for Owned<I> {
    fn clone(&self) -> Self {
        Self {
            iter: self.iter,
            owner: Arc::clone(&self.owner),
        }
    }
}

impl Owned<Parse<'static>> {
    /// The next pair, owned.
    pub fn next_pair(&mut self) -> Option<(String, String)> {
        self.iter
            .next()
            .map(|(name, value)| (name.into_owned(), value.into_owned()))
    }
}

impl Owned<ByteSerialize<'static>> {
    /// The next slice, owned.
    pub fn next_str(&mut self) -> Option<String> {
        self.iter.next().map(str::to_owned)
    }
}

impl Owned<Parse<'static>> {
    /// `form_urlencoded::parse(input)` (`src/lib.rs:31-41`) over `input`.
    ///
    /// # Errors
    ///
    /// The panic `form_urlencoded` raised.
    pub fn parse(input: Vec<u8>) -> Result<Self, Panic> {
        // SAFETY: the closure only builds `form_urlencoded::parse`'s `Parse`,
        // which keeps the slice in itself and nowhere else (form_urlencoded
        // 1.2.3 `src/lib.rs:31-46`), as `Owned::new` requires.
        #[allow(unsafe_code)]
        unsafe {
            Self::new(Arc::new(input), |bytes| form_urlencoded::parse(bytes))
        }
    }

    /// `Url::query_pairs` (url 2.5.9 `src/lib.rs:1484-1510`) of `url`, a copy
    /// taken under its lock, so later changes to the `Url` do not reach it.
    ///
    /// # Errors
    ///
    /// The panic url raised.
    pub fn query_pairs(url: Url) -> Result<Self, Panic> {
        // SAFETY: `Url::query_pairs` only builds a `Parse` over the URL's
        // query, which keeps the slice in itself and nowhere else (url 2.5.9
        // `src/lib.rs:1507-1510`, form_urlencoded 1.2.3 `src/lib.rs:31-46`),
        // as `Owned::new` requires.
        #[allow(unsafe_code)]
        unsafe {
            Self::new(Arc::new(url), Url::query_pairs)
        }
    }
}

impl Owned<ByteSerialize<'static>> {
    /// `form_urlencoded::byte_serialize(input)` (`src/lib.rs:117-124`) over
    /// `input`.
    ///
    /// # Errors
    ///
    /// The panic `form_urlencoded` raised.
    pub fn byte_serialize(input: Vec<u8>) -> Result<Self, Panic> {
        // SAFETY: the closure only builds `form_urlencoded::byte_serialize`'s
        // `ByteSerialize`, which keeps the slice in itself and nowhere else
        // (form_urlencoded 1.2.3 `src/lib.rs:117-129`), as `Owned::new`
        // requires.
        #[allow(unsafe_code)]
        unsafe {
            Self::new(Arc::new(input), |bytes| {
                form_urlencoded::byte_serialize(bytes)
            })
        }
    }
}

/// The `Parse` that `empty_parse` copies, made once by `prepare`.
static EMPTY_QUERY: OnceLock<Owned<Parse<'static>>> = OnceLock::new();

/// Makes the `Parse` over nothing that a Ruby allocator copies, once.
///
/// The extension calls it as it is initialized (after
/// `native_url::prepare`), so that no allocator calls into url
/// (`gems/url/docs/contributors/design.md`, "Ractors").
///
/// # Errors
///
/// The panic url raised.
pub fn prepare() -> Result<(), Panic> {
    if EMPTY_QUERY.get().is_none() {
        // A second thread that gets here first has set an equal value.
        let _ = EMPTY_QUERY.set(Owned::query_pairs(placeholder())?);
    }
    Ok(())
}

/// A `Parse` over nothing, which Ruby 4.1 allocates before it loads a copy.
///
/// It is a copy of the one `prepare` made, which clones an `Arc` and a
/// slice, with no call into url.
///
/// # Panics
///
/// If `prepare` has not run, which the extension does before it defines a
/// class.
#[must_use]
pub fn empty_parse() -> Owned<Parse<'static>> {
    EMPTY_QUERY
        .get()
        .expect("`prepare` ran as the extension was initialized")
        .clone()
}

#[cfg(test)]
mod tests {
    use super::{empty_parse, prepare, Owned};
    use crate::Panic;
    use std::fmt::{self, Debug, Formatter};
    use std::sync::Arc;
    use url::Url;

    /// An iterator whose `size_hint` and `Debug` panic, in place of a crate
    /// that does: no input to `form_urlencoded` or url makes them.
    struct Panics;

    impl Iterator for Panics {
        type Item = ();

        fn next(&mut self) -> Option<()> {
            None
        }

        fn size_hint(&self) -> (usize, Option<usize>) {
            panic!("size_hint")
        }
    }

    impl Debug for Panics {
        fn fmt(&self, _: &mut Formatter<'_>) -> fmt::Result {
            panic!("debug")
        }
    }

    #[test]
    fn a_panic_in_the_constructor_is_returned_not_unwound() {
        // SAFETY: the closure builds nothing, as `Owned::new` requires.
        #[allow(unsafe_code)]
        let built = unsafe { Owned::new(Arc::new(()), |()| -> Panics { panic!("make") }) };
        assert_eq!(built.err(), Some(Panic("make".to_owned())));
    }

    #[test]
    fn a_panic_in_size_hint_or_debug_is_returned_not_unwound() {
        // SAFETY: the closure only builds the iterator, as `Owned::new`
        // requires.
        #[allow(unsafe_code)]
        let owned = unsafe { Owned::new(Arc::new(()), |()| Panics) }.expect("built");
        assert_eq!(owned.size_hint(), Err(Panic("size_hint".to_owned())));
        assert_eq!(owned.debug(), Err(Panic("debug".to_owned())));
    }

    #[test]
    fn the_placeholder_is_read_as_an_empty_query() {
        crate::native_url::prepare().expect("about:blank is a URL");
        prepare().expect("an empty query is read");
        assert_eq!(empty_parse().next_pair(), None);
    }

    #[test]
    fn a_parse_outlives_the_caller_and_its_copy_keeps_its_place() {
        // SAFETY: the closure only builds a `Parse`, as `Owned::new` requires.
        #[allow(unsafe_code)]
        let mut pairs = unsafe {
            Owned::new(Arc::new(b"a=1&&b=2&c".to_vec()), |bytes| {
                form_urlencoded::parse(bytes)
            })
        }
        .expect("built");
        assert_eq!(pairs.next_pair(), Some(("a".to_owned(), "1".to_owned())));
        let mut copy = pairs.clone();
        assert_eq!(pairs.next_pair(), Some(("b".to_owned(), "2".to_owned())));
        assert_eq!(pairs.next_pair(), Some(("c".to_owned(), String::new())));
        assert_eq!(pairs.next_pair(), None);
        drop(pairs);
        assert_eq!(copy.next_pair(), Some(("b".to_owned(), "2".to_owned())));
    }

    #[test]
    fn query_pairs_read_the_urls_own_iterator() {
        let url = Url::parse("https://example.com/?x=1&y=two+words#f").expect("a URL");
        let expected: Vec<(String, String)> = url
            .query_pairs()
            .map(|(name, value)| (name.into_owned(), value.into_owned()))
            .collect();
        // SAFETY: `Url::query_pairs` only builds a `Parse`, as `Owned::new`
        // requires.
        #[allow(unsafe_code)]
        let mut pairs = unsafe { Owned::new(Arc::new(url), Url::query_pairs) }.expect("built");
        let read: Vec<_> = std::iter::from_fn(|| pairs.next_pair()).collect();
        assert_eq!(read, expected);
    }

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2013-2016 The rust-url developers
    // SPDX-License-Identifier: MIT OR Apache-2.0
    // SPDX-SnippetComment: the Debug text and size_hint of form_urlencoded
    //   1.2.3's ByteSerialize (src/lib.rs:126-171), which these tests pin

    #[test]
    fn byte_serialize_answers_its_debug_text_and_size_hint_as_it_goes() {
        // SAFETY: the closure only builds a `ByteSerialize`, as
        // `Owned::new` requires.
        #[allow(unsafe_code)]
        let mut chunks = unsafe {
            Owned::new(Arc::new(b"a b".to_vec()), |bytes| {
                form_urlencoded::byte_serialize(bytes)
            })
        }
        .expect("built");
        assert_eq!(
            chunks.debug().as_deref(),
            Ok("ByteSerialize { bytes: [97, 32, 98] }")
        );
        assert_eq!(chunks.size_hint(), Ok((1, Some(3))));
        assert_eq!(chunks.next_str().as_deref(), Some("a"));
        assert_eq!(
            chunks.debug().as_deref(),
            Ok("ByteSerialize { bytes: [32, 98] }")
        );
        assert_eq!(chunks.size_hint(), Ok((1, Some(2))));
        assert_eq!(chunks.next_str().as_deref(), Some("+"));
        assert_eq!(chunks.next_str().as_deref(), Some("b"));
        assert_eq!(chunks.next_str(), None);
        assert_eq!(chunks.debug().as_deref(), Ok("ByteSerialize { bytes: [] }"));
        assert_eq!(chunks.size_hint(), Ok((0, Some(0))));
        let rust = form_urlencoded::byte_serialize(b"a b");
        assert_eq!(format!("{rust:?}"), "ByteSerialize { bytes: [97, 32, 98] }");
    }

    // SPDX-SnippetEnd
}
