// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `Ferro::Arboard::Clipboard`, and arboard's calls on it, each given its
//! settings (`gems/arboard/docs/contributors/design.md`, "The
//! crates").
//!
//! Each call refuses what arboard would panic on, waits for its turn, runs
//! arboard with the GVL released, and raises an error or a panic as a Ruby
//! exception. ferro-arboard's extension reaches the clipboard through these
//! functions alone, so the gem's tests are tests of them.

use std::path::PathBuf;
use std::sync::Arc;

use ferro_arboard_core::failure::{capture, Failure};
use ferro_arboard_core::gvl::Unblock;
use ferro_arboard_core::images::arboard_can_draw;
use ferro_arboard_core::lock::{Gate, Lock};
use ferro_arboard_core::settings::{self, ClearSettings, GetSettings, SetSettings, BLOCKS_ON_NEW};
use magnus::{Error, Ruby};

use crate::error::{raised, settle};
use crate::gvl;
#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
use crate::wait_thread;

/// The Ruby `Ferro::Arboard::Clipboard`: one arboard clipboard.
///
/// arboard's methods take `&mut self`, and a Ruby object may be reached from
/// several threads, so the clipboard sits behind a lock, one whose wait Ruby
/// can interrupt (`lock.rs`), in an `Arc`, so that a write that waits can
/// hold a turn on a thread of its own after the Ruby call ends
/// (`wait_thread.rs`). `arboard::Clipboard` is `Send` and `Sync`
/// (arboard `src/lib.rs:510-516`), so a frozen instance may be shared between
/// Ractors. On macOS and Windows every clipboard's lock takes its turns from
/// one gate (`SYSTEM_GATE`), since arboard's calls crash the process when two reach
/// the system's clipboard at once.
///
/// Ruby frees it during a GC sweep, holding the GVL. On X11, dropping the
/// last one hands the contents to the clipboard manager, waiting up to
/// 100 ms (arboard `src/platform/linux/x11.rs:790`), and joins the server
/// thread (`x11.rs:1105-1135`), so on Linux arboard's clipboard drops on a
/// thread of its own (`settings::Owned`, `background_drop.rs`).
///
/// The type is this library's, so that a process has one type record for it,
/// and every Ferro gem's extension takes the clipboards another makes
/// (`docs/contributors/adr/010.md`). Another gem's function takes one as a
/// `&Clipboard`, and hands Ruby one by returning it.
#[magnus::wrap(
    class = "Ferro::Arboard::Clipboard",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct Clipboard(Arc<Lock<settings::Owned>>);

/// arboard's `Clipboard` is `Send` and `Sync`, which arboard asserts only in
/// a test of its own (`src/lib.rs:510-516`). A frozen `Clipboard` crosses to
/// other Ractors on it, and on Linux a write that waits moves the
/// clipboard's turn to a thread of its own (`wait_thread.rs`). Compiling fails if a release of
/// arboard takes either away.
const _: () = {
    const fn shared<T: Send + Sync>() {}
    shared::<arboard::Clipboard>();
};

/// What Ruby calls to wake a thread opening a clipboard without the GVL:
/// nothing, since arboard's constructor cannot be cut short. An interrupt
/// takes effect once it returns.
struct Unstoppable;

impl Unblock for Unstoppable {
    fn unblock(&self) {}
}

/// The gate a clipboard's lock shares with every other, if any.
///
/// On macOS and Windows, two threads that each call arboard through a
/// clipboard of their own crash the process, though arboard asserts its
/// `Clipboard` is `Sync` (`gems/arboard/docs/contributors/design.md`, "The
/// system's lock"). So there every lock takes its turns from one gate in
/// the process, and one call at a time reaches the system's clipboard.
/// Elsewhere a clipboard's turns are its own, and calls on two clipboards
/// run at once: threads that each called through a clipboard of their own
/// ran clean under X11 and Wayland, and a gate there would let one write
/// that waits stall every other clipboard in the process for as long as it
/// serves the selection.
///
/// `Clipboard::new` and dropping a clipboard do not take a turn. Threads
/// that made and dropped their clipboards outside a shared mutex, while
/// others called, ran clean, and on Windows arboard's clipboard holds nothing
/// (`src/platform/windows.rs:535-537`). `Clipboard.new` keeps the GVL on
/// macOS and Windows, so a wait for a turn there would stall every Ruby
/// thread.
#[cfg(any(target_os = "macos", windows))]
const SYSTEM_GATE: Option<&Gate> = {
    static SYSTEM: Gate = Gate::new();
    Some(&SYSTEM)
};

