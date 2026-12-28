// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! Where usage-lib's Markdown and man page renderers live while a Ruby object
//! holds them. Each takes a spec by value and keeps it private.

use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Mutex, MutexGuard, PoisonError};

#[cfg(feature = "manpage")]
use usage::docs::manpage::ManpageRenderer;
#[cfg(feature = "markdown")]
use usage::docs::markdown::MarkdownRenderer;

use crate::stack;

/// A renderer of usage-lib's, with a value to put in its place: one of an
/// empty spec, which usage can make.
pub trait Renderer: Send + 'static {
    /// A renderer of an empty spec.
    fn empty() -> Self;
}

#[cfg(feature = "markdown")]
impl Renderer for MarkdownRenderer {
    fn empty() -> Self {
        Self::new(usage::Spec::default())
    }
}

#[cfg(feature = "manpage")]
impl Renderer for ManpageRenderer {
    fn empty() -> Self {
        Self::new(usage::Spec::default())
    }
}

/// A renderer and the levels its spec nests.
pub struct Rendering<R: Renderer>(Mutex<R>, AtomicUsize);

/// What Ruby allocates for `dup`, `clone`, and another Ractor's copy, and
/// `initialize_copy` then replaces, so no object ever holds none.
impl<R: Renderer> Default for Rendering<R> {
    fn default() -> Self {
        Self::new(R::empty(), 0)
    }
}

impl<R: Renderer> Drop for Rendering<R> {
    /// The renderer keeps its spec private, so it cannot be taken apart as
    /// a spec is: one over a deep spec drops on a thread of its own
    /// (`stack::discard`).
    fn drop(&mut self) {
        let levels = *self.1.get_mut();
        if levels > stack::SHALLOW {
            let renderer = self.0.get_mut().unwrap_or_else(PoisonError::into_inner);
            stack::discard(levels, std::mem::replace(renderer, R::empty()));
        }
    }
}

impl<R: Renderer> Rendering<R> {
    /// `renderer`, whose spec nests `levels` levels.
    pub const fn new(renderer: R, levels: usize) -> Self {
        Self(Mutex::new(renderer), AtomicUsize::new(levels))
    }

    /// The levels the renderer's spec nests.
    pub fn levels(&self) -> usize {
        self.1.load(Ordering::Relaxed)
    }

    /// The renderer as it is now. No code panics while holding the lock
    /// that could leave a renderer half changed, so a poisoned lock holds a
    /// whole renderer.
    pub fn lock(&self) -> MutexGuard<'_, R> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Replaces the renderer with `renderer`, whose spec nests `levels`
    /// levels.
    pub fn replace(&self, renderer: R, levels: usize) {
        *self.lock() = renderer;
        self.1.store(levels, Ordering::Relaxed);
    }
}

#[cfg(test)]
mod tests {
    use std::thread;
    use std::time::Duration;

    use super::{Renderer, Rendering};
    use crate::stack::{self, nested_command};

    /// A renderer over a spec 20,000 levels deep drops on a thread of its
    /// own, since a thread with a 512 KiB stack could not take the spec
    /// apart, and usage-lib's `Drop` recurses once for each level.
    fn drops_on_a_thread_of_its_own<R: Renderer>(of: fn(usage::Spec) -> R) {
        let mut spec = usage::Spec::default();
        spec.cmd = nested_command(20_000);
        // Built on a stack that holds it, since a renderer may recurse.
        let rendering = stack::deep(move || Rendering::new(of(spec), 20_000)).unwrap();
        let dropped = thread::Builder::new()
            .stack_size(512 << 10)
            .spawn(move || drop(rendering))
            .unwrap()
            .join();
        assert!(dropped.is_ok());
        // The thread that frees the spec is detached: leave it time to
        // finish, so that a failure there ends this test's process.
        thread::sleep(Duration::from_secs(1));
    }

    #[cfg(feature = "markdown")]
    #[test]
    fn a_markdown_renderer_over_a_deep_spec_drops_on_a_thread_of_its_own() {
        drops_on_a_thread_of_its_own(usage::docs::markdown::MarkdownRenderer::new);
    }

    #[cfg(feature = "manpage")]
    #[test]
    fn a_manpage_renderer_over_a_deep_spec_drops_on_a_thread_of_its_own() {
        drops_on_a_thread_of_its_own(usage::docs::manpage::ManpageRenderer::new);
    }
}
