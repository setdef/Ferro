// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The part of the compiler's `proc_macro` API that time-macros calls,
//! over proc-macro2's own lexer and token types, so time-macros' parsers
//! run in a program rather than in rustc
//! (`gems/time/docs/contributors/design.md`, "Macros").
//!
//! The compiler's types panic outside a procedural macro, and
//! proc-macro2's differ from them in two places time-macros relies on: a
//! `Span`'s `start` and `end` answer a span, and a `Punct` compares with a
//! `char`. Spans only place a compile error in the caller's source, which a
//! Ruby caller does not have, so every span here is the same empty value.

use std::fmt;
use std::str::FromStr;

pub use proc_macro2::{Delimiter, LexError, Spacing};

/// A place in the source; empty here, since a Ruby String has no source.
#[derive(Clone, Copy, Debug)]
pub struct Span;

impl Span {
    /// The span of the macro's call site.
    #[must_use]
    pub const fn call_site() -> Self {
        Self
    }

    /// The span time-macros gives the tokens it makes.
    #[must_use]
    pub const fn mixed_site() -> Self {
        Self
    }

    /// The empty span at this span's start.
    #[must_use]
    pub const fn start(&self) -> Self {
        Self
    }

    /// The empty span at this span's end.
    #[must_use]
    pub const fn end(&self) -> Self {
        Self
    }
}

/// A sequence of token trees.
#[derive(Clone, Default)]
pub struct TokenStream(proc_macro2::TokenStream);

impl TokenStream {
    /// An empty stream.
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    /// Whether the stream holds no tokens.
    #[must_use]
    pub fn is_empty(&self) -> bool {
        self.0.is_empty()
    }
}

impl FromStr for TokenStream {
    type Err = LexError;

    fn from_str(source: &str) -> Result<Self, LexError> {
        proc_macro2::TokenStream::from_str(source).map(Self)
    }
}

impl fmt::Display for TokenStream {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        self.0.fmt(f)
    }
}

impl From<TokenTree> for TokenStream {
    fn from(tree: TokenTree) -> Self {
        Self(proc_macro2::TokenStream::from(tree.into_inner()))
    }
}

impl IntoIterator for TokenStream {
    type Item = TokenTree;
    type IntoIter = token_stream::IntoIter;

    fn into_iter(self) -> token_stream::IntoIter {
        token_stream::IntoIter(self.0.into_iter())
    }
}

impl FromIterator<TokenTree> for TokenStream {
    fn from_iter<I: IntoIterator<Item = TokenTree>>(trees: I) -> Self {
        Self(trees.into_iter().map(TokenTree::into_inner).collect())
    }
}

impl FromIterator<Self> for TokenStream {
    fn from_iter<I: IntoIterator<Item = Self>>(streams: I) -> Self {
        Self(streams.into_iter().map(|stream| stream.0).collect())
    }
}

impl Extend<TokenTree> for TokenStream {
    fn extend<I: IntoIterator<Item = TokenTree>>(&mut self, trees: I) {
        self.0.extend(trees.into_iter().map(TokenTree::into_inner));
    }
}

impl Extend<Self> for TokenStream {
    fn extend<I: IntoIterator<Item = Self>>(&mut self, streams: I) {
        self.0.extend(streams.into_iter().map(|stream| stream.0));
    }
}

/// The iterator over a stream's token trees.
pub mod token_stream {
    use super::TokenTree;

    /// Iterates a stream's token trees, by value.
    #[derive(Clone)]
    pub struct IntoIter(pub(super) proc_macro2::token_stream::IntoIter);

    impl Iterator for IntoIter {
        type Item = TokenTree;

        fn next(&mut self) -> Option<TokenTree> {
            self.0.next().map(TokenTree::from_inner)
        }
    }
}

/// One token, or a delimited group of them.
#[derive(Clone)]
pub enum TokenTree {
    /// A delimited group.
    Group(Group),
    /// An identifier.
    Ident(Ident),
    /// A punctuation character.
    Punct(Punct),
    /// A literal.
    Literal(Literal),
}

