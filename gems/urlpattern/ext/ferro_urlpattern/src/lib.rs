// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The native half of ferro-urlpattern: Ruby bindings for urlpattern 0.6.0.
//!
//! Ruby owns the public API (`lib/ferro/urlpattern`). The functions here
//! live on `Ferro::Urlpattern::Native`, a private module, and cross as
//! plain values: an init as an Array of its nine fields, a component as an
//! Array of its parts (`component_value`), and an error as the variant's
//! name with its payload, which Ruby turns into an exception
//! (`Error.from_native`). `Native::Pattern` holds a compiled
//! `UrlPattern<regex::Regex>` or `UrlPattern<quirks::EcmaRegexp>`, so a
//! match compiles no regular expression the crate does not compile itself.
//!
//! A panic never reaches magnus, which would turn it into Ruby's
//! uncatchable `fatal` (magnus 0.9.4 `src/error.rs:295-299`): every call
//! into urlpattern runs under `catch_unwind` and raises
//! `Ferro::Urlpattern::Error` instead
//! (`docs/contributors/design/translation.md`, the error rule).

use std::any::Any;
use std::cell::{Cell, RefCell};
use std::panic::{self, AssertUnwindSafe};
use std::sync::Arc;

mod caller;

use caller::{Active, Held};

use magnus::{
    function, method, prelude::*, typed_data::Obj, DataTypeFunctions, Error, ExceptionClass,
    IntoValue, RArray, RClass, RModule, RString, Ruby, TryConvert, TypedData, Value,
};
use regex::Regex;
use urlpattern::component::Component;
use urlpattern::matcher::{InnerMatcher, Matcher};
use urlpattern::parser::{
    Options as ParserOptions, Part, PartModifier, PartType, FULL_WILDCARD_REGEXP_VALUE,
};
use urlpattern::quirks::EcmaRegexp;
use urlpattern::regexp::RegExp;
use urlpattern::{
    RegexSyntax, UrlPattern, UrlPatternComponentResult, UrlPatternInit, UrlPatternMatchInput,
    UrlPatternOptions, UrlPatternResult,
};

/// A panic inside urlpattern, with its message.
#[derive(Debug, PartialEq, Eq)]
struct Panic(String);

/// Runs `operation`, catching a panic.
fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation))
        .map_err(|payload| Panic(panic_message(payload.as_ref())))
}

/// The message a panic carried, worded as Rust's default panic hook words
/// a payload that is not a string.
fn panic_message(payload: &(dyn Any + Send)) -> String {
    payload
        .downcast_ref::<&str>()
        .map(|message| (*message).to_owned())
        .or_else(|| payload.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "Box<dyn Any>".to_owned())
}

/// Runs `operation`, a call into urlpattern, raising what a caller's method
/// raised inside it, or the base `Error` for a panic.
fn crate_call<T>(ruby: &Ruby, operation: impl FnOnce() -> T) -> Result<T, Error> {
    panic::catch_unwind(AssertUnwindSafe(operation)).map_err(|payload| {
        if payload.is::<caller::Raised>() {
            if let Some(error) = caller::failure() {
                return error;
            }
        }
        base_error(ruby, panicked(&Panic(panic_message(payload.as_ref()))))
    })
}

/// The message of the `Error` a panic raises
/// (`docs/contributors/design/translation.md`, the error rule).
fn panicked(panic: &Panic) -> String {
    format!("urlpattern panicked: {}", panic.0)
}

/// Runs `operation`, catching a panic, which raises
/// `Ferro::Urlpattern::Error` as the error rule has it.
fn guarded<T>(ruby: &Ruby, operation: impl FnOnce() -> T) -> Result<T, Error> {
    capture(operation).map_err(|panic| base_error(ruby, panicked(&panic)))
}

/// An Array of what `values` yields, each pushed as it is made: a Ruby
/// value kept only in a `Vec` is invisible to Ruby's garbage collector, which
/// scans the stack and the registers (ADR 003, "Consequences"), so an
/// allocation while the `Vec` is filled could free it.
fn collect_array(ruby: &Ruby, values: impl Iterator<Item = Value>) -> RArray {
    let array = ruby.ary_new();
    for value in values {
        // `push` fails only for a frozen Array, which this one is not.
        let _ = array.push(value);
    }
    array
}

/// An Array of the expressions, each pushed as it is evaluated, for the
/// reason `collect_array` gives.
macro_rules! ary {
    ($ruby:expr; $($value:expr),* $(,)?) => {{
        let array = $ruby.ary_new();
        $(let _ = array.push($value);)*
        array
    }};
}

mod quirks;
mod std_error;

/// `Ferro::Urlpattern`.
fn gem(ruby: &Ruby) -> Result<RModule, Error> {
    let ferro: RModule = ruby.class_object().const_get("Ferro")?;
    ferro.const_get("Urlpattern")
}

/// `Ferro::Urlpattern::Error` with `message`, for a panic.
fn base_error(ruby: &Ruby, message: String) -> Error {
    match gem(ruby).and_then(|gem| gem.const_get::<_, ExceptionClass>("Error")) {
        Ok(class) => Error::new(class, message),
        Err(error) => error,
    }
}

/// A Ruby `ArgumentError`, for a value the Ruby layer should have refused.
fn argument_error(ruby: &Ruby, message: String) -> Error {
    Error::new(ruby.exception_arg_error(), message)
}

/// How a Rust symbol of urlpattern's reaches Ruby: a variant as a Symbol
/// for one without fields, and as a Hash of one pair for one with, the
/// form serde's derive writes (`docs/contributors/design/translation.md`).
fn tokenizer_error(ruby: &Ruby, error: &urlpattern::Error) -> Option<Value> {
    // `TokenizerError` and `ParserError` are `pub` in private modules, so
    // only their `Debug` text names them.
    let urlpattern::Error::Tokenizer(inner, _) = error else {
        return None;
    };
    let debug = format!("{inner:?}");
    Some(variant_value(ruby, &debug, &format!("{inner}")))
}

/// A `Debug` text of a variant, as the Ruby value of serde's default form.
fn variant_value(ruby: &Ruby, debug: &str, display: &str) -> Value {
    match debug.split_once('(') {
        None => ruby.to_symbol(debug).as_value(),
        Some((name, _)) if name == "InvalidRegex" => {
            let hash = ruby.hash_new();
            let reason = display.strip_prefix("invalid regex: ").unwrap_or(display);
            let _ = hash.aset(ruby.to_symbol(name), reason);
            hash.as_value()
        }
        Some((name, _)) => ruby.to_symbol(name).as_value(),
    }
}

/// The Ruby values of `error`'s payload, for `Error.from_native`.
fn error_payload(ruby: &Ruby, error: &urlpattern::Error) -> RArray {
    use urlpattern::Error as E;
    match error {
        E::BaseUrlRequired | E::BaseUrlWithInit => ruby.ary_new(),
        E::Tokenizer(_, position) => ary![
            ruby;
            tokenizer_error(ruby, error).unwrap_or_else(|| ruby.qnil().as_value()),
            position.into_value_with(ruby)
        ],
        E::Parser(inner) => ary![ruby; parser_error_value(ruby, inner)],
        E::Url(inner) => ary![ruby; ruby.to_symbol(format!("{inner:?}")).as_value()],
        E::RegExp(()) => ary![ruby; ruby.qnil().as_value()],
    }
}

/// `ParserError` as serde's default form writes it: a Hash of one pair
/// from the variant to what it holds. `TokenType` is a Symbol.
fn parser_error_value(ruby: &Ruby, error: &impl std::fmt::Debug) -> Value {
    // `ParserError::ExpectedToken(TokenType, TokenType, String)` and
    // `DuplicateName(String)` are `pub` in a private module; their Debug
    // text is the one fact reachable, parsed here.
    let debug = format!("{error:?}");
    let hash = ruby.hash_new();
    if let Some(rest) = debug.strip_prefix("DuplicateName(") {
        let text = rest.strip_suffix(')').unwrap_or(rest);
        let _ = hash.aset(ruby.to_symbol("DuplicateName"), unquote(text));
    } else if let Some(rest) = debug.strip_prefix("ExpectedToken(") {
        let text = rest.strip_suffix(')').unwrap_or(rest);
        let mut parts = text.splitn(3, ", ");
        let expected = parts.next().unwrap_or_default();
        let found = parts.next().unwrap_or_default();
        let value = unquote(parts.next().unwrap_or_default());
        let _ = hash.aset(
            ruby.to_symbol("ExpectedToken"),
            ary![
                ruby;
                ruby.to_symbol(expected).as_value(),
                ruby.to_symbol(found).as_value(),
                value.into_value_with(ruby)
            ],
        );
    }
    hash.as_value()
}

