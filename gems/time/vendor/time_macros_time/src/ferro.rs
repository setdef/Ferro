// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What ferro-time asks of time-macros: each macro run on a String, and
//! what it expanded to, read back as numbers
//! (`docs/contributors/design/gems/time.md`, "Macros").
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
    /// time-macros panicked, with this message: rustc reports a
    /// procedural macro's panic as a compile error, "proc macro panicked".
    Panic(String),
}

impl std::fmt::Display for Refusal {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Lex(text) | Self::Macro(text) | Self::Panic(text) => f.write_str(text),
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

/// A modifier setting the expansion passes to a `with_*` builder, or
/// `Ignore::count`'s count.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Setting {
    /// `true` or `false`.
    Bool(bool),
    /// A variant of one of time's modifier enums, by name.
    Variant(String),
    /// `Ignore`'s count.
    Count(u16),
}

/// A component as `format_description!` expands it: its name, the same in
/// time's `Component` and in version 3's items, and each setting that
/// differs from the modifier's `default()`, by field name, in order.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Component {
    /// The component's name, such as `Day`.
    pub name: String,
    /// The settings, as `(field, value)`, for `with_<field>`, or
    /// `("count", Setting::Count(n))` for `Ignore::count`.
    pub settings: Vec<(String, Setting)>,
}

/// A format item as `format_description!` expands it, either version.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Item {
    /// Bytes that are not UTF-8 (versions 1 and 2 only).
    Literal(Vec<u8>),
    /// Text.
    StringLiteral(String),
    /// A component.
    Component(Component),
    /// Items in sequence.
    Compound(Vec<Item>),
    /// An optional item; versions 1 and 2 always format it.
    Optional {
        /// Whether the item is formatted.
        format: bool,
        /// The item.
        item: Box<Item>,
    },
    /// The first of these items that parses.
    First(Vec<Item>),
}

/// What `format_description!` expands to.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Description {
    /// A version 1 or 2 description: a `StaticFormatDescription`, the
    /// slice of `BorrowedFormatItem`s.
    Items(Vec<Item>),
    /// A version 3 description, the item `into_opaque` wraps.
    V3(Item),
}

