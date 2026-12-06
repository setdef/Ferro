<!--
  SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
  SPDX-License-Identifier: CC-BY-SA-4.0
-->

# Documentation Style Guide

A gem's reference is the Markdown doc comments on the declarations in its `sig/`, and RDoc's reading of `.rbs` files sets the syntax they use ([`gate.md`](design/gate.md), "Doc comments in sig/"). This document explains the choices in what those comments say, and how they relate to the crate's rustdoc.

## A class opens with the problem it solves

A Rubyist reaches for a binding from a need, not from the crate's type list, and a description of what a class holds ("A class for managing resources") does not tell them when to use it. So each public class's comment opens with a summary line, then the situation where a user needs it, the difficulty they have there without it, how the class solves that, and what to use it for, followed by examples under `### Examples`. A method gets a third-person verb phrase ("Calculates the total"), an attribute a noun phrase, and either gets the longer form only where it is complex. Every public method has at least one example, under `### Example`, or `### Examples` when there are several.

<!-- SPDX-SnippetBegin -->
<!--
  SPDX-SnippetCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
  SPDX-License-Identifier: MIT-0
-->
```ruby
# The pixels of an image, as the clipboard trades them.
#
# Every platform stores clipboard images differently: an NSImage on
# macOS, a PNG on Linux, a bitmap on Windows. Converting between them
# and your own pixels is fiddly, lossy work.
#
# This value holds the one layout arboard converts to and from: four
# bytes per pixel, row by row from the top-left corner.
#
# Use it to copy a rendered chart or read what the user copied from an
# image editor.
```
<!-- SPDX-SnippetEnd -->

The crate's documentation coverage is a floor: where the crate has a one-line comment, the gem still writes the full form.

## Contracts are ported, explanations are rewritten

Code parity is mechanical, and tests check it against the real crate. Documentation parity is not, so it has two tiers.

Every behavioral claim, caveat, and edge case in the crate's rustdoc has a counterpart in the gem's RDoc, so a reader who compares the two finds no contradiction. A rustdoc sentence that defines semantics, rather than describing them, is ported near verbatim, since a paraphrase of a specification can change it, and then followed by what it means in Ruby. arboard's `Clipboard` doc, for example, says every clipboard must be dropped before the program exits, and the gem keeps that and adds that Ruby frees the clipboard at a normal exit. Ported prose sits between SPDX snippet markers with the crate's license and copyright line.

Everything else is written for Rubyists, and Rust machinery with no Ruby meaning is translated, not ported: "returns a `Cow<'static, [u8]>`" becomes "returns a binary String", and "`Clipboard` is `Send + Sync`" becomes what a Ractor may do with one ([`translation.md`](design/translation.md)).

Where a gem differs from calling the crate in Rust, or leaves an item unbound, the class or method a user reads says what differs and why, and points to the alternative.

## Citations link the crate's published source

A class or method that mirrors the crate cites the file, and the lines where they matter, as a link to the crate's source on docs.rs at the bound version, since a reader of the installed gem has no checkout to follow a repository path into. The citation comes after the user-facing prose, because it answers where the shape came from, not why a user would call the method. The gem's top module states the bound version once.

<!-- SPDX-SnippetBegin -->
<!--
  SPDX-SnippetCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
  SPDX-License-Identifier: MIT-0
-->
```rbs
# Reads UTF-8 text from the clipboard.
#
# ... Mirrors arboard's `Clipboard::get_text`
# ([src/lib.rs:85-92](https://docs.rs/crate/arboard/3.7.0/source/src/lib.rs#85-92)).
def get_text: () -> String
```
<!-- SPDX-SnippetEnd -->

## No YARD

RDoc, not YARD, builds the reference a user installs, so the comments use no YARD tags. Parameters of `new` or `initialize` are a Markdown definition list instead, the name on one line and `:   description` on the next.