/// A `Debug`-quoted string, unquoted: the text `str`'s `Debug` writes,
/// with each escape it uses read back as the character it stands for
/// (`\n`, `\r`, `\t`, `\0`, `\'`, `\"`, `\\`, and `\u{...}`).
fn unquote(text: &str) -> String {
    let inner = text
        .strip_prefix('"')
        .and_then(|rest| rest.strip_suffix('"'))
        .unwrap_or(text);
    let mut unquoted = String::with_capacity(inner.len());
    let mut chars = inner.chars();
    while let Some(each) = chars.next() {
        if each != '\\' {
            unquoted.push(each);
            continue;
        }
        // A lone trailing backslash cannot come from `Debug`; it stays one.
        match chars.next().unwrap_or('\\') {
            'n' => unquoted.push('\n'),
            'r' => unquoted.push('\r'),
            't' => unquoted.push('\t'),
            '0' => unquoted.push('\0'),
            'u' => unquoted.push(unicode_escape(&mut chars)),
            other => unquoted.push(other),
        }
    }
    unquoted
}

/// The character of a `\u{...}` escape whose `\u` `chars` has read.
fn unicode_escape(chars: &mut std::str::Chars<'_>) -> char {
    // `Debug` writes only a valid scalar value here, so a malformed escape
    // cannot come from the crate; it stays as the replacement character.
    let digits: String = chars
        .skip_while(|each| *each == '{')
        .take_while(|each| *each != '}')
        .collect();
    u32::from_str_radix(&digits, 16)
        .ok()
        .and_then(char::from_u32)
        .unwrap_or(char::REPLACEMENT_CHARACTER)
}

/// The Ruby exception for `error`, made by `Error.from_native`.
fn raise(ruby: &Ruby, error: &urlpattern::Error) -> Error {
    let built = (|| -> Result<Value, Error> {
        let class: Value = gem(ruby)?.const_get("Error")?;
        let variant = match error {
            urlpattern::Error::BaseUrlRequired => "BaseUrlRequired",
            urlpattern::Error::BaseUrlWithInit => "BaseUrlWithInit",
            urlpattern::Error::Tokenizer(..) => "Tokenizer",
            urlpattern::Error::Parser(_) => "Parser",
            urlpattern::Error::Url(_) => "Url",
            urlpattern::Error::RegExp(()) => "RegExp",
        };
        let payload = error_payload(ruby, error);
        class.funcall("from_native", (variant, payload))
    })();
    match built {
        Ok(exception) => match magnus::Exception::try_convert(exception) {
            Ok(exception) => exception.into(),
            Err(error) => error,
        },
        Err(error) => error,
    }
}

/// An optional String of a Ruby Array, or `None` for `nil`.
fn optional(ruby: &Ruby, parts: RArray, index: isize) -> Result<Option<String>, Error> {
    let _ = ruby;
    parts.entry::<Option<String>>(index)
}

/// A `UrlPatternInit` from the Array of its nine fields: `protocol`,
/// `username`, `password`, `hostname`, `port`, `pathname`, `search`,
/// `hash`, and the base URL as its text.
fn init_of(ruby: &Ruby, parts: RArray) -> Result<UrlPatternInit, Error> {
    let base_url = optional(ruby, parts, 8)?
        .map(|text| url::Url::parse(&text))
        .transpose()
        .map_err(|error| argument_error(ruby, format!("base_url is no URL: {error}")))?;
    Ok(UrlPatternInit {
        protocol: optional(ruby, parts, 0)?,
        username: optional(ruby, parts, 1)?,
        password: optional(ruby, parts, 2)?,
        hostname: optional(ruby, parts, 3)?,
        port: optional(ruby, parts, 4)?,
        pathname: optional(ruby, parts, 5)?,
        search: optional(ruby, parts, 6)?,
        hash: optional(ruby, parts, 7)?,
        base_url,
    })
}

/// The Array of nine fields for `init`.
fn init_value(ruby: &Ruby, init: &UrlPatternInit) -> Value {
    let fields = collect_array(
        ruby,
        [
            &init.protocol,
            &init.username,
            &init.password,
            &init.hostname,
            &init.port,
            &init.pathname,
            &init.search,
            &init.hash,
        ]
        .into_iter()
        .map(|field| field.clone().into_value_with(ruby))
        .chain([init
            .base_url
            .as_ref()
            .map(url::Url::to_string)
            .into_value_with(ruby)]),
    );
    fields.as_value()
}

/// The `RegexSyntax` a syntax's name stands for.
fn regex_syntax_of(ruby: &Ruby, syntax: &str) -> Result<RegexSyntax, Error> {
    match syntax {
        "Rust" => Ok(RegexSyntax::Rust),
        "EcmaScript" => Ok(RegexSyntax::EcmaScript),
        other => Err(argument_error(
            ruby,
            format!("unknown regex syntax {other}"),
        )),
    }
}

/// The `UrlPatternOptions` for a syntax's name and a flag.
fn options_of(ruby: &Ruby, syntax: &str, ignore_case: bool) -> Result<UrlPatternOptions, Error> {
    Ok(UrlPatternOptions {
        regex_syntax: regex_syntax_of(ruby, syntax)?,
        ignore_case,
    })
}

/// A `quirks::EcmaRegexp`, the Ruby `Quirks::EcmaRegexp`. The crate's type
/// keeps its fields private and has no `Clone` (`src/quirks.rs:178`), so a
/// component Ruby holds and the pattern compiled with it share one value
/// through an `Arc`, as a Rust caller's `UrlPattern<EcmaRegexp>` and a
/// borrow of one of its fields do. No method of the crate's changes one, so
/// the sharing is not observable.
#[magnus::wrap(
    class = "Ferro::Urlpattern::Quirks::EcmaRegexp",
    free_immediately,
    size,
    frozen_shareable
)]
#[derive(Clone)]
struct Ecma(Arc<EcmaRegexp>);

/// Each method answers what `EcmaRegexp`'s own answers
/// (`src/quirks.rs:180-205`), so a pattern compiled with `Ecma` is one
/// compiled with `EcmaRegexp`.
impl RegExp for Ecma {
    fn syntax() -> RegexSyntax {
        EcmaRegexp::syntax()
    }

    fn parse(pattern: &str, flags: &str, force_eval: bool) -> Result<Self, ()> {
        EcmaRegexp::parse(pattern, flags, force_eval).map(|regexp| Self(Arc::new(regexp)))
    }

    fn matches<'a>(&self, text: &'a str) -> Option<Vec<Option<&'a str>>> {
        self.0.matches(text)
    }

    fn pattern_string(&self) -> &str {
        self.0.pattern_string()
    }
}

/// A regular expression type of the crate's, as a component's `regexp`
/// crosses between Ruby and Rust.
trait Crossing: RegExp {
    /// The Ruby value of `self`.
    fn to_ruby(&self, ruby: &Ruby) -> Value;

    /// The value a Ruby component holds, as `Self`. A value of another type
    /// raises `TypeError`, as Rust refuses a component of another `R` when
    /// it compiles.
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error>;
}

/// A `regex::Regex` is its pattern's text, as `Regex::as_str` and
/// `Regex::new` round-trip it.
impl Crossing for Regex {
    fn to_ruby(&self, ruby: &Ruby) -> Value {
        self.as_str().into_value_with(ruby)
    }

    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        compiled(ruby, &String::try_convert(value)?)
    }
}

/// An `EcmaRegexp` is the frozen Ruby object that shares it.
impl Crossing for Ecma {
    fn to_ruby(&self, ruby: &Ruby) -> Value {
        frozen(ruby, self.clone()).as_value()
    }

    fn from_ruby(_ruby: &Ruby, value: Value) -> Result<Self, Error> {
        <&Self>::try_convert(value).cloned()
    }
}

/// A caller's regular expression is the object its class's `parse`
/// answered.
impl Crossing for Held {
    fn to_ruby(&self, ruby: &Ruby) -> Value {
        self.object(ruby)
    }

    fn from_ruby(_ruby: &Ruby, value: Value) -> Result<Self, Error> {
        Ok(Self::new(value))
    }
}

/// `value` wrapped as its Ruby class and frozen.
fn frozen<T: TypedData>(ruby: &Ruby, value: T) -> Obj<T> {
    let object = ruby.obj_wrap(value);
    object.freeze();
    object
}

/// The Ruby value of a `Result<R, Error>` field: the regular expression's,
/// or `nil` for the crate's only error here, `Error::RegExp`.
fn regexp_value<R: Crossing>(ruby: &Ruby, regexp: &Result<R, urlpattern::Error>) -> Value {
    regexp
        .as_ref()
        .map_or_else(|_| ruby.qnil().as_value(), |regexp| regexp.to_ruby(ruby))
}

/// An inner matcher as the Array `[kind, a, b]`: `["Literal", literal,
/// nil]`, `["SingleCapture", filter, allow_empty]`, or `["RegExp", regexp,
/// nil]`.
fn inner_matcher_value<R: Crossing>(ruby: &Ruby, inner: &InnerMatcher<R>) -> Value {
    let (kind, first, second): (&str, Value, Value) = match inner {
        InnerMatcher::Literal { literal } => (
            "Literal",
            literal.as_str().into_value_with(ruby),
            ruby.qnil().as_value(),
        ),
        InnerMatcher::SingleCapture {
            filter,
            allow_empty,
        } => (
            "SingleCapture",
            filter.map(String::from).into_value_with(ruby),
            allow_empty.into_value_with(ruby),
        ),
        InnerMatcher::RegExp { regexp } => {
            ("RegExp", regexp_value(ruby, regexp), ruby.qnil().as_value())
        }
    };
    ary![ruby; kind.into_value_with(ruby), first, second].as_value()
}

