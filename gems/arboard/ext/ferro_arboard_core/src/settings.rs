// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What arboard's `Get`, `Set`, and `Clear` are told before their terminal
//! call, and how each system's arboard is told it.
//!
//! arboard's builders keep their settings to the crate, and on Windows making
//! one opens the clipboard, so a call into the library takes these, and makes
//! arboard's builder only once it has its turn
//! (`gems/arboard/docs/contributors/design.md`, "Ruby above, Rust below").
//! Each system's settings have the fields its arboard has methods for.

#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
pub use platform::Wait;
pub use platform::{own, ClearSettings, GetSettings, Owned, SetSettings, BLOCKS_ON_NEW, NAME};

/// Linux and the other Unixes arboard serves with X11 or Wayland
/// (arboard `src/lib.rs:24-28`): selections, waiting, and the KDE history
/// hint.
#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
mod platform {
    use arboard::{ClearExtLinux, GetExtLinux, LinuxClipboardKind, SetExtLinux};
    use std::time::Instant;

    /// The system, as Ruby's `PLATFORM` names it.
    pub const NAME: &str = "linux";

    /// arboard's clipboard, which drops on a thread of its own, since
    /// dropping the last one on X11 waits for a clipboard manager
    /// (`background_drop.rs`).
    pub type Owned = crate::background_drop::BackgroundDrop<arboard::Clipboard>;

    /// `clipboard` as a lock holds it.
    #[must_use]
    pub const fn own(clipboard: arboard::Clipboard) -> Owned {
        Owned::new(clipboard)
    }

    /// Opening waits for the X server.
    ///
    /// It connects to the server and waits for its answers (arboard
    /// `src/platform/linux/x11.rs:139-172`), over TCP for a remote display,
    /// which x11rb connects with no timeout (x11rb 0.13.2
    /// `src/rust_connection/stream.rs:165`).
    pub const BLOCKS_ON_NEW: bool = true;

    /// What a read is told (`GetExtLinux`).
    #[derive(Clone, Copy, Debug, Default)]
    pub struct GetSettings {
        /// The selection to read, or `None` for arboard's default.
        pub selection: Option<LinuxClipboardKind>,
    }

    /// What a clear is told (`ClearExtLinux`).
    #[derive(Clone, Copy, Debug, Default)]
    pub struct ClearSettings {
        /// The selection to clear, or `None` for arboard's default.
        pub selection: Option<LinuxClipboardKind>,
    }

    /// What a write is told (`SetExtLinux`).
    #[derive(Clone, Copy, Debug, Default)]
    pub struct SetSettings {
        /// The selection to write, or `None` for arboard's default.
        pub selection: Option<LinuxClipboardKind>,
        /// How long the write serves the contents before it returns.
        pub wait: Wait,
        /// Whether to ask clipboard managers to keep no history of it.
        pub exclude_from_history: bool,
    }

    /// How long a write waits after it sets the contents: which of
    /// `SetExtLinux`'s `wait`, `wait_once`, and `wait_until` it is told.
    #[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
    pub enum Wait {
        /// It doesn't.
        #[default]
        None,
        /// Until another program takes the clipboard.
        Forever,
        /// Until another program has read the contents once.
        Once,
        /// Until another program takes the clipboard, or this instant.
        Until(Instant),
    }

    impl GetSettings {
        /// arboard's `Get` with these settings.
        pub fn get(self, clipboard: &mut arboard::Clipboard) -> arboard::Get<'_> {
            let get = clipboard.get();
            match self.selection {
                Some(selection) => get.clipboard(selection),
                None => get,
            }
        }
    }

    impl ClearSettings {
        /// Runs arboard's `Clear` with these settings.
        ///
        /// # Errors
        ///
        /// arboard's.
        pub fn clear(self, clipboard: &mut arboard::Clipboard) -> Result<(), arboard::Error> {
            match self.selection {
                Some(selection) => clipboard.clear_with().clipboard(selection),
                None => clipboard.clear_with().default(),
            }
        }
    }

    impl SetSettings {
        /// Whether the write waits after it sets the contents.
        #[must_use]
        pub const fn waits(&self) -> bool {
            !matches!(self.wait, Wait::None)
        }

        /// arboard's `Set` with these settings.
        pub fn set(self, clipboard: &mut arboard::Clipboard) -> arboard::Set<'_> {
            let mut set = clipboard.set();
            if let Some(selection) = self.selection {
                set = set.clipboard(selection);
            }
            set = match self.wait {
                Wait::None => set,
                Wait::Forever => set.wait(),
                Wait::Once => set.wait_once(),
                Wait::Until(deadline) => set.wait_until(deadline),
            };
            if self.exclude_from_history {
                set = set.exclude_from_history();
            }
            set
        }
    }
}