impl TokenTree {
    fn from_inner(tree: proc_macro2::TokenTree) -> Self {
        match tree {
            proc_macro2::TokenTree::Group(group) => Self::Group(Group(group)),
            proc_macro2::TokenTree::Ident(ident) => Self::Ident(Ident(ident)),
            proc_macro2::TokenTree::Punct(punct) => Self::Punct(Punct(punct)),
            proc_macro2::TokenTree::Literal(literal) => Self::Literal(Literal(literal)),
        }
    }

    fn into_inner(self) -> proc_macro2::TokenTree {
        match self {
            Self::Group(group) => group.0.into(),
            Self::Ident(ident) => ident.0.into(),
            Self::Punct(punct) => punct.0.into(),
            Self::Literal(literal) => literal.0.into(),
        }
    }

    /// The tree's span.
    #[must_use]
    pub const fn span(&self) -> Span {
        Span
    }

    /// Sets the tree's span, which here holds nothing.
    pub const fn set_span(&mut self, _span: Span) {}
}

impl fmt::Display for TokenTree {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Group(group) => group.fmt(f),
            Self::Ident(ident) => ident.fmt(f),
            Self::Punct(punct) => punct.fmt(f),
            Self::Literal(literal) => literal.fmt(f),
        }
    }
}

macro_rules! tree_from {
    ($($variant:ident)*) => {$(
        impl From<$variant> for TokenTree {
            fn from(tree: $variant) -> Self {
                Self::$variant(tree)
            }
        }

        impl fmt::Display for $variant {
            fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                self.0.fmt(f)
            }
        }

        impl $variant {
            /// The token's span.
            #[must_use]
            pub const fn span(&self) -> Span {
                Span
            }

            /// Sets the token's span, which here holds nothing.
            pub const fn set_span(&mut self, _span: Span) {}
        }
    )*};
}

tree_from![Group Ident Punct Literal];

/// A delimited group of tokens.
#[derive(Clone)]
pub struct Group(proc_macro2::Group);

impl Group {
    /// A group of `stream` inside `delimiter`.
    #[must_use]
    pub fn new(delimiter: Delimiter, stream: TokenStream) -> Self {
        Self(proc_macro2::Group::new(delimiter, stream.0))
    }

    /// The group's delimiter.
    #[must_use]
    pub fn delimiter(&self) -> Delimiter {
        self.0.delimiter()
    }

    /// The tokens inside the delimiters.
    #[must_use]
    pub fn stream(&self) -> TokenStream {
        TokenStream(self.0.stream())
    }
}

/// An identifier.
#[derive(Clone)]
pub struct Ident(proc_macro2::Ident);

impl Ident {
    /// The identifier `string`.
    #[must_use]
    pub fn new(string: &str, _span: Span) -> Self {
        Self(proc_macro2::Ident::new(
            string,
            proc_macro2::Span::call_site(),
        ))
    }
}

/// A punctuation character.
#[derive(Clone)]
pub struct Punct(proc_macro2::Punct);

impl Punct {
    /// The character `ch`, joined to the next token or not.
    #[must_use]
    pub fn new(ch: char, spacing: Spacing) -> Self {
        Self(proc_macro2::Punct::new(ch, spacing))
    }

    /// The character.
    #[must_use]
    pub fn as_char(&self) -> char {
        self.0.as_char()
    }
}

impl PartialEq<char> for Punct {
    fn eq(&self, other: &char) -> bool {
        self.0.as_char() == *other
    }
}

/// A literal.
#[derive(Clone)]
pub struct Literal(proc_macro2::Literal);

macro_rules! unsuffixed {
    ($($name:ident: $type:ty)*) => {
        impl Literal {$(
            /// An unsuffixed integer literal.
            #[must_use]
            pub fn $name(value: $type) -> Self {
                Self(proc_macro2::Literal::$name(value))
            }
        )*}
    };
}

unsuffixed! {
    i8_unsuffixed: i8
    u8_unsuffixed: u8
    u16_unsuffixed: u16
    i32_unsuffixed: i32
    u32_unsuffixed: u32
    i64_unsuffixed: i64
    usize_unsuffixed: usize
}

impl Literal {
    /// A string literal.
    #[must_use]
    pub fn string(string: &str) -> Self {
        Self(proc_macro2::Literal::string(string))
    }

    /// A byte string literal.
    #[must_use]
    pub fn byte_string(bytes: &[u8]) -> Self {
        Self(proc_macro2::Literal::byte_string(bytes))
    }
}