/// A matcher as the Array `[prefix, suffix, inner, ignore_case]`, its
/// inner matcher as `inner_matcher_value` writes it.
fn matcher_value<R: Crossing>(ruby: &Ruby, matcher: &Matcher<R>) -> Value {
    ary![
        ruby;
        matcher.prefix.as_str().into_value_with(ruby),
        matcher.suffix.as_str().into_value_with(ruby),
        inner_matcher_value(ruby, &matcher.inner),
        matcher.ignore_case.into_value_with(ruby)
    ]
    .as_value()
}

/// A component as an Array of `pattern_string`, `regexp`,
/// `group_name_list`, the matcher, as `matcher_value` writes it, and
/// `has_regexp_group`.
fn component_value<R: Crossing>(ruby: &Ruby, component: &Component<R>) -> Value {
    ary![
        ruby;
        component.pattern_string.as_str().into_value_with(ruby),
        regexp_value(ruby, &component.regexp),
        component.group_name_list.clone().into_value_with(ruby),
        matcher_value(ruby, &component.matcher),
        component.has_regexp_group.into_value_with(ruby)
    ]
    .as_value()
}

/// The eight components of `pattern`, in the order of the crate's fields.
const fn components<R: RegExp>(pattern: &UrlPattern<R>) -> [&Component<R>; 8] {
    [
        &pattern.protocol,
        &pattern.username,
        &pattern.password,
        &pattern.hostname,
        &pattern.port,
        &pattern.pathname,
        &pattern.search,
        &pattern.hash,
    ]
}

/// A compiled pattern, with the regular expression type it was compiled
/// with.
enum Compiled {
    Regex(UrlPattern<Regex>),
    EcmaRegexp(UrlPattern<Ecma>),
    Caller(UrlPattern<Held>),
}

/// The caller's regular expression of `matcher`, if its inner matcher holds
/// one.
fn matcher_held(matcher: &Matcher<Held>) -> Option<&Held> {
    match &matcher.inner {
        InnerMatcher::RegExp { regexp } => regexp.as_ref().ok(),
        InnerMatcher::Literal { .. } | InnerMatcher::SingleCapture { .. } => None,
    }
}

/// The caller's regular expressions of `pattern`: each component's, and its
/// matcher's.
fn held_in(pattern: &UrlPattern<Held>) -> Vec<&Held> {
    components(pattern)
        .into_iter()
        .flat_map(|component| {
            [
                component.regexp.as_ref().ok(),
                matcher_held(&component.matcher),
            ]
        })
        .flatten()
        .collect()
}

/// A pattern compiled with `regex::Regex` or with `Ecma`.
enum Shared {
    Regex(UrlPattern<Regex>),
    EcmaRegexp(UrlPattern<Ecma>),
}

/// A pattern compiled with `regex::Regex` or with `Ecma`, which a Ruby
/// `UrlPattern` holds so that a match compiles nothing the crate would not.
/// It holds no Ruby object, so the collector has nothing to find in it, and
/// no method changes it, so a frozen one is shared between Ractors as it
/// stands, as the translation table's Ractor row has it for a value that is
/// `Send` and `Sync` and not `Clone` (`UrlPattern` derives only `Debug`,
/// urlpattern 0.6.0 `src/lib.rs:289`).
#[magnus::wrap(
    class = "Ferro::Urlpattern::Native::Pattern",
    free_immediately,
    size,
    frozen_shareable
)]
struct NativePattern {
    compiled: Shared,
}

/// Fails the build for a type that is not `Send` and `Sync`.
const fn assert_send_sync<T: Send + Sync>() {}

// A release of urlpattern or regex that took `Send` or `Sync` from what a
// shareable value holds fails here, where a Ractor would otherwise share a
// value that is unsound to share.
const _: () = assert_send_sync::<NativePattern>();
const _: () = assert_send_sync::<Ecma>();

/// A pattern compiled with a caller's class, which holds the caller's
/// objects, and the number of crate calls running on it.
#[derive(TypedData)]
#[magnus(
    class = "Ferro::Urlpattern::Native::CallerPattern",
    free_immediately,
    size,
    mark
)]
struct CallerPattern {
    pattern: UrlPattern<Held>,
    active: Cell<usize>,
}

/// The collector finds the caller's objects through the pattern.
impl DataTypeFunctions for CallerPattern {
    fn mark(&self, marker: &magnus::gc::Marker) {
        for held in held_in(&self.pattern) {
            held.mark(marker);
        }
    }
}

impl Compiled {
    /// The Ruby object that holds the pattern: a `Native::Pattern`, or for a
    /// caller's class a `Native::CallerPattern`, with no crate call running
    /// on it.
    fn into_ruby(self, ruby: &Ruby) -> Value {
        match self {
            Self::Regex(pattern) => NativePattern {
                compiled: Shared::Regex(pattern),
            }
            .into_value_with(ruby),
            Self::EcmaRegexp(pattern) => NativePattern {
                compiled: Shared::EcmaRegexp(pattern),
            }
            .into_value_with(ruby),
            Self::Caller(pattern) => CallerPattern {
                pattern,
                active: Cell::new(0),
            }
            .into_value_with(ruby),
        }
    }
}

/// The regular expression type a Ruby value names: `String`, the crate's
/// default, `Quirks::EcmaRegexp`, or a caller's own class.
enum Kind {
    Regex,
    EcmaRegexp,
    Caller(Value),
}

/// The `Kind` of `regexp`, a class.
fn kind_of(ruby: &Ruby, regexp: Value) -> Result<Kind, Error> {
    if regexp.equal(ruby.class_string())? {
        Ok(Kind::Regex)
    } else if regexp.equal(<Ecma as TypedData>::class(ruby))? {
        Ok(Kind::EcmaRegexp)
    } else {
        Ok(Kind::Caller(regexp))
    }
}

/// The `Kind` the Ruby layer names for the components of a pattern:
/// `"Regex"`, `"EcmaRegexp"`, or `"Caller"`.
fn kind_named(ruby: &Ruby, name: RString) -> Result<Kind, Error> {
    match name.to_string()?.as_str() {
        "Regex" => Ok(Kind::Regex),
        "EcmaRegexp" => Ok(Kind::EcmaRegexp),
        "Caller" => Ok(Kind::Caller(ruby.qnil().as_value())),
        other => Err(argument_error(ruby, format!("unknown regexp {other}"))),
    }
}

/// A regular expression from its text, as the crate's `RegExp::parse` for
/// `regex::Regex` makes one.
fn compiled(ruby: &Ruby, text: &str) -> Result<Regex, Error> {
    Regex::new(text).map_err(|error| argument_error(ruby, format!("regexp: {error}")))
}

/// A `Result<R, Error>` from a field's value, `nil` meaning the error.
fn regexp_of<R: Crossing>(
    ruby: &Ruby,
    value: Option<Value>,
) -> Result<Result<R, urlpattern::Error>, Error> {
    match value {
        Some(value) => Ok(Ok(R::from_ruby(ruby, value)?)),
        None => Ok(Err(urlpattern::Error::RegExp(()))),
    }
}

/// An `InnerMatcher` from the Array `inner_matcher_value` writes.
fn inner_matcher_of<R: Crossing>(ruby: &Ruby, parts: RArray) -> Result<InnerMatcher<R>, Error> {
    let kind: String = parts.entry(0)?;
    match kind.as_str() {
        "Literal" => Ok(InnerMatcher::Literal {
            literal: parts.entry(1)?,
        }),
        "SingleCapture" => Ok(InnerMatcher::SingleCapture {
            filter: parts
                .entry::<Option<String>>(1)?
                .map(|text| single_char(ruby, &text))
                .transpose()?,
            allow_empty: parts.entry(2)?,
        }),
        "RegExp" => Ok(InnerMatcher::RegExp {
            regexp: regexp_of(ruby, parts.entry(1)?)?,
        }),
        other => Err(argument_error(ruby, format!("unknown matcher {other}"))),
    }
}

/// A `Matcher` from the Array `matcher_value` writes.
fn matcher_of<R: Crossing>(ruby: &Ruby, parts: RArray) -> Result<Matcher<R>, Error> {
    Ok(Matcher {
        prefix: parts.entry(0)?,
        suffix: parts.entry(1)?,
        inner: inner_matcher_of(ruby, parts.entry(2)?)?,
        ignore_case: parts.entry(3)?,
    })
}

