// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! url's `Url::query_pairs` as an iterator of ferro-form_urlencoded's, which
//! holds the `Url` it reads, so that it can outlive the call that made it.

use std::sync::Arc;

use ferro_form_urlencoded_core::iter::Owned;
use form_urlencoded::Parse;
use url::Url;

use crate::Panic;

/// `Url::query_pairs` (url 2.5.9 `src/lib.rs:1484-1510`) of `url`, a copy
/// taken under its lock, so later changes to the `Url` do not reach it.
///
/// # Errors
///
/// The panic url raised.
pub fn query_pairs(url: Url) -> Result<Owned<Parse<'static>>, Panic> {
    // SAFETY: `Url::query_pairs` only builds a `Parse` over the URL's query,
    // which keeps the slice in itself and nowhere else (url 2.5.9
    // `src/lib.rs:1507-1510`, form_urlencoded 1.2.3 `src/lib.rs:31-46`), and
    // a `Url` has no interior mutability, as `Owned::new` requires.
    #[allow(unsafe_code)]
    let pairs = unsafe { Owned::new(Arc::new(url), Url::query_pairs) };
    pairs.map_err(|panic| Panic(panic.0))
}

#[cfg(test)]
mod tests {
    use super::query_pairs;
    use url::Url;

    #[test]
    fn query_pairs_read_the_urls_own_iterator() {
        let url = Url::parse("https://example.com/?x=1&y=two+words#f").expect("a URL");
        let expected: Vec<(String, String)> = url
            .query_pairs()
            .map(|(name, value)| (name.into_owned(), value.into_owned()))
            .collect();
        let mut pairs = query_pairs(url).expect("built");
        let read: Vec<_> = std::iter::from_fn(|| pairs.next_pair()).collect();
        assert_eq!(read, expected);
    }
}
