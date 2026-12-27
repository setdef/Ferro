// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! A caller's own class as urlpattern's `R`.
//!
//! `RegExp` is implemented by calling the Ruby methods of the trait under
//! their names
//! (`docs/contributors/design/translation.md`, the row for a trait the
//! crate defines for a caller to implement).
//!
//! `RegExp::syntax` and `RegExp::parse` take no receiver
//! (urlpattern 0.6.0 `src/regexp.rs:3-9`), so the class they call is found
//! in a `Native::Call` that `in_call` keeps in the fiber's local storage for
//! the length of a crate call. Ruby keeps that storage for each fiber
//! (`rb_thread_local_aref` reads `th->ec->local_storage`, thread.c:4065-4087
//! at Ruby d15bd43be5), so a fiber that a caller's method switches to cannot
//! see another fiber's class, as a Rust `thread_local` would let it.
//!
//! A caller's method that raises, `throw`s, or is killed has its magnus
//! `Error` kept in `FAILURE` and leaves the crate by unwinding with a
//! `Raised` payload, which `crate_call` catches. No Ruby code runs between
//! the two, so no other fiber or thread can reach `FAILURE` meanwhile, and
//! the `Error` is handed back to magnus, which raises it, or jumps with its
//! tag, once the crate's frames are gone: no `longjmp` crosses Rust.

use std::cell::{Cell, RefCell};
use std::panic;

use ferro_magnus_dylib::magnus;
use magnus::{
    gc::Marker, prelude::*, typed_data::Obj, value::Opaque, DataTypeFunctions, Error, RArray, Ruby,
    TypedData, Value,
};
use urlpattern::regexp::RegExp;
use urlpattern::RegexSyntax;

/// The fiber-local key of the current `Native::Call`.
const CALL_KEY: &str = "__ferro_urlpattern_call";

thread_local! {
    /// The `Error` a caller's method raised, from the moment a callback
    /// leaves the crate to the moment `crate_call` takes it.
    static FAILURE: RefCell<Option<Error>> = const { RefCell::new(None) };
}

/// The payload a callback unwinds the crate with once its Ruby method has
/// raised, so that `crate_call` knows to take `FAILURE`.
pub struct Raised;

/// The `Error` a callback left in `FAILURE`.
#[must_use]
pub fn failure() -> Option<Error> {
    FAILURE.with(|slot| slot.borrow_mut().take())
}

/// Leaves the crate with `error`, which `crate_call` raises.
fn leave(error: Error) -> ! {
    FAILURE.with(|slot| *slot.borrow_mut() = Some(error));
    panic::resume_unwind(Box::new(Raised))
}

/// What a callback's Ruby call answered, or a departure from the crate with
/// what it raised.
fn answered<T>(result: Result<T, Error>) -> T {
    result.unwrap_or_else(|error| leave(error))
}

/// The Ruby VM of the thread the crate calls back on, which holds the GVL
/// for the whole crate call.
fn ruby() -> Ruby {
    match Ruby::get() {
        Ok(ruby) => ruby,
        Err(error) => panic!("urlpattern called back off a Ruby thread: {error}"),
    }
}

/// One crate call with a caller's class: the class, and every object its
/// `parse` made, so that the collector finds each until a pattern holds it,
/// wherever the crate keeps it meanwhile.
#[derive(TypedData)]
#[magnus(
    class = "Ferro::Urlpattern::Native::Call",
    free_immediately,
    size,
    mark
)]
pub struct Call {
    class: Opaque<Value>,
    made: Opaque<RArray>,
}

impl DataTypeFunctions for Call {
    fn mark(&self, marker: &Marker) {
        marker.mark(self.class);
        marker.mark(self.made);
    }
}

/// Runs `operation`, a crate call, with `class` as the caller's class for
/// `RegExp::syntax` and `RegExp::parse`. A call inside one of the class's
/// methods gets its own, and this one's comes back after it.
///
/// # Errors
///
/// What `operation` answers, or what keeping the call in the fiber's local
/// storage raised.
pub fn in_call<T>(
    ruby: &Ruby,
    class: Value,
    operation: impl FnOnce() -> Result<T, Error>,
) -> Result<T, Error> {
    let call = ruby.obj_wrap(Call {
        class: class.into(),
        made: ruby.ary_new().into(),
    });
    let thread = ruby.thread_current();
    let previous: Value = thread.local_aref(CALL_KEY)?;
    thread.local_aset(CALL_KEY, call)?;
    let outcome = operation();
    // `nil` deletes the key (thread.c, `threadptr_local_aset`).
    thread.local_aset(CALL_KEY, previous)?;
    // The call stays on this frame's stack, where the collector finds it,
    // until the crate is done with what it made.
    std::hint::black_box(call);
    outcome
}

/// The current fiber's `Call`.
fn current(ruby: &Ruby) -> Obj<Call> {
    let thread = ruby.thread_current();
    answered(thread.local_aref::<_, Obj<Call>>(CALL_KEY))
}

/// The gem's `Ferro::Urlpattern::Error`.
fn gem_error(ruby: &Ruby) -> Result<magnus::ExceptionClass, Error> {
    let ferro: magnus::RModule = ruby.class_object().const_get("Ferro")?;
    let gem: magnus::RModule = ferro.const_get("Urlpattern")?;
    gem.const_get("Error")
}