/// A `Component` from the Array `component_value` writes.
fn component_of<R: Crossing>(ruby: &Ruby, parts: RArray) -> Result<Component<R>, Error> {
    Ok(Component {
        pattern_string: parts.entry(0)?,
        regexp: regexp_of(ruby, parts.entry(1)?)?,
        group_name_list: parts.entry(2)?,
        matcher: matcher_of(ruby, parts.entry(3)?)?,
        has_regexp_group: parts.entry(4)?,
    })
}

/// The one `char` of `text`.
fn single_char(ruby: &Ruby, text: &str) -> Result<char, Error> {
    let mut chars = text.chars();
    match (chars.next(), chars.next()) {
        (Some(only), None) => Ok(only),
        _ => Err(argument_error(
            ruby,
            "expected a one-character String".to_owned(),
        )),
    }
}

/// `Native.full_wildcard_regexp_value`: the crate's
/// `parser::FULL_WILDCARD_REGEXP_VALUE`.
const fn full_wildcard_regexp_value() -> &'static str {
    FULL_WILDCARD_REGEXP_VALUE
}

/// The `PartType` a variant's name stands for.
fn part_type_of(ruby: &Ruby, name: &str) -> Result<PartType, Error> {
    match name {
        "FixedText" => Ok(PartType::FixedText),
        "Regexp" => Ok(PartType::Regexp),
        "SegmentWildcard" => Ok(PartType::SegmentWildcard),
        "FullWildcard" => Ok(PartType::FullWildcard),
        other => Err(argument_error(ruby, format!("unknown part type {other}"))),
    }
}

/// The `PartModifier` a variant's name stands for.
fn part_modifier_of(ruby: &Ruby, name: &str) -> Result<PartModifier, Error> {
    match name {
        "None" => Ok(PartModifier::None),
        "Optional" => Ok(PartModifier::Optional),
        "ZeroOrMore" => Ok(PartModifier::ZeroOrMore),
        "OneOrMore" => Ok(PartModifier::OneOrMore),
        other => Err(argument_error(
            ruby,
            format!("unknown part modifier {other}"),
        )),
    }
}

/// `Native.part_modifier_display(name)`: `PartModifier`'s `Display`.
fn part_modifier_display(ruby: &Ruby, name: RString) -> Result<String, Error> {
    let modifier = part_modifier_of(ruby, &name.to_string()?)?;
    guarded(ruby, || modifier.to_string())
}

/// The panic of `Options::escape_regexp_string` on text that is not ASCII
/// (urlpattern 0.6.0 `src/parser.rs:77`), which `Options::
/// generate_segment_wildcard_regexp` and `parse_pattern_string` reach
/// through a delimiter that is not ASCII (`src/parser.rs:112`). Ruby gets
/// it as an `ArgumentError`, so that the call never panics
/// (`docs/contributors/design/translation.md`, the error rule).
const NOT_ASCII: &str = "assertion failed: input.is_ascii()";

/// The refusal for `text`, which the crate would panic on.
fn non_ascii_refusal(text: &str) -> Option<&'static str> {
    (!text.is_ascii()).then_some(NOT_ASCII)
}

/// The refusal for `options`, whose delimiter the crate escapes.
fn delimiter_refusal(options: &ParserOptions) -> Option<&'static str> {
    options
        .delimiter_code_point
        .and_then(|delimiter| non_ascii_refusal(delimiter.encode_utf8(&mut [0; 4])))
}

/// `ParserOptions` as the Array `[delimiter_code_point, prefix_code_point,
/// regex_syntax, ignore_case]`, the syntax as its name.
fn parser_options_value(ruby: &Ruby, options: &ParserOptions) -> Value {
    let syntax = match options.regex_syntax {
        RegexSyntax::Rust => "Rust",
        RegexSyntax::EcmaScript => "EcmaScript",
    };
    ary![
        ruby;
        options.delimiter_code_point.map(String::from).into_value_with(ruby),
        options.prefix_code_point.as_str().into_value_with(ruby),
        syntax.into_value_with(ruby),
        options.ignore_case.into_value_with(ruby)
    ]
    .as_value()
}

/// The `ParserOptions` of the Array `parser_options_value` writes.
fn parser_options_of(ruby: &Ruby, parts: RArray) -> Result<ParserOptions, Error> {
    Ok(ParserOptions {
        delimiter_code_point: parts
            .entry::<Option<String>>(0)?
            .map(|text| single_char(ruby, &text))
            .transpose()?,
        prefix_code_point: parts.entry(1)?,
        regex_syntax: regex_syntax_of(ruby, &parts.entry::<String>(2)?)?,
        ignore_case: parts.entry(3)?,
    })
}

/// `Native.options(kind)`: `Options::default`, `hostname`, or `pathname`,
/// as `parser_options_value` writes them.
fn options(ruby: &Ruby, kind: RString) -> Result<Value, Error> {
    let kind = kind.to_string()?;
    let options = guarded(ruby, || match kind.as_str() {
        "default" => Some(ParserOptions::default()),
        "hostname" => Some(ParserOptions::hostname()),
        "pathname" => Some(ParserOptions::pathname()),
        _ => None,
    })?
    .ok_or_else(|| argument_error(ruby, format!("unknown options {kind}")))?;
    Ok(parser_options_value(ruby, &options))
}

/// `Native.escape_regexp_string(options, input)`:
/// `Options::escape_regexp_string`.
fn escape_regexp_string(ruby: &Ruby, options: RArray, input: RString) -> Result<String, Error> {
    let options = parser_options_of(ruby, options)?;
    let input = input.to_string()?;
    if let Some(refusal) = non_ascii_refusal(&input) {
        return Err(argument_error(ruby, refusal.to_owned()));
    }
    guarded(ruby, || options.escape_regexp_string(&input))
}

/// `Native.generate_segment_wildcard_regexp(options)`:
/// `Options::generate_segment_wildcard_regexp`.
fn generate_segment_wildcard_regexp(ruby: &Ruby, options: RArray) -> Result<String, Error> {
    let options = parser_options_of(ruby, options)?;
    if let Some(refusal) = delimiter_refusal(&options) {
        return Err(argument_error(ruby, refusal.to_owned()));
    }
    guarded(ruby, || options.generate_segment_wildcard_regexp())
}

/// The name of `kind`'s variant.
const fn part_type_name(kind: &PartType) -> &'static str {
    match kind {
        PartType::FixedText => "FixedText",
        PartType::Regexp => "Regexp",
        PartType::SegmentWildcard => "SegmentWildcard",
        PartType::FullWildcard => "FullWildcard",
    }
}

/// The name of `modifier`'s variant.
const fn part_modifier_name(modifier: &PartModifier) -> &'static str {
    match modifier {
        PartModifier::None => "None",
        PartModifier::Optional => "Optional",
        PartModifier::ZeroOrMore => "ZeroOrMore",
        PartModifier::OneOrMore => "OneOrMore",
    }
}

/// A `Part` as the Array `[kind, value, modifier, name, prefix, suffix]`,
/// the kind and the modifier as their variants' names.
fn part_value(ruby: &Ruby, part: &Part) -> Value {
    ary![
        ruby;
        part_type_name(&part.kind).into_value_with(ruby),
        part.value.as_str().into_value_with(ruby),
        part_modifier_name(&part.modifier).into_value_with(ruby),
        part.name.as_str().into_value_with(ruby),
        part.prefix.as_str().into_value_with(ruby),
        part.suffix.as_str().into_value_with(ruby)
    ]
    .as_value()
}

/// The first exception the encoding callback raised during one call into
/// `parse_pattern_string`. magnus calls Ruby under `rb_protect`, so the
/// exception comes back as an `Err` and unwinds through none of the crate's
/// frames; the crate stops at the `Err` the callback answers for it, and
/// the caller raises the exception once the crate returns. It lives in that
/// call's frame, on the stack, where Ruby's garbage collector finds the
/// exception it holds. The same design is ferro-idna's `Failure`.
#[derive(Default)]
struct Failure(RefCell<Option<Error>>);

impl Failure {
    /// What the callback answers the crate once Ruby has raised: the crate
    /// stops at any `Err`, and the exception is raised in place of it.
    const STOP: urlpattern::Error = urlpattern::Error::BaseUrlRequired;

    /// Calls `encode` with `text`, or answers `STOP` without calling it
    /// after a failure.
    fn encode(&self, encode: Value, text: &str) -> Result<String, urlpattern::Error> {
        if self.0.borrow().is_some() {
            return Err(Self::STOP);
        }
        encode.funcall("call", (text,)).map_err(|error| {
            *self.0.borrow_mut() = Some(error);
            Self::STOP
        })
    }

    /// The exception, if any, for the caller to raise.
    fn take(&self) -> Option<Error> {
        self.0.borrow_mut().take()
    }
}

