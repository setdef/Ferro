// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What ferro-time asks of time-macros: each macro run on a String, and
//! what it expanded to, read back as numbers
//! (`doc/contributors/design/gems/time.md`, "Macros").
//!
//! Each function lexes the String as rustc lexes a macro's input, runs
//! time-macros' own entry point on the tokens, and reads its expansion: a
//! `compile_error!` becomes the refusal, with time-macros' text, and a
//! value becomes the integers the expansion hands time's constructors, in
//! the order it hands them.

use crate::proc_macro::{TokenStream, TokenTree};

/// Why a macro refused its input.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Refusal {
    /// The input is not a Rust token stream, in proc-macro2's words.
    Lex(String),
    /// time-macros refused the tokens, in its words.
    Macro(String),
}

impl std::fmt::Display for Refusal {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Lex(text) | Self::Macro(text) => f.write_str(text),
        }
    }
}

/// A date as `date!` expands to it: its year and its day of the year.
pub type Date = (i32, u16);
/// A time as `time!` expands to it: hour, minute, second, nanosecond.
pub type Time = (u8, u8, u8, u32);
/// An offset as `offset!` expands to it: hours, minutes, seconds.
pub type Offset = (i8, i8, i8);

/// What `datetime!` expands to.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct DateTime {
    /// The date.
    pub date: Date,
    /// The time.
    pub time: Time,
    /// The offset, if the input gave one.
    pub offset: Option<Offset>,
}

/// Runs `expand` on `input` and answers the integers of its expansion.
fn integers(input: &str, expand: fn(TokenStream) -> TokenStream) -> Result<Vec<i64>, Refusal> {
    let tokens: TokenStream = input
        .parse()
        .map_err(|err: crate::proc_macro::LexError| Refusal::Lex(err.to_string()))?;
    let expansion = expand(tokens);
    if let Some(message) = compile_error(expansion.clone()) {
        return Err(Refusal::Macro(message));
    }
    let mut found = Vec::new();
    collect(expansion, &mut found);
    Ok(found)
}

/// The message of a `compile_error!` expansion, or `None` for a value.
fn compile_error(expansion: TokenStream) -> Option<String> {
    let mut trees = expansion.into_iter();
    while let Some(tree) = trees.next() {
        if let TokenTree::Ident(ident) = &tree
            && ident.to_string() == "compile_error"
        {
            let group = trees.find_map(|tree| match tree {
                TokenTree::Group(group) => Some(group),
                _ => None,
            })?;
            let (_, bytes) =
                crate::helpers::get_string_literal(false, group.stream().into_iter()).ok()?;
            return Some(String::from_utf8_lossy(&bytes).into_owned());
        }
    }
    None
}

/// Every integer literal in `stream`, depth first, in order. proc-macro2
/// holds a negative literal as a `-` and the literal after it, as rustc
/// lexes `-1`, so a `-` just before a literal negates it.
fn collect(stream: TokenStream, found: &mut Vec<i64>) {
    let mut negative = false;
    for tree in stream {
        match tree {
            TokenTree::Group(group) => collect(group.stream(), found),
            TokenTree::Literal(literal) => {
                if let Ok(value) = literal.to_string().parse::<i64>() {
                    found.push(if negative { -value } else { value });
                }
            }
            TokenTree::Punct(punct) if punct.as_char() == '-' => {
                negative = true;
                continue;
            }
            TokenTree::Ident(_) | TokenTree::Punct(_) => {}
        }
        negative = false;
    }
}

/// Converts the `index`th integer, which time-macros made from a value of
/// type `T`.
fn at<T: TryFrom<i64>>(found: &[i64], index: usize) -> T {
    found
        .get(index)
        .and_then(|value| T::try_from(*value).ok())
        .unwrap_or_else(|| unreachable!("time-macros expanded to an unexpected value"))
}

fn date_at(found: &[i64], index: usize) -> Date {
    (at(found, index), at(found, index + 1))
}

fn time_at(found: &[i64], index: usize) -> Time {
    (
        at(found, index),
        at(found, index + 1),
        at(found, index + 2),
        at(found, index + 3),
    )
}

fn offset_at(found: &[i64], index: usize) -> Offset {
    (at(found, index), at(found, index + 1), at(found, index + 2))
}

/// `date!(input)`.
///
/// # Errors
///
/// What time-macros refuses, or what does not lex.
pub fn date(input: &str) -> Result<Date, Refusal> {
    integers(input, crate::date).map(|found| date_at(&found, 0))
}

/// `time!(input)`.
///
/// # Errors
///
/// What time-macros refuses, or what does not lex.
pub fn time(input: &str) -> Result<Time, Refusal> {
    integers(input, crate::time).map(|found| time_at(&found, 0))
}

/// `offset!(input)`.
///
/// # Errors
///
/// What time-macros refuses, or what does not lex.
pub fn offset(input: &str) -> Result<Offset, Refusal> {
    integers(input, crate::offset).map(|found| offset_at(&found, 0))
}

/// `datetime!(input)`.
///
/// # Errors
///
/// What time-macros refuses, or what does not lex.
pub fn datetime(input: &str) -> Result<DateTime, Refusal> {
    integers(input, crate::datetime).map(|found| DateTime {
        date: date_at(&found, 0),
        time: time_at(&found, 2),
        offset: (found.len() > 6).then(|| offset_at(&found, 6)),
    })
}

/// `utc_datetime!(input)`.
///
/// # Errors
///
/// What time-macros refuses, or what does not lex.
pub fn utc_datetime(input: &str) -> Result<(Date, Time), Refusal> {
    integers(input, crate::utc_datetime).map(|found| (date_at(&found, 0), time_at(&found, 2)))
}

/// `timestamp!(input)`: the seconds and nanoseconds it hands
/// `Timestamp::__new_unchecked`, unchecked, as time-macros computes them.
///
/// # Errors
///
/// What time-macros refuses, or what does not lex.
pub fn timestamp(input: &str) -> Result<(i64, u32), Refusal> {
    integers(input, crate::timestamp).map(|found| (at(&found, 0), at(&found, 1)))
}
