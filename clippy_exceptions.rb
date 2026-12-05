# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

# Approved #[allow(clippy::...)] exceptions, by path and line. Each entry
# explains why the code cannot satisfy the lint.

allow "gems/global_hotkey/ext/ferro_global_hotkey/src/manager.rs", line: 78,
  reason: "magnus requires every wrapped type to be Send (magnus 0.9.4 TypedData), and global-hotkey's " \
    "Windows manager holds an HWND, so its wrapper asserts Send and the lint names that field. The handle " \
    "may move: another thread's register and unregister fail through global-hotkey's own errors, and the " \
    "wrapper (owned.rs) defers the destructor to the window's thread, the one DestroyWindow needs " \
    "(gems/global_hotkey/docs/contributors/design.md, \"The Windows manager and Send\")."

allow "gems/kdl/ext/ferro_kdl/src/model.rs", line: 260,
  reason: "serde's Deserializer takes a struct's field names as &'static [&'static str] " \
    "(serde_core 1.0.229 src/de/mod.rs:1152-1160), and kdl reads that list to find the special field " \
    "names (kdl 6.7.1 src/de.rs:1141-1203). A type Ruby describes has its list only at run time, and no value " \
    "Ruby's garbage collector owns can lend a 'static slice; each name in it is a static Symbol's, which Ruby " \
    "keeps, and each distinct list is kept once, so the memory is bounded by the types a program describes " \
    "(gems/kdl/docs/contributors/design.md, \"serde's data model\")."