/// `Native.parse_pattern_string(input, options, encode)`:
/// `parser::parse_pattern_string`, whose encoding callback calls `encode`
/// with each piece of text. Answers an Array of `part_value`s.
fn parse_pattern_string(
    ruby: &Ruby,
    input: RString,
    options: RArray,
    encode: Value,
) -> Result<RArray, Error> {
    let options = parser_options_of(ruby, options)?;
    if let Some(refusal) = delimiter_refusal(&options) {
        return Err(argument_error(ruby, refusal.to_owned()));
    }
    let input = input.to_string()?;
    let failure = Failure::default();
    let parsed = guarded(ruby, || {
        urlpattern::parser::parse_pattern_string(&input, &options, |text| {
            failure.encode(encode, text)
        })
    })?;
    if let Some(error) = failure.take() {
        return Err(error);
    }
    let parts = parsed.map_err(|error| raise(ruby, &error))?;
    Ok(collect_array(
        ruby,
        parts.iter().map(|part| part_value(ruby, part)),
    ))
}

/// `Matcher::matches` on `matcher`: `nil`, or an Array of the captures, each
/// a String or `nil`.
fn matches_on<R: RegExp>(ruby: &Ruby, matcher: &Matcher<R>, input: &str) -> Result<Value, Error> {
    let found = crate_call(ruby, || matcher.matches(input))?;
    Ok(found.map_or_else(
        || ruby.qnil().as_value(),
        |captures| {
            collect_array(
                ruby,
                captures
                    .into_iter()
                    .map(|capture| capture.into_value_with(ruby)),
            )
            .as_value()
        },
    ))
}

/// `Native.matcher_matches(regexp, matcher, input)`: `Matcher::matches` for
/// the regular expression type `regexp` names.
fn matcher_matches(
    ruby: &Ruby,
    regexp: RString,
    matcher: RArray,
    input: RString,
) -> Result<Value, Error> {
    let input = input.to_string()?;
    match kind_named(ruby, regexp)? {
        Kind::Regex => matches_on(ruby, &matcher_of::<Regex>(ruby, matcher)?, &input),
        Kind::EcmaRegexp => matches_on(ruby, &matcher_of::<Ecma>(ruby, matcher)?, &input),
        Kind::Caller(_) => {
            // The matcher stays on this frame, where the collector finds
            // the caller's object and does not move it, as it does for a
            // pattern's, which `CallerPattern` marks.
            let matcher = matcher_of::<Held>(ruby, matcher)?;
            let running = Cell::new(0);
            let _active = Active::start(&running, matcher_held(&matcher).into_iter().collect());
            let found = matches_on(ruby, &matcher, &input);
            std::hint::black_box(&matcher);
            found
        }
    }
}

/// `Native.parse(regexp, init, syntax, ignore_case)`: `UrlPattern::parse`
/// with the regular expression type `regexp` names, answering
/// `[pattern, components]`.
fn parse(
    ruby: &Ruby,
    regexp: Value,
    init: RArray,
    syntax: RString,
    ignore_case: bool,
) -> Result<RArray, Error> {
    let init = init_of(ruby, init)?;
    let options = options_of(ruby, &syntax.to_string()?, ignore_case)?;
    match kind_of(ruby, regexp)? {
        Kind::Regex => parse_as(ruby, (init, options), UrlPattern::parse, Compiled::Regex),
        Kind::EcmaRegexp => parse_as(
            ruby,
            (init, options),
            UrlPattern::parse,
            Compiled::EcmaRegexp,
        ),
        Kind::Caller(class) => caller::in_call(ruby, class, || {
            parse_as(ruby, (init, options), UrlPattern::parse, Compiled::Caller)
        }),
    }
}

/// A function of the crate's that parses an init into a `UrlPattern<R>`:
/// `UrlPattern::<R>::parse`, or `quirks::parse_pattern_as_lib::<R>`.
type Parser<R> = fn(UrlPatternInit, UrlPatternOptions) -> Result<UrlPattern<R>, urlpattern::Error>;

/// `parser` on `input`, an init and its options, answering `[pattern,
/// components]`.
fn parse_as<R: Crossing>(
    ruby: &Ruby,
    input: (UrlPatternInit, UrlPatternOptions),
    parser: Parser<R>,
    compiled: fn(UrlPattern<R>) -> Compiled,
) -> Result<RArray, Error> {
    let (init, options) = input;
    let pattern =
        crate_call(ruby, || parser(init, options))?.map_err(|error| raise(ruby, &error))?;
    let values = collect_array(
        ruby,
        components(&pattern)
            .into_iter()
            .map(|component| component_value(ruby, component)),
    );
    Ok(ary![ruby; compiled(pattern).into_ruby(ruby), values.as_value()])
}

/// `Native.pattern_from(regexp, components)`: a pattern made of eight
/// components, as a Rust caller builds a `UrlPattern` from its public
/// fields, with the regular expression type `regexp` names.
fn pattern_from(ruby: &Ruby, regexp: RString, parts: RArray) -> Result<Value, Error> {
    if parts.len() != 8 {
        return Err(argument_error(ruby, "expected eight components".to_owned()));
    }
    Ok(match kind_named(ruby, regexp)? {
        Kind::Regex => Compiled::Regex(pattern_of(ruby, parts)?),
        Kind::EcmaRegexp => Compiled::EcmaRegexp(pattern_of(ruby, parts)?),
        Kind::Caller(_) => Compiled::Caller(pattern_of(ruby, parts)?),
    }
    .into_ruby(ruby))
}

/// A `UrlPattern<R>` of eight components' Arrays.
fn pattern_of<R: Crossing>(ruby: &Ruby, parts: RArray) -> Result<UrlPattern<R>, Error> {
    let mut index = 0;
    let mut next = || {
        index += 1;
        component_of(ruby, parts.entry::<RArray>(index - 1)?)
    };
    Ok(UrlPattern {
        protocol: next()?,
        username: next()?,
        password: next()?,
        hostname: next()?,
        port: next()?,
        pathname: next()?,
        search: next()?,
        hash: next()?,
    })
}

/// A `UrlPatternMatchInput` from `[variant, value]`: `"Init"` with an
/// init's nine fields, or `"Url"` with a URL's text.
fn match_input_of(ruby: &Ruby, input: RArray) -> Result<UrlPatternMatchInput, Error> {
    let variant: String = input.entry(0)?;
    match variant.as_str() {
        "Init" => Ok(UrlPatternMatchInput::Init(init_of(ruby, input.entry(1)?)?)),
        "Url" => {
            let text: String = input.entry(1)?;
            url::Url::parse(&text)
                .map(UrlPatternMatchInput::Url)
                .map_err(|error| argument_error(ruby, format!("not a URL: {error}")))
        }
        other => Err(argument_error(ruby, format!("unknown input {other}"))),
    }
}

/// `UrlPattern::test` on `pattern`.
fn test_on<R: RegExp>(
    ruby: &Ruby,
    pattern: &UrlPattern<R>,
    input: UrlPatternMatchInput,
) -> Result<bool, Error> {
    crate_call(ruby, || pattern.test(input))?.map_err(|error| raise(ruby, &error))
}

/// `UrlPattern::exec` on `pattern`: `nil`, or an Array of eight
/// `[input, [[name, value], ...]]`, groups in the order of the component's
/// `group_name_list`.
fn exec_on<R: RegExp>(
    ruby: &Ruby,
    pattern: &UrlPattern<R>,
    input: UrlPatternMatchInput,
) -> Result<Value, Error> {
    let result = crate_call(ruby, || pattern.exec(input))?.map_err(|error| raise(ruby, &error))?;
    let Some(result) = result else {
        return Ok(ruby.qnil().as_value());
    };
    let names = components(pattern).map(|component| &component.group_name_list);
    let found: [&UrlPatternComponentResult; 8] = [
        &result.protocol,
        &result.username,
        &result.password,
        &result.hostname,
        &result.port,
        &result.pathname,
        &result.search,
        &result.hash,
    ];
    let values = collect_array(
        ruby,
        found.iter().zip(names).map(|(each, names)| {
            let groups = collect_array(
                ruby,
                // The crate zips the names with the captures, so a name past
                // the last capture has no key in its `groups`.
                names.iter().filter_map(|name| {
                    let value = each.groups.get(name)?.clone();
                    Some(
                        ary![
                            ruby;
                            name.as_str().into_value_with(ruby),
                            value.into_value_with(ruby)
                        ]
                        .as_value(),
                    )
                }),
            );
            ary![ruby; each.input.as_str().into_value_with(ruby), groups.as_value()].as_value()
        }),
    );
    let _: &UrlPatternResult = &result;
    Ok(values.as_value())
}

impl NativePattern {
    /// `UrlPattern::test`.
    fn test(ruby: &Ruby, rb_self: &Self, input: RArray) -> Result<bool, Error> {
        let input = match_input_of(ruby, input)?;
        match &rb_self.compiled {
            Shared::Regex(pattern) => test_on(ruby, pattern, input),
            Shared::EcmaRegexp(pattern) => test_on(ruby, pattern, input),
        }
    }

    /// `UrlPattern::exec`.
    fn exec(ruby: &Ruby, rb_self: &Self, input: RArray) -> Result<Value, Error> {
        let input = match_input_of(ruby, input)?;
        match &rb_self.compiled {
            Shared::Regex(pattern) => exec_on(ruby, pattern, input),
            Shared::EcmaRegexp(pattern) => exec_on(ruby, pattern, input),
        }
    }
}