/// See `SYSTEM_GATE` above: elsewhere no gate is shared.
#[cfg(not(any(target_os = "macos", windows)))]
const SYSTEM_GATE: Option<&Gate> = None;

/// Refuses the shape of an image that this system's arboard would panic on
/// (`images::arboard_can_draw`).
///
/// [`Clipboard::set_image`] refuses it too. A caller that still has to copy
/// the image's `len` bytes asks here first, before it copies them.
///
/// # Errors
///
/// `Ferro::Arboard::Error::ConversionFailure`.
pub fn refuse_shape(ruby: &Ruby, len: usize, width: usize, height: usize) -> Result<(), Error> {
    if arboard_can_draw(len, width, height) {
        return Ok(());
    }
    Err(raised(
        ruby,
        &Failure::Arboard(arboard::Error::ConversionFailure),
    ))
}

impl Clipboard {
    /// Opens the system's clipboard: arboard's `Clipboard::new`
    /// (`src/lib.rs:75-83`), with the GVL released where opening can wait
    /// (`BLOCKS_ON_NEW`).
    ///
    /// # Errors
    ///
    /// The `Ferro::Arboard::Error` for arboard's error or panic, and the
    /// exception an interrupt raised.
    pub fn new(ruby: &Ruby) -> Result<Self, Error> {
        let outcome = if BLOCKS_ON_NEW {
            gvl::without_gvl(
                ruby,
                &Unstoppable,
                || Some(()),
                |()| capture(arboard::Clipboard::new),
            )?
        } else {
            Ok(capture(arboard::Clipboard::new))
        };
        settle(ruby, outcome)
            .map(|clipboard| Self(Arc::new(Lock::new(settings::own(clipboard), SYSTEM_GATE))))
    }

