// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! An iterator of the crate's kept together with what it borrows.
//!
//! The crate's iterators borrow their input, and `PercentEncode` takes its
//! set as `&'static AsciiSet` too (`src/lib.rs:117`, `:136`, `:142-145`,
//! `:240-250`). A Ruby object outlives the call that made it, and a Ruby
//! String or set lives only as long as Ruby's garbage collector keeps it,
//! so neither is `'static`, and the gems' clippy.toml refuses `Box::leak`,
//! the way to make one so. So an `Owned` owns a copy of what the iterator
//! borrows and lends it for as long as the iterator lives
//! (`gems/percent_encoding/docs/contributors/design.md`, "Sets a caller
//! builds").

use std::sync::Arc;

use crate::{capture, Panic};

/// An iterator together with what it borrows from.
///
/// `iter` is declared first, so it is dropped before `source`.
pub struct Owned<I, S> {
    pub iter: I,
    source: Option<Arc<S>>,
}

impl<I, S: Send + Sync + 'static> Owned<I, S> {
    /// The iterator `make` builds over `source`, kept with `source`, or the
    /// panic `make` raised: `make` calls into the crate, and every such
    /// call runs under `catch_unwind`.
    ///
    /// `make` may only call the crate's function that builds the iterator,
    /// and the iterator may only hand out what each function here copies
    /// before it returns. The crate's `PercentEncode` and `PercentDecode`
    /// keep the borrows in themselves alone (percent-encoding 2.3.2
    /// `src/lib.rs:117-145`, `:240-250`), and hand out `&str` slices and
    /// bytes.
    pub fn new(source: S, make: impl FnOnce(&'static S) -> I) -> Result<Self, Panic> {
        let source = Arc::new(source);
        // SAFETY: `Arc::as_ptr` points at the value inside the `Arc`'s
        // allocation, which neither moves nor is freed while a strong count
        // remains (std's `Arc::as_ptr` docs: "The pointer is valid as long
        // as there are strong counts"). `Owned` keeps a strong count in
        // `source` for as long as `iter` exists, and drops `iter` first,
        // since fields drop in declaration order; a clone of `Owned`
        // clones the `Arc` with the iterator. Nothing changes the source:
        // an `Arc` gives only shared access, and the sources here, bytes,
        // text, and an `AsciiSet`, have no interior mutability. The
        // `'static` borrow never outlives `source`: `make` keeps it in the
        // iterator alone, as `new` asks, `source` is private, and every
        // function that reads `iter` copies what it returns. Where the
        // crate's method takes the iterator by value (`decode.rs`), the
        // function moves `iter` out of a copy of the `Owned` that is a
        // local of its own, so that copy's `source` is dropped only as the
        // function returns, after the answer has been copied.
        #[allow(unsafe_code)]
        let borrowed: &'static S = unsafe { &*Arc::as_ptr(&source) };
        let iter = capture(|| make(borrowed))?;
        Ok(Self {
            iter,
            source: Some(source),
        })
    }

    /// An iterator that borrows nothing from a source, such as one over
    /// constants.
    pub const fn borrowing_nothing(iter: I) -> Self {
        Self { iter, source: None }
    }
}

impl<I: Clone, S> Clone for Owned<I, S> {
    /// A copy that shares the source and starts where this one is, as the
    /// iterator's own `Clone` copies it.
    fn clone(&self) -> Self {
        Self {
            iter: self.iter.clone(),
            source: self.source.clone(),
        }
    }
}