impl CallerPattern {
    /// `UrlPattern::test`.
    fn test(ruby: &Ruby, rb_self: &Self, input: RArray) -> Result<bool, Error> {
        let input = match_input_of(ruby, input)?;
        let _active = Active::start(&rb_self.active, held_in(&rb_self.pattern));
        test_on(ruby, &rb_self.pattern, input)
    }

    /// `UrlPattern::exec`.
    fn exec(ruby: &Ruby, rb_self: &Self, input: RArray) -> Result<Value, Error> {
        let input = match_input_of(ruby, input)?;
        let _active = Active::start(&rb_self.active, held_in(&rb_self.pattern));
        exec_on(ruby, &rb_self.pattern, input)
    }
}

/// `Native.parse_constructor_string(regexp, pattern, base_url)`:
/// `UrlPatternInit::parse_constructor_string::<R>` for the regular
/// expression type `regexp` names, answering the init's nine fields.
fn parse_constructor_string(
    ruby: &Ruby,
    regexp: Value,
    pattern: RString,
    base_url: Option<String>,
) -> Result<Value, Error> {
    let kind = kind_of(ruby, regexp)?;
    let base_url = base_url
        .map(|text| url::Url::parse(&text))
        .transpose()
        .map_err(|error| argument_error(ruby, format!("base_url is no URL: {error}")))?;
    let pattern = pattern.to_string()?;
    let init = match kind {
        Kind::Regex => crate_call(ruby, || {
            UrlPatternInit::parse_constructor_string::<Regex>(&pattern, base_url)
        }),
        Kind::EcmaRegexp => crate_call(ruby, || {
            UrlPatternInit::parse_constructor_string::<Ecma>(&pattern, base_url)
        }),
        Kind::Caller(class) => caller::in_call(ruby, class, || {
            crate_call(ruby, || {
                UrlPatternInit::parse_constructor_string::<Held>(&pattern, base_url)
            })
        }),
    }?
    .map_err(|error| raise(ruby, &error))?;
    Ok(init_value(ruby, &init))
}

/// The crate's `Debug` text of `UrlPatternOptions`: `Native.
/// url_pattern_options_debug(syntax, ignore_case)`.
fn url_pattern_options_debug(
    ruby: &Ruby,
    syntax: RString,
    ignore_case: bool,
) -> Result<String, Error> {
    let options = options_of(ruby, &syntax.to_string()?, ignore_case)?;
    guarded(ruby, || format!("{options:?}"))
}

/// The crate's `Debug` text of a `UrlPatternInit`, from the Array of its
/// nine fields: `Native.init_debug(init)`.
fn init_debug(ruby: &Ruby, init: RArray) -> Result<String, Error> {
    let init = init_of(ruby, init)?;
    guarded(ruby, || format!("{init:?}"))
}

/// The crate's `Debug` text of a `UrlPatternMatchInput`, from the Array
/// `match_input_of` reads: `Native.match_input_debug(input)`.
fn match_input_debug(ruby: &Ruby, input: RArray) -> Result<String, Error> {
    let input = match_input_of(ruby, input)?;
    guarded(ruby, || format!("{input:?}"))
}

/// A `UrlPatternComponentResult` from `[input, [[name, value], ...]]`, the
/// Array `exec_on` writes for a component.
fn component_result_of(parts: RArray) -> Result<UrlPatternComponentResult, Error> {
    Ok(UrlPatternComponentResult {
        input: parts.entry(0)?,
        groups: parts
            .entry::<Vec<(String, Option<String>)>>(1)?
            .into_iter()
            .collect(),
    })
}

/// The crate's `Debug` text of a `UrlPatternComponentResult`, from the
/// Array `component_result_of` reads: `Native.component_result_debug`.
fn component_result_debug(ruby: &Ruby, result: RArray) -> Result<String, Error> {
    let result = component_result_of(result)?;
    guarded(ruby, || format!("{result:?}"))
}

/// The crate's `Debug` text of a `UrlPatternResult`, from the Arrays of its
/// eight components in the order of the crate's fields:
/// `Native.result_debug`.
fn result_debug(ruby: &Ruby, results: RArray) -> Result<String, Error> {
    let mut index = 0;
    let mut next = || {
        index += 1;
        component_result_of(results.entry::<RArray>(index - 1)?)
    };
    let result = UrlPatternResult {
        protocol: next()?,
        username: next()?,
        password: next()?,
        hostname: next()?,
        port: next()?,
        pathname: next()?,
        search: next()?,
        hash: next()?,
    };
    guarded(ruby, || format!("{result:?}"))
}

/// `Native.debug_string(text)`: the `Debug` text of a Rust `String`, which
/// the crate's derived `Debug` prints for each field of that type.
fn debug_string(text: RString) -> Result<String, Error> {
    Ok(format!("{:?}", text.to_string()?))
}

/// The crate's `Debug` text of a parser `Options`, from the Array
/// `parser_options_of` reads: `Native.parser_options_debug(options)`.
fn parser_options_debug(ruby: &Ruby, options: RArray) -> Result<String, Error> {
    let options = parser_options_of(ruby, options)?;
    guarded(ruby, || format!("{options:?}"))
}

/// The crate's `Debug` text of a `Part`, from the Array `part_value` writes:
/// `Native.part_debug(part)`.
fn part_debug(ruby: &Ruby, parts: RArray) -> Result<String, Error> {
    let part = Part {
        kind: part_type_of(ruby, &parts.entry::<String>(0)?)?,
        value: parts.entry(1)?,
        modifier: part_modifier_of(ruby, &parts.entry::<String>(2)?)?,
        name: parts.entry(3)?,
        prefix: parts.entry(4)?,
        suffix: parts.entry(5)?,
    };
    guarded(ruby, || format!("{part:?}"))
}

/// The crate's `Debug` text of `value`, the crate's own value read from the
/// Arrays it crossed as. A panic raises as `guarded` has it.
fn debugged<T: std::fmt::Debug>(ruby: &Ruby, value: Result<T, Error>) -> Result<String, Error> {
    let value = value?;
    guarded(ruby, || format!("{value:?}"))
}

/// The crate's `Debug` text of a `Component<Regex>`, from the Array
/// `component_value` writes: `Native.component_debug(component)`
/// (`src/component.rs:18`).
fn component_debug(ruby: &Ruby, component: RArray) -> Result<String, Error> {
    debugged(ruby, component_of::<Regex>(ruby, component))
}

/// The crate's `Debug` text of a `UrlPattern<Regex>`, from the Arrays of
/// its eight components that `pattern_from` reads:
/// `Native.pattern_debug(components)` (`src/lib.rs:289`).
fn pattern_debug(ruby: &Ruby, components: RArray) -> Result<String, Error> {
    debugged(ruby, pattern_of::<Regex>(ruby, components))
}

/// The crate's `Debug` text of an `InnerMatcher<Regex>`, from the Array
/// `inner_matcher_value` writes: `Native.inner_matcher_debug(inner)`. The
/// crate derives `Debug` for `InnerMatcher<R>` only where `R: Debug`
/// (`src/matcher.rs:14`), which `regex::Regex` implements.
fn inner_matcher_debug(ruby: &Ruby, inner: RArray) -> Result<String, Error> {
    debugged(ruby, inner_matcher_of::<Regex>(ruby, inner))
}

/// The crate's `Debug` text of a `Matcher<Regex>`, from the Array
/// `matcher_value` writes: `Native.matcher_debug(matcher)`
/// (`src/matcher.rs:4`).
fn matcher_debug(ruby: &Ruby, matcher: RArray) -> Result<String, Error> {
    debugged(ruby, matcher_of::<Regex>(ruby, matcher))
}

/// The name of `R::syntax()`, the `RegexSyntax` constant Ruby looks up.
fn syntax_of<R: RegExp>(ruby: &Ruby) -> Result<&'static str, Error> {
    Ok(match guarded(ruby, R::syntax)? {
        RegexSyntax::Rust => "Rust",
        RegexSyntax::EcmaScript => "EcmaScript",
    })
}

/// `R::matches`, an Array of the captures, each a String or `nil`, or `nil`
/// where the text does not match.
fn matches_of<R: RegExp>(ruby: &Ruby, regexp: &R, text: RString) -> Result<Value, Error> {
    let text = text.to_string()?;
    let found = guarded(ruby, || {
        regexp.matches(&text).map(|captures| {
            captures
                .into_iter()
                .map(|capture| capture.map(str::to_owned))
                .collect::<Vec<_>>()
        })
    })?;
    Ok(found.map_or_else(
        || ruby.qnil().as_value(),
        |captures| {
            collect_array(
                ruby,
                captures
                    .into_iter()
                    .map(|capture| capture.into_value_with(ruby)),
            )
            .as_value()
        },
    ))
}