/// macOS (arboard `src/lib.rs:33-34`): the history exclusion only.
#[cfg(target_os = "macos")]
mod platform {
    use arboard::SetExtApple;

    /// The system, as Ruby's `PLATFORM` names it.
    pub const NAME: &str = "macos";

    /// arboard's clipboard, which drops where Ruby frees it: releasing the
    /// general pasteboard waits for nothing.
    pub type Owned = arboard::Clipboard;

    /// `clipboard` as a lock holds it.
    #[must_use]
    pub const fn own(clipboard: arboard::Clipboard) -> Owned {
        clipboard
    }

    /// Opening takes the general pasteboard (arboard
    /// `src/platform/osx.rs:111-129`), which waits for no other program.
    pub const BLOCKS_ON_NEW: bool = false;

    /// What a read is told: nothing, here.
    #[derive(Clone, Copy, Debug, Default)]
    pub struct GetSettings {}

    /// What a clear is told: nothing, here.
    #[derive(Clone, Copy, Debug, Default)]
    pub struct ClearSettings {}

    /// What a write is told (`SetExtApple`).
    #[derive(Clone, Copy, Debug, Default)]
    pub struct SetSettings {
        /// Whether to ask clipboard managers to keep no history of it.
        pub exclude_from_history: bool,
    }

    impl GetSettings {
        /// arboard's `Get`.
        pub fn get(self, clipboard: &mut arboard::Clipboard) -> arboard::Get<'_> {
            let Self {} = self;
            clipboard.get()
        }
    }

    impl ClearSettings {
        /// Runs arboard's `Clear`.
        ///
        /// # Errors
        ///
        /// arboard's.
        pub fn clear(self, clipboard: &mut arboard::Clipboard) -> Result<(), arboard::Error> {
            let Self {} = self;
            clipboard.clear_with().default()
        }
    }

    impl SetSettings {
        /// arboard's `Set` with these settings.
        pub fn set(self, clipboard: &mut arboard::Clipboard) -> arboard::Set<'_> {
            let set = clipboard.set();
            if self.exclude_from_history {
                set.exclude_from_history()
            } else {
                set
            }
        }
    }
}

/// Windows (arboard `src/lib.rs:30-31`): the three history exclusions.
#[cfg(windows)]
mod platform {
    use arboard::SetExtWindows;

    /// The system, as Ruby's `PLATFORM` names it.
    pub const NAME: &str = "windows";

    /// arboard's clipboard, which drops where Ruby frees it: it holds
    /// nothing (`src/platform/windows.rs:535-537`).
    pub type Owned = arboard::Clipboard;

    /// `clipboard` as a lock holds it.
    #[must_use]
    pub const fn own(clipboard: arboard::Clipboard) -> Owned {
        clipboard
    }

    /// Opening does nothing until a builder opens the clipboard (arboard
    /// `src/platform/windows.rs:535-537`).
    pub const BLOCKS_ON_NEW: bool = false;

    /// What a read is told: nothing, here.
    #[derive(Clone, Copy, Debug, Default)]
    pub struct GetSettings {}

    /// What a clear is told: nothing, here.
    #[derive(Clone, Copy, Debug, Default)]
    pub struct ClearSettings {}

    /// What a write is told (`SetExtWindows`).
    #[derive(Clone, Copy, Debug, Default)]
    pub struct SetSettings {
        /// Whether to keep it out of the clipboard history.
        pub exclude_from_history: bool,
        /// Whether to ask programs that watch the clipboard to ignore it.
        pub exclude_from_monitoring: bool,
        /// Whether to keep it from the person's other devices.
        pub exclude_from_cloud: bool,
    }

    impl GetSettings {
        /// arboard's `Get`.
        pub fn get(self, clipboard: &mut arboard::Clipboard) -> arboard::Get<'_> {
            let Self {} = self;
            clipboard.get()
        }
    }

    impl ClearSettings {
        /// Runs arboard's `Clear`.
        ///
        /// # Errors
        ///
        /// arboard's.
        pub fn clear(self, clipboard: &mut arboard::Clipboard) -> Result<(), arboard::Error> {
            let Self {} = self;
            clipboard.clear_with().default()
        }
    }

    impl SetSettings {
        /// arboard's `Set` with these settings.
        pub fn set(self, clipboard: &mut arboard::Clipboard) -> arboard::Set<'_> {
            let mut set = clipboard.set();
            if self.exclude_from_monitoring {
                set = set.exclude_from_monitoring();
            }
            if self.exclude_from_cloud {
                set = set.exclude_from_cloud();
            }
            if self.exclude_from_history {
                set = set.exclude_from_history();
            }
            set
        }
    }
}