/// The `RegexSyntax` a Ruby `RegexSyntax` value stands for.
fn syntax_of(ruby: &Ruby, value: Value) -> Result<RegexSyntax, Error> {
    let ferro: magnus::RModule = ruby.class_object().const_get("Ferro")?;
    let gem: magnus::RModule = ferro.const_get("Urlpattern")?;
    let class: magnus::RClass = gem.const_get("RegexSyntax")?;
    for (name, syntax) in [
        ("Rust", RegexSyntax::Rust),
        ("EcmaScript", RegexSyntax::EcmaScript),
    ] {
        let constant: Value = class.const_get(name)?;
        if constant.equal(value)? {
            return Ok(syntax);
        }
    }
    Err(Error::new(
        ruby.exception_type_error(),
        format!("wrong argument type {} (expected {class})", value.class()),
    ))
}

/// A caller's regular expression: the object its class's `parse` answered,
/// and the copies of text it has lent the crate.
pub struct Held {
    object: Opaque<Value>,
    lent: RefCell<Vec<Box<str>>>,
}

impl Held {
    /// `object`, a regular expression of a caller's class.
    #[must_use]
    pub fn new(object: Value) -> Self {
        Self {
            object: object.into(),
            lent: RefCell::default(),
        }
    }

    /// The caller's object.
    pub fn object(&self, ruby: &Ruby) -> Value {
        ruby.get_inner(self.object)
    }

    /// Marks the caller's object, pinned, so that compaction never moves
    /// what a pattern holds (magnus `Marker::mark` is `rb_gc_mark`).
    pub fn mark(&self, marker: &Marker) {
        marker.mark(self.object);
    }

    /// Drops the copies lent to crate calls that have all ended.
    pub fn forget_lent(&self) {
        self.lent.borrow_mut().clear();
    }

    /// `text`, lent to the crate as a `&'a str` for the length of its call.
    fn lend<'a>(&self, text: String) -> &'a str {
        let copy = text.into_boxed_str();
        let lent: *const str = &raw const *copy;
        self.lent.borrow_mut().push(copy);
        // SAFETY: `RegExp::matches` and `RegExp::pattern_string` answer
        // borrows (urlpattern 0.6.0 `src/regexp.rs:18-20`), and a Ruby method
        // answers a new String, so the crate borrows a copy that `self` owns.
        // The copy's buffer stays where it is when `lent` grows, as a
        // `Box<str>` never moves its contents, and nothing removes it but
        // `forget_lent`, which `Active` calls only once no crate call on the
        // pattern is running, or the drop of `self`. The crate keeps no such
        // borrow past its call, nor past `self`: it copies each capture
        // (`create_match_result`, `src/component.rs:79-91`), tests one only
        // with `is_some` (`src/component.rs:67-76`), and copies a pattern
        // string (`src/quirks.rs:106-117`, `:156-176`). The test
        // `test_a_capture_need_not_be_part_of_the_text` fails without it.
        #[allow(unsafe_code)]
        unsafe {
            &*lent
        }
    }
}

impl RegExp for Held {
    fn syntax() -> RegexSyntax {
        let ruby = ruby();
        let call = current(&ruby);
        let class = ruby.get_inner(call.class);
        let value: Value = answered(class.funcall("syntax", ()));
        answered(syntax_of(&ruby, value))
    }

    fn parse(pattern: &str, flags: &str, force_eval: bool) -> Result<Self, ()> {
        let ruby = ruby();
        let call = current(&ruby);
        let class = ruby.get_inner(call.class);
        match class.funcall::<_, _, Value>("parse", (pattern, flags, force_eval)) {
            Ok(object) => {
                answered(ruby.get_inner(call.made).push(object));
                Ok(Self::new(object))
            }
            Err(error) if error.is_kind_of(answered(gem_error(&ruby))) => Err(()),
            Err(error) => leave(error),
        }
    }

    fn matches<'a>(&self, text: &'a str) -> Option<Vec<Option<&'a str>>> {
        let ruby = ruby();
        let found: Option<Vec<Option<String>>> =
            answered(self.object(&ruby).funcall("matches", (text,)));
        found.map(|captures| {
            captures
                .into_iter()
                .map(|capture| capture.map(|capture| self.lend(capture)))
                .collect()
        })
    }

    fn pattern_string(&self) -> &str {
        let ruby = ruby();
        let text: String = answered(self.object(&ruby).funcall("pattern_string", ()));
        self.lend(text)
    }
}

/// Counts the crate calls running on one pattern, and drops what its
/// caller's regular expressions lent once none is.
pub struct Active<'a> {
    count: &'a Cell<usize>,
    held: Vec<&'a Held>,
}

impl<'a> Active<'a> {
    /// A crate call starting on the pattern whose count is `count` and whose
    /// caller's regular expressions are `held`.
    pub fn start(count: &'a Cell<usize>, held: Vec<&'a Held>) -> Self {
        count.set(count.get() + 1);
        Self { count, held }
    }
}

impl Drop for Active<'_> {
    fn drop(&mut self) {
        let left = self.count.get() - 1;
        self.count.set(left);
        if left == 0 {
            for held in &self.held {
                held.forget_lent();
            }
        }
    }
}