/// `R::pattern_string`.
fn pattern_string_of<R: RegExp>(ruby: &Ruby, regexp: &R) -> Result<String, Error> {
    guarded(ruby, || regexp.pattern_string().to_owned())
}

/// `Native.ecma_syntax`: the name of `EcmaRegexp::syntax()`.
fn ecma_syntax(ruby: &Ruby) -> Result<&'static str, Error> {
    syntax_of::<Ecma>(ruby)
}

/// `Native.ecma_parse(class, pattern, flags, force_eval)`:
/// `EcmaRegexp::parse`, as a frozen instance of `class`, or `nil` for the
/// crate's `Err(())`. A `class` that is not `Quirks::EcmaRegexp` or a
/// subclass of it raises `TypeError`, since `obj_wrap_as` does not check.
fn ecma_parse(
    ruby: &Ruby,
    class: RClass,
    pattern: RString,
    flags: RString,
    force_eval: bool,
) -> Result<Option<Obj<Ecma>>, Error> {
    let own = <Ecma as TypedData>::class(ruby);
    if !class.is_inherited(own) {
        return Err(Error::new(
            ruby.exception_type_error(),
            format!("wrong argument type {class} (expected a subclass of {own})"),
        ));
    }
    let pattern = pattern.to_string()?;
    let flags = flags.to_string()?;
    let parsed = guarded(ruby, || Ecma::parse(&pattern, &flags, force_eval))?;
    Ok(parsed.ok().map(|regexp| {
        let object = ruby.obj_wrap_as(regexp, class);
        object.freeze();
        object
    }))
}

/// `Native.ecma_matches(regexp, text)`: `EcmaRegexp::matches`.
fn ecma_matches(ruby: &Ruby, regexp: &Ecma, text: RString) -> Result<Value, Error> {
    matches_of(ruby, regexp, text)
}

/// `Native.ecma_pattern_string(regexp)`: `EcmaRegexp::pattern_string`.
fn ecma_pattern_string(ruby: &Ruby, regexp: &Ecma) -> Result<String, Error> {
    pattern_string_of(ruby, regexp)
}

/// The `Regex` a Ruby String stands for, compiled as the crate's `RegExp`
/// impl for `regex::Regex` compiles one; text that does not compile stands
/// for no `Regex`, and raises `ArgumentError` as a component's does.
fn regex_of(ruby: &Ruby, regexp: RString) -> Result<Regex, Error> {
    let text = regexp.to_string()?;
    guarded(ruby, || compiled(ruby, &text))?
}

/// `Native.regex_syntax`: the name of `<Regex as RegExp>::syntax()`.
fn regex_syntax(ruby: &Ruby) -> Result<&'static str, Error> {
    syntax_of::<Regex>(ruby)
}

/// `Native.regex_parse(pattern, flags, force_eval)`:
/// `<Regex as RegExp>::parse`, the pattern of the `Regex` it compiles, or
/// `nil` for the crate's `Err(())`.
fn regex_parse(
    ruby: &Ruby,
    pattern: RString,
    flags: RString,
    force_eval: bool,
) -> Result<Option<String>, Error> {
    let pattern = pattern.to_string()?;
    let flags = flags.to_string()?;
    let parsed = guarded(ruby, || {
        <Regex as RegExp>::parse(&pattern, &flags, force_eval)
    })?;
    Ok(parsed.ok().map(|regexp| regexp.as_str().to_owned()))
}

/// `Native.regex_matches(regexp, text)`: `<Regex as RegExp>::matches` on
/// the `Regex` the String `regexp` stands for.
fn regex_matches(ruby: &Ruby, regexp: RString, text: RString) -> Result<Value, Error> {
    matches_of(ruby, &regex_of(ruby, regexp)?, text)
}

