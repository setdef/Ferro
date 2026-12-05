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
    "(docs/contributors/design/gems/global_hotkey.md, \"The Windows manager and Send\")."