/// The literal `format_description!` reads its description from.
#[derive(Debug, Clone, Copy)]
pub enum Text<'a> {
    /// A string literal.
    Str(&'a str),
    /// A byte string literal, `b"..."`.
    Bytes(&'a [u8]),
}

/// What a checked build of time-macros 0.2.32 panics with for a byte
/// string escape from `\xA0` to `\xFF`, the only way to write those
/// bytes in one: `backslash_x` computes `0x10 * (b0 - b'0')` in a `u8`
/// (`src/helpers/string.rs:154-161`), which overflows for a first digit
/// from `A` to `F`. Without overflow checks it builds other bytes, so the
/// input is refused in every build, with the checked build's text.
pub const BYTE_ESCAPE_OVERFLOW: &str = "attempt to multiply with overflow";

/// The deepest nesting `format_description!` may hold: time's run-time
/// parser counts nesting in a `u8` and stops past this
/// (`src/format_description/parse/lexer_ast.rs:495-515`), while time-macros
/// has no limit and recurses at every level, toward a native stack
/// overflow (`docs/contributors/design/gems/time.md`, "Macros").
pub const MAX_DEPTH: u32 = 255;

/// The refusal of a description nested deeper than `MAX_DEPTH`, in the
/// words the gem refuses a deeper item tree with.
pub const TOO_DEEP: &str = "format items nested more than 255 levels deep";

/// The deepest bracket nesting in `text`, as time-macros 0.2.32's lexer
/// counts it (`src/format_description/lexer.rs:132-292`): `[` opens and `]`
/// closes, but version 1's `[[` outside a component's name is an escaped
/// bracket, versions 2 and 3 escape `\\`, `\[`, and `\]`, and `]` at the top
/// level is text. The count stops where the lexer stops with an error.
/// A time-macros release that changes its lexer fails the vendored-copy
/// test, and this must be checked against it again.
#[must_use]
pub fn nesting_depth(version_1: bool, text: &[u8]) -> u32 {
    let (mut depth, mut deepest, mut name_seen) = (0_u32, 0_u32, false);
    let mut at = 0;
    while let Some(&byte) = text.get(at) {
        match byte {
            b'\\' if !version_1 => match text.get(at + 1) {
                Some(b'\\' | b'[' | b']') => at += 2,
                _ => return deepest,
            },
            b'[' if version_1 && !name_seen && text.get(at + 1) == Some(&b'[') => at += 2,
            b'[' => {
                depth += 1;
                at += 1;
            }
            b']' if depth > 0 => {
                depth -= 1;
                if version_1 {
                    name_seen = depth != 0;
                }
                at += 1;
            }
            _ if depth == 0 => {
                at += 1;
                while let Some(&next) = text.get(at) {
                    if (!version_1 && next == b'\\') || next == b'[' {
                        break;
                    }
                    at += 1;
                }
            }
            _ => {
                let start = at;
                let whitespace = byte.is_ascii_whitespace();
                at += 1;
                while let Some(&next) = text.get(at) {
                    if matches!(next, b'\\' | b'[' | b']') || whitespace != next.is_ascii_whitespace() {
                        break;
                    }
                    at += 1;
                }
                if std::str::from_utf8(&text[start..at]).is_err() {
                    return deepest;
                }
                if version_1 && !whitespace {
                    name_seen = true;
                }
            }
        }
        deepest = deepest.max(depth);
    }
    deepest
}

/// `format_description!(version = <version>, <text>)`, with `version`
/// lexed as Rust source.
///
/// # Errors
///
/// What time-macros refuses or panics on, a byte from `0xA0` to `0xFF` in
/// a byte string (`BYTE_ESCAPE_OVERFLOW`), a description nested deeper
/// than `MAX_DEPTH` (`TOO_DEEP`), or a `version` that does not lex.
pub fn format_description(version: &str, text: Text<'_>) -> Result<Description, Refusal> {
    if let Text::Bytes(bytes) = text
        && bytes.iter().any(|byte| *byte >= 0xA0)
    {
        return Err(Refusal::Macro(BYTE_ESCAPE_OVERFLOW.to_owned()));
    }
    let bytes = match text {
        Text::Str(text) => text.as_bytes(),
        Text::Bytes(bytes) => bytes,
    };
    if matches!(version, "1" | "2" | "3") && nesting_depth(version == "1", bytes) > MAX_DEPTH {
        return Err(Refusal::Macro(TOO_DEEP.to_owned()));
    }
    let mut tokens: TokenStream = format!("version = {version},")
        .parse()
        .map_err(|err: crate::proc_macro::LexError| Refusal::Lex(err.to_string()))?;
    let literal = match text {
        Text::Str(text) => crate::proc_macro::Literal::string(text),
        Text::Bytes(bytes) => crate::proc_macro::Literal::byte_string(bytes),
    };
    tokens.extend([TokenTree::Literal(literal)]);
    let expand = std::panic::AssertUnwindSafe(|| crate::format_description(tokens));
    let expansion = std::panic::catch_unwind(expand).map_err(|payload| {
        Refusal::Panic(
            payload
                .downcast_ref::<&str>()
                .map(|text| (*text).to_owned())
                .or_else(|| payload.downcast_ref::<String>().cloned())
                .unwrap_or_else(|| "Box<dyn Any>".to_owned()),
        )
    })?;
    if let Some(message) = compile_error(expansion.clone()) {
        return Err(Refusal::Macro(message));
    }
    Ok(read_description(expansion))
}

/// The value no reading of time-macros' own expansion can miss.
fn unexpected() -> ! {
    unreachable!("time-macros expanded to an unexpected value")
}

/// `const { use ...; &[items] as StaticFormatDescription }` or
/// `const { use ...; use ...; item.into_opaque() }`.
fn read_description(expansion: TokenStream) -> Description {
    let body = expansion
        .into_iter()
        .find_map(|tree| match tree {
            TokenTree::Group(group) => Some(group.stream()),
            _ => None,
        })
        .unwrap_or_else(|| unexpected());
    let trees: Vec<TokenTree> = body.into_iter().collect();
    // Past the last `use ...;`.
    let start = trees
        .iter()
        .rposition(|tree| matches!(tree, TokenTree::Punct(punct) if punct.as_char() == ';'))
        .map_or(0, |at| at + 1);
    let rest = &trees[start..];
    if matches!(rest.first(), Some(TokenTree::Punct(punct)) if punct.as_char() == '&') {
        match rest.get(1) {
            Some(TokenTree::Group(group)) => Description::Items(read_list(group.stream())),
            _ => unexpected(),
        }
    } else {
        // Everything before `. into_opaque ()`.
        let end = rest
            .iter()
            .rposition(|tree| matches!(tree, TokenTree::Punct(punct) if punct.as_char() == '.'))
            .unwrap_or_else(|| unexpected());
        Description::V3(read_item(&rest[..end]))
    }
}

/// Items separated by commas.
fn read_list(stream: TokenStream) -> Vec<Item> {
    let trees: Vec<TokenTree> = stream.into_iter().collect();
    trees
        .split(|tree| matches!(tree, TokenTree::Punct(punct) if punct.as_char() == ','))
        .filter(|item| !item.is_empty())
        .map(read_item)
        .collect()
}

/// The last identifier of the path that starts `trees`, and the trees after
/// it.
fn path(trees: &[TokenTree]) -> (String, &[TokenTree]) {
    let mut last = None;
    let mut at = 0;
    while let Some(tree) = trees.get(at) {
        match tree {
            TokenTree::Ident(ident) => last = Some(ident.to_string()),
            TokenTree::Punct(punct) if punct.as_char() == ':' => {}
            _ => break,
        }
        at += 1;
    }
    (last.unwrap_or_else(|| unexpected()), &trees[at..])
}

/// The trees of the group `trees` starts with.
fn group(trees: &[TokenTree]) -> Vec<TokenTree> {
    match trees.first() {
        Some(TokenTree::Group(group)) => group.stream().into_iter().collect(),
        _ => unexpected(),
    }
}

/// The items of the first bracketed list in `trees`, looking inside
/// `const { ... }` and `{ 0: ... }`.
fn first_list(trees: &[TokenTree]) -> Vec<Item> {
    for tree in trees {
        if let TokenTree::Group(group) = tree {
            if group.delimiter() == crate::proc_macro::Delimiter::Bracket {
                return read_list(group.stream());
            }
            let inner: Vec<TokenTree> = group.stream().into_iter().collect();
            return first_list(&inner);
        }
    }
    unexpected()
}

/// The item after the first `&` in `trees`.
fn after_ampersand(trees: &[TokenTree]) -> Item {
    let at = trees
        .iter()
        .position(|tree| matches!(tree, TokenTree::Punct(punct) if punct.as_char() == '&'))
        .unwrap_or_else(|| unexpected());
    read_item(&trees[at + 1..])
}

/// The text or bytes of the literal `trees` holds.
fn literal_bytes(trees: Vec<TokenTree>) -> Vec<u8> {
    crate::helpers::get_string_literal(true, trees.into_iter())
        .map(|(_, bytes)| bytes)
        .unwrap_or_else(|_| unexpected())
}

/// One item, `BorrowedFormatItem::...` or `FormatDescriptionV3Inner::...`.
fn read_item(trees: &[TokenTree]) -> Item {
    let (variant, rest) = path(trees);
    match variant.as_str() {
        "Literal" => Item::Literal(literal_bytes(group(rest))),
        "StringLiteral" | "BorrowedLiteral" => Item::StringLiteral(
            String::from_utf8(literal_bytes(group(rest))).unwrap_or_else(|_| unexpected()),
        ),
        "Component" => {
            // `{ 0: Component::Name(modifier) }`
            let inner = group(rest);
            let at = inner
                .iter()
                .position(|tree| matches!(tree, TokenTree::Ident(_)))
                .unwrap_or_else(|| unexpected());
            let (name, modifier) = path(&inner[at..]);
            Item::Component(read_component(name, &group(modifier)))
        }
        "Compound" | "BorrowedCompound" => Item::Compound(first_list(rest)),
        "First" | "BorrowedFirst" => Item::First(first_list(rest)),
        "Optional" => Item::Optional {
            format: true,
            item: Box::new(after_ampersand(&group(rest))),
        },
        "BorrowedOptional" => {
            // `{ format: <bool>, item: &item }`
            let inner = group(rest);
            let format =
                matches!(inner.get(2), Some(TokenTree::Ident(ident)) if ident.to_string() == "true");
            Item::Optional {
                format,
                item: Box::new(after_ampersand(&inner)),
            }
        }
        // A version 3 component: `FormatDescriptionV3Inner::Name(modifier)`.
        name => Item::Component(read_component(name.to_owned(), &group(rest))),
    }
}

/// A component's modifier: `Name::default()` followed by `.with_field(value)`
/// calls, or `Ignore::count(n)`, in a group of its own.
fn read_component(name: String, trees: &[TokenTree]) -> Component {
    let trees: Vec<TokenTree> = match trees {
        [TokenTree::Group(group)] => group.stream().into_iter().collect(),
        other => other.to_vec(),
    };
    let mut settings = Vec::new();
    let mut place = 0;
    while let Some(tree) = trees.get(place) {
        if let TokenTree::Ident(ident) = tree {
            let method = ident.to_string();
            if let (Some(field), Some(TokenTree::Group(argument))) =
                (method.strip_prefix("with_"), trees.get(place + 1))
            {
                settings.push((field.to_owned(), read_setting(argument.stream())));
            } else if method == "count" {
                let mut found = Vec::new();
                if let Some(TokenTree::Group(argument)) = trees.get(place + 1) {
                    collect(argument.stream(), &mut found);
                }
                let count = at(&found, found.len().wrapping_sub(1));
                settings.push(("count".to_owned(), Setting::Count(count)));
            }
        }
        place += 1;
    }
    Component { name, settings }
}

/// `true`, `false`, or an enum variant's path.
fn read_setting(stream: TokenStream) -> Setting {
    let trees: Vec<TokenTree> = stream.into_iter().collect();
    match trees.as_slice() {
        [TokenTree::Ident(ident)] if ident.to_string() == "true" => Setting::Bool(true),
        [TokenTree::Ident(ident)] if ident.to_string() == "false" => Setting::Bool(false),
        _ => Setting::Variant(path(&trees).0),
    }
}