/// `Native.regex_pattern_string(regexp)`: `<Regex as RegExp>::pattern_string`
/// of the `Regex` the String `regexp` stands for.
fn regex_pattern_string(ruby: &Ruby, regexp: RString) -> Result<String, Error> {
    pattern_string_of(ruby, &regex_of(ruby, regexp)?)
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the libraries
    // it calls (doc/extension.rdoc:2207-2266 at Ruby v4.0.10). This crate
    // keeps no Ruby value in a static. A `Native::Pattern` holds a
    // `UrlPattern<regex::Regex>` or a `UrlPattern<Ecma>`, and a
    // `Quirks::EcmaRegexp` an `Arc<EcmaRegexp>`; each is `Send` and `Sync`
    // (asserted where `NativePattern` is declared) and no method changes it,
    // so sharing one frozen is sound. A `Native::CallerPattern` holds the
    // caller's objects, and neither it nor a `Native::Call` is
    // `frozen_shareable`, so Ruby refuses to share either with another
    // Ractor. `rb_ext_ractor_safe`
    // takes a plain flag, called from `Init_` as extension.rdoc:2218-2220
    // asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    let gem = ruby.define_module("Ferro")?.define_module("Urlpattern")?;
    gem.define_module("Quirks")?
        .define_class("EcmaRegexp", ruby.class_object())?
        .undef_default_alloc_func();
    let native = gem.define_module("Native")?;
    native
        .define_class("Pattern", ruby.class_object())?
        .undef_default_alloc_func();
    native
        .define_class("CallerPattern", ruby.class_object())?
        .undef_default_alloc_func();
    native
        .define_class("Call", ruby.class_object())?
        .undef_default_alloc_func();
    native.define_singleton_method(
        "full_wildcard_regexp_value",
        function!(full_wildcard_regexp_value, 0),
    )?;
    native.define_singleton_method("part_modifier_display", function!(part_modifier_display, 1))?;
    native.define_singleton_method("options", function!(options, 1))?;
    native.define_singleton_method("parse_pattern_string", function!(parse_pattern_string, 3))?;
    native.define_singleton_method("escape_regexp_string", function!(escape_regexp_string, 2))?;
    native.define_singleton_method(
        "generate_segment_wildcard_regexp",
        function!(generate_segment_wildcard_regexp, 1),
    )?;
    native.define_singleton_method("matcher_matches", function!(matcher_matches, 3))?;
    native.define_singleton_method("parse", function!(parse, 4))?;
    native.define_singleton_method("pattern_from", function!(pattern_from, 2))?;
    native.define_singleton_method(
        "parse_constructor_string",
        function!(parse_constructor_string, 3),
    )?;
    native.define_singleton_method(
        "url_pattern_options_debug",
        function!(url_pattern_options_debug, 2),
    )?;
    native.define_singleton_method("init_debug", function!(init_debug, 1))?;
    native.define_singleton_method("match_input_debug", function!(match_input_debug, 1))?;
    native.define_singleton_method(
        "component_result_debug",
        function!(component_result_debug, 1),
    )?;
    native.define_singleton_method("result_debug", function!(result_debug, 1))?;
    native.define_singleton_method("parser_options_debug", function!(parser_options_debug, 1))?;
    native.define_singleton_method("part_debug", function!(part_debug, 1))?;
    native.define_singleton_method("component_debug", function!(component_debug, 1))?;
    native.define_singleton_method("pattern_debug", function!(pattern_debug, 1))?;
    native.define_singleton_method("inner_matcher_debug", function!(inner_matcher_debug, 1))?;
    native.define_singleton_method("matcher_debug", function!(matcher_debug, 1))?;
    native.define_singleton_method("debug_string", function!(debug_string, 1))?;
    native.define_singleton_method("ecma_syntax", function!(ecma_syntax, 0))?;
    native.define_singleton_method("ecma_parse", function!(ecma_parse, 4))?;
    native.define_singleton_method("ecma_matches", function!(ecma_matches, 2))?;
    native.define_singleton_method("ecma_pattern_string", function!(ecma_pattern_string, 1))?;
    native.define_singleton_method("regex_syntax", function!(regex_syntax, 0))?;
    native.define_singleton_method("regex_parse", function!(regex_parse, 3))?;
    native.define_singleton_method("regex_matches", function!(regex_matches, 2))?;
    native.define_singleton_method("regex_pattern_string", function!(regex_pattern_string, 1))?;
    quirks::define(native)?;
    std_error::define(native)?;
    let pattern = native.const_get::<_, magnus::RClass>("Pattern")?;
    pattern.define_method("test", method!(NativePattern::test, 1))?;
    pattern.define_method("exec", method!(NativePattern::exec, 1))?;
    let caller_pattern = native.const_get::<_, magnus::RClass>("CallerPattern")?;
    caller_pattern.define_method("test", method!(CallerPattern::test, 1))?;
    caller_pattern.define_method("exec", method!(CallerPattern::exec, 1))?;

    // Resolve magnus's lazy class lookup for the wrapped type now, on the
    // main Ractor (docs/contributors/design/translation.md, "Ractors").
    let _ = <NativePattern as TypedData>::class(ruby);
    let _ = <CallerPattern as TypedData>::class(ruby);
    let _ = <Ecma as TypedData>::class(ruby);
    let _ = <caller::Call as TypedData>::class(ruby);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{
        capture, delimiter_refusal, non_ascii_refusal, panicked, part_modifier_name,
        part_type_name, Panic, ParserOptions, NOT_ASCII,
    };
    use urlpattern::parser::{PartModifier, PartType};

    #[test]
    fn unquote_reads_back_each_escape_that_str_debug_writes() {
        for text in [
            "plain",
            "a\nb\rc\td\0e",
            "it's \"quoted\" \\ back",
            "\\n is a backslash and an n",
            "e\u{301}",
            "\u{7f}\u{200b}\u{10ffff}",
            "",
        ] {
            assert_eq!(super::unquote(&format!("{text:?}")), text);
        }
    }

    #[test]
    fn unquote_keeps_a_lone_trailing_backslash() {
        assert_eq!(super::unquote("a\\"), "a\\");
    }

    #[test]
    fn capture_passes_values_through() {
        assert_eq!(capture(|| 7), Ok(7));
    }

    #[test]
    fn capture_catches_a_panic_with_its_message() {
        assert_eq!(
            capture::<()>(|| panic!("the {} panicked", "crate")),
            Err(Panic("the crate panicked".to_owned()))
        );
    }

    #[test]
    fn capture_words_a_payload_that_is_not_text_as_rusts_hook_does() {
        assert_eq!(
            capture::<()>(|| std::panic::panic_any(7_u8)),
            Err(Panic("Box<dyn Any>".to_owned()))
        );
    }

    #[test]
    fn a_panic_raises_the_base_error_worded_for_the_crate() {
        assert_eq!(
            panicked(&Panic("boom".to_owned())),
            "urlpattern panicked: boom"
        );
    }

    /// The crate's error for an init it refuses.
    fn refused(init: urlpattern::UrlPatternInit) -> urlpattern::Error {
        super::UrlPattern::<super::Regex>::parse(init, super::UrlPatternOptions::default())
            .expect_err("the crate should refuse the pattern")
    }

    /// The crate's error for a pathname it refuses.
    fn refused_pathname(pathname: &str) -> urlpattern::Error {
        refused(urlpattern::UrlPatternInit {
            pathname: Some(pathname.to_owned()),
            ..Default::default()
        })
    }

    /// The text of the crate's error for a pathname it refuses.
    fn refusal(pathname: &str) -> String {
        refused_pathname(pathname).to_string()
    }

    // The `Display` texts that `lib/ferro/urlpattern/error.rb` copies, so
    // that a crate release that rewords one fails here.
    #[test]
    fn the_display_texts_the_ruby_side_copies_are_the_crates() {
        assert_eq!(
            refusal("/:"),
            "tokenizer error: invalid name; must be at least length 1 (at char 1)"
        );
        assert_eq!(
            refusal("/\\"),
            "tokenizer error: incomplete escape code (at char 1)"
        );
        assert_eq!(
            refusal("/(?:a)"),
            "tokenizer error: invalid regex: must not start with ?, and may only contain ascii (at char 1)"
        );
        assert_eq!(
            refusal("/:a/:a"),
            "parser error: pattern contains duplicate name a"
        );
        assert_eq!(
            refusal("/{"),
            "parser error: expected token Close, found '' of type End"
        );
        assert_eq!(refusal("/(\\1)"), "regexp error");
        assert_eq!(
            urlpattern::Error::BaseUrlRequired.to_string(),
            "a relative input without a base URL is not valid"
        );
        assert_eq!(
            urlpattern::Error::BaseUrlWithInit.to_string(),
            "specifying both an init object, and a separate base URL is not valid"
        );
    }

    // The `Debug` texts that `lib/ferro/urlpattern/error.rb` writes the
    // layout of, with Rust's quoting of each String, so that a crate
    // release that changes one fails here.
    #[test]
    fn the_debug_texts_the_ruby_side_writes_are_the_crates() {
        assert_eq!(
            format!("{:?}", refused_pathname("/:")),
            "Tokenizer(InvalidName, 1)"
        );
        assert_eq!(
            format!("{:?}", refused_pathname("/\\")),
            "Tokenizer(IncompleteEscapeCode, 1)"
        );
        assert_eq!(
            format!("{:?}", refused_pathname("/(?:a)")),
            "Tokenizer(InvalidRegex(\"must not start with ?, and may only contain ascii\"), 1)"
        );
        assert_eq!(
            format!("{:?}", refused_pathname("/:a/:a")),
            "Parser(DuplicateName(\"a\"))"
        );
        assert_eq!(
            format!("{:?}", refused_pathname("/{")),
            "Parser(ExpectedToken(Close, End, \"\"))"
        );
        assert_eq!(format!("{:?}", refused_pathname("/(\\1)")), "RegExp(())");
        assert_eq!(
            format!(
                "{:?}",
                refused(urlpattern::UrlPatternInit {
                    hostname: Some("a b".to_owned()),
                    ..Default::default()
                })
            ),
            "Url(InvalidDomainCharacter)"
        );
        assert_eq!(
            format!("{:?}", urlpattern::Error::BaseUrlRequired),
            "BaseUrlRequired"
        );
        assert_eq!(
            format!("{:?}", urlpattern::Error::BaseUrlWithInit),
            "BaseUrlWithInit"
        );
        assert_eq!(format!("{:?}", "a\"b#{"), "\"a\\\"b#{\"");
    }

    /// Texts on both sides of what `char::is_ascii` decides.
    const TEXTS: [&str; 7] = ["", "a", "/", "\0", "\u{7f}", "\u{80}", "\u{e9}"];

    // `Options::escape_regexp_string` asserts that its input is ASCII
    // (src/parser.rs:77), and the gem refuses text for which that fails,
    // with the assertion's own message.
    #[test]
    fn escape_regexp_string_panics_on_exactly_the_text_the_gem_refuses() {
        for text in TEXTS.into_iter().chain(["a\u{1f642}", "\u{65e5}\u{672c}"]) {
            let escaped = capture(|| ParserOptions::default().escape_regexp_string(text));
            match non_ascii_refusal(text) {
                Some(refusal) => {
                    assert_eq!(refusal, NOT_ASCII);
                    assert_eq!(escaped, Err(Panic(NOT_ASCII.to_owned())), "{text:?}");
                }
                None => assert!(escaped.is_ok(), "{text:?}"),
            }
        }
    }

    // `Options::generate_segment_wildcard_regexp` escapes the delimiter
    // (src/parser.rs:108-122), so a delimiter that is not ASCII reaches
    // the same assertion.
    #[test]
    fn generate_segment_wildcard_regexp_panics_on_exactly_the_delimiter_the_gem_refuses() {
        for delimiter in TEXTS.into_iter().filter_map(|text| text.chars().next()) {
            let options = ParserOptions {
                delimiter_code_point: Some(delimiter),
                ..ParserOptions::default()
            };
            let generated = capture(|| options.generate_segment_wildcard_regexp());
            match delimiter_refusal(&options) {
                Some(refusal) => {
                    assert_eq!(generated, Err(Panic(refusal.to_owned())), "{delimiter:?}");
                }
                None => assert!(generated.is_ok(), "{delimiter:?}"),
            }
        }
        assert_eq!(delimiter_refusal(&ParserOptions::default()), None);
    }

    // The Ruby side names the variants of the two enums as the crate's
    // `Debug` text does, which `Part`'s values cross as.
    #[test]
    fn the_variant_names_are_the_crates_debug_text() {
        for kind in [
            PartType::FixedText,
            PartType::Regexp,
            PartType::SegmentWildcard,
            PartType::FullWildcard,
        ] {
            assert_eq!(part_type_name(&kind), format!("{kind:?}"));
        }
        for modifier in [
            PartModifier::None,
            PartModifier::Optional,
            PartModifier::ZeroOrMore,
            PartModifier::OneOrMore,
        ] {
            assert_eq!(part_modifier_name(&modifier), format!("{modifier:?}"));
        }
    }

    // `RegexSyntax#debug` answers the variant's name, which the crate's
    // `Debug` text is.
    #[test]
    fn the_regex_syntax_names_are_the_crates_debug_text() {
        assert_eq!(format!("{:?}", urlpattern::RegexSyntax::Rust), "Rust");
        assert_eq!(
            format!("{:?}", urlpattern::RegexSyntax::EcmaScript),
            "EcmaScript"
        );
    }

    // `parse_pattern_string` builds its segment wildcard from the
    // delimiter (src/parser.rs:385), so a delimiter that is not ASCII
    // reaches the assertion there too.
    #[test]
    fn parse_pattern_string_panics_on_the_delimiter_the_gem_refuses() {
        let options = ParserOptions {
            delimiter_code_point: Some('\u{e9}'),
            ..ParserOptions::default()
        };
        let parsed = capture(|| {
            urlpattern::parser::parse_pattern_string("/a", &options, |text| Ok(text.to_owned()))
        });

        assert_eq!(parsed.map(|_| ()), Err(Panic(NOT_ASCII.to_owned())));
        assert_eq!(delimiter_refusal(&options), Some(NOT_ASCII));
    }
}