    /// Runs `operation` on the clipboard, under its lock and `capture`,
    /// with the GVL released (`gvl::without_gvl`).
    ///
    /// Every read, write, and clear can block: a read waits for the program
    /// that owns the clipboard, and a write that waits serves it until
    /// another program takes it. On X11 every write and clear sends the X
    /// server a request and flushes the connection (arboard
    /// `src/platform/linux/x11.rs:233-241`, `:258-268`), on Windows each
    /// opens the clipboard, retrying five times five milliseconds apart
    /// (`src/platform/windows.rs:536-561`), and on macOS each goes through
    /// the pasteboard server, a process of its own. The call takes the lock
    /// only once the GVL is released, so a thread waiting for it never holds up the rest of Ruby,
    /// and the wait ends early for `Thread#raise`, `Thread#kill`, or a
    /// signal, through the lock's `Waiter`.
    ///
    /// The panic is caught inside the lock, so it never poisons it. A lock
    /// poisoned anyway is still used: arboard's clipboard holds no
    /// invariant a panic could break. `operation` sees only Rust values;
    /// callers convert Ruby arguments before and results after, once the
    /// lock is released.
    fn with<T>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&mut arboard::Clipboard) -> Result<T, arboard::Error>,
    ) -> Result<T, Error> {
        // Another gem may hold the clipboard's Ruby object nowhere that Ruby's
        // collector looks, and Ruby collects while the GVL is released, so the
        // call keeps what it works on.
        let clipboard = Arc::clone(&self.0);
        let waiter = clipboard.waiter();
        let outcome = gvl::without_gvl(
            ruby,
            &waiter,
            || waiter.lock(),
            |mut clipboard| capture(|| operation(&mut clipboard)),
        )?;
        settle(ruby, outcome)
    }

    /// Runs the `Set` that `settings` tell, completed by `finish`, as `with`
    /// runs any call, unless it waits: a write with `wait`, `wait_until`, or
    /// `wait_once` runs on a thread of its own, so an interrupt or the
    /// process's exit ends the Ruby call while arboard serves the clipboard
    /// (`wait_thread.rs`).
    #[cfg(all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    ))]
    fn write(
        &self,
        ruby: &Ruby,
        settings: SetSettings,
        finish: impl FnOnce(arboard::Set<'_>) -> Result<(), arboard::Error> + Send + 'static,
    ) -> Result<(), Error> {
        if !settings.waits() {
            return self.with(ruby, |clipboard| finish(settings.set(clipboard)));
        }
        // As in `with`, the call keeps what it works on.
        let held = Arc::clone(&self.0);
        let outcome = wait_thread::run(ruby, &held.waiter(), move |clipboard| {
            capture(|| finish(settings.set(clipboard)))
        })?;
        settle(ruby, outcome)
    }

    /// Runs the `Set` that `settings` tell, completed by `finish`, as `with`
    /// runs any call: no write waits here.
    #[cfg(not(all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    )))]
    fn write(
        &self,
        ruby: &Ruby,
        settings: SetSettings,
        finish: impl FnOnce(arboard::Set<'_>) -> Result<(), arboard::Error> + Send + 'static,
    ) -> Result<(), Error> {
        self.with(ruby, |clipboard| finish(settings.set(clipboard)))
    }

    /// Reads the text: arboard's `Get::text` (`src/lib.rs:188-191`).
    ///
    /// # Errors
    ///
    /// The `Ferro::Arboard::Error` for arboard's error or panic, and the
    /// exception an interrupt raised.
    pub fn get_text(&self, ruby: &Ruby, settings: GetSettings) -> Result<String, Error> {
        self.with(ruby, |clipboard| settings.get(clipboard).text())
    }

    /// Reads the HTML: arboard's `Get::html` (`src/lib.rs:204-207`).
    ///
    /// # Errors
    ///
    /// As [`Clipboard::get_text`].
    pub fn get_html(&self, ruby: &Ruby, settings: GetSettings) -> Result<String, Error> {
        self.with(ruby, |clipboard| settings.get(clipboard).html())
    }

    /// Reads the image: arboard's `Get::image` (`src/lib.rs:193-202`).
    ///
    /// # Errors
    ///
    /// As [`Clipboard::get_text`].
    pub fn get_image(
        &self,
        ruby: &Ruby,
        settings: GetSettings,
    ) -> Result<arboard::ImageData<'static>, Error> {
        self.with(ruby, |clipboard| settings.get(clipboard).image())
    }

    /// Reads the list of files: arboard's `Get::file_list`
    /// (`src/lib.rs:209-212`).
    ///
    /// # Errors
    ///
    /// As [`Clipboard::get_text`].
    pub fn get_file_list(&self, ruby: &Ruby, settings: GetSettings) -> Result<Vec<PathBuf>, Error> {
        self.with(ruby, |clipboard| settings.get(clipboard).file_list())
    }

    /// Clears the clipboard: arboard's `Clear::default` (`src/lib.rs:272-277`),
    /// or on Linux its `clipboard` with the selection `settings` has
    /// (`src/platform/linux/mod.rs:432-459`).
    ///
    /// # Errors
    ///
    /// As [`Clipboard::get_text`].
    pub fn clear(&self, ruby: &Ruby, settings: ClearSettings) -> Result<(), Error> {
        self.with(ruby, |clipboard| settings.clear(clipboard))
    }

    /// Writes `text`: arboard's `Set::text` (`src/lib.rs:227-232`).
    ///
    /// # Errors
    ///
    /// As [`Clipboard::get_text`]. An interrupt that ends a write that waits
    /// leaves the contents on the clipboard, which arboard goes on serving.
    pub fn set_text(&self, ruby: &Ruby, settings: SetSettings, text: String) -> Result<(), Error> {
        self.write(ruby, settings, move |set| set.text(text))
    }

    /// Writes `html`, with `alt_text` for a program that takes text alone:
    /// arboard's `Set::html` (`src/lib.rs:234-246`).
    ///
    /// # Errors
    ///
    /// As [`Clipboard::set_text`].
    pub fn set_html(
        &self,
        ruby: &Ruby,
        settings: SetSettings,
        html: String,
        alt_text: Option<String>,
    ) -> Result<(), Error> {
        self.write(ruby, settings, move |set| set.html(html, alt_text))
    }

    /// Writes `image`: arboard's `Set::image` (`src/lib.rs:248-258`), after
    /// refusing a shape this system's arboard would panic on
    /// ([`refuse_shape`]).
    ///
    /// # Errors
    ///
    /// As [`Clipboard::set_text`], and `ConversionFailure` for such a shape.
    pub fn set_image(
        &self,
        ruby: &Ruby,
        settings: SetSettings,
        image: arboard::ImageData<'static>,
    ) -> Result<(), Error> {
        refuse_shape(ruby, image.bytes.len(), image.width, image.height)?;
        self.write(ruby, settings, move |set| set.image(image))
    }

    /// Writes the list of files `paths`: arboard's `Set::file_list`
    /// (`src/lib.rs:260-263`).
    ///
    /// # Errors
    ///
    /// As [`Clipboard::set_text`].
    pub fn set_file_list(
        &self,
        ruby: &Ruby,
        settings: SetSettings,
        paths: Vec<PathBuf>,
    ) -> Result<(), Error> {
        self.write(ruby, settings, move |set| set.file_list(&paths))
    }
}
