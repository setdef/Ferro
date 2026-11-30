<!--
  SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
  SPDX-License-Identifier: CC-BY-SA-4.0
-->

# Documentation Style Guide

Ferro follows a strict and specific documentation style designed to be helpful, readable, and consistent. It combines the structural clarity of Christopher Alexander's Pattern Language with the prose style of William Zinsser's *On Writing Well* and the usability of the U.S. Federal Plain Language Guidelines.

**All agents and contributors must adhere to these standards.**

## 1. Core Philosophy

*   **Context, Problem, Solution (Alexandrian Form):** Do not just say *what* a class does. Explain *why* it exists. Start with the context, state the problem (the pain point without this tool), and then present the class as the solution.
*   **Prose Style (Zinsser/Klinkenborg):** Use short, punchy sentences. Use active voice. Cut unnecessary words. Avoid "allow," "enable," "provide," "support," "functionality," and "capability" where possible. Weak verbs hide the action. Strong verbs drive the sentence.
*   **User-Centric (Plain Language):** Speak directly to the user ("You"). Don't abstract them away ("The developer"). Focus on their goals and how this tool helps them achieve those goals.
*   **Tone (Supportive and Authoritative, not Hostile or Prescriptive):** Avoid "must," "requires," "need to," or "mandatory." These words sound bossy. Treat the user as a capable peer. Instead of "You must do X," use imperative "Do X" or cause-and-effect "X ensures Y."

## 2. Crate Parity in Documentation

Each Ferro gem binds one Rust crate one to one. Code parity is mechanical: names, error variants, and messages map one to one, and tests verify the mapping against the real crate. Documentation parity is not mechanical, so it works in two tiers.

### Behavioral Contracts: Port Faithfully

Every behavioral claim, caveat, and edge case in the crate's rustdoc has a counterpart truth. State it. A parity reviewer should be able to read the rustdoc and the RDoc side by side and find no contradiction.

Some rustdoc sentences *define* semantics rather than describe them. Port those near-verbatim, since paraphrasing a specification risks changing it. arboard's `Clipboard` doc, for example, says every clipboard must be dropped before the program exits, and that parallel operations may fail with `ClipboardOccupied`. Those sentences are contracts; keep their substance, then say what they mean in Ruby (Ruby frees the clipboard at a normal exit).

### Explanatory Prose: Write for Rubyists

Everything else follows this guide's voice, not the crate's. Do not port sentences about Rust machinery: ownership, borrowing, `Cow`, trait bounds, lifetimes, Cargo features. Translate the fact and drop the machinery: "returns a `Cow<'static, [u8]>`" becomes "returns a binary String", and "`Clipboard` is `Send + Sync`" becomes a statement about Ractor shareability.

The crate's doc coverage is a floor, not a ceiling. Where the crate has a one-line comment, write the full Context-Problem-Solution narrative anyway.

### Deviations and Deferrals

When a gem differs from calling the crate in Rust (refusing an input the crate panics on, a type Ruby lacks, a call no interrupt can cancel), the docs say what differs and *why*, in the class or method a user reads. When a gem leaves an item unbound, its docs say why and point to the alternative.

### Citations

When a class or method mirrors the crate, say so and cite the file (and lines when they matter) at the bound version, as a link to the crate's published source, so that a reader of the installed gem can follow it: `https://docs.rs/crate/<crate>/<version>/source/<path>#<first>-<last>`. State the bound version once, on the gem's top module page.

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

A citation lets a reader check the gem against the crate. Keep it short, place it after the user-facing prose, and never let it replace the Context-Problem-Solution narrative. A citation answers "where did this shape come from?" It does not answer "why would I call this?"

Prose ported from the crate's rustdoc falls under an SPDX snippet with the crate's license and copyright line.

## 3. Class Documentation

Every public class must begin with a **Context-Problem-Solution** narrative.

### Structure

1.  **Summary Line:** A single line explaining the class's role.
2.  **Context (Narrative):** A short paragraph establishing the domain or situation.
3.  **Problem (Narrative):** A sentence or two identifying the specific difficulty, complexity, or "pain" the user faces in this context without the class.
4.  **Solution (Narrative):** A sentence explaining how this class solves that problem, often starting with "This class..." or "Use it to...".
5.  **Usage (Narrative):** A concrete "Use it to..." sentence listing common applications.
6.  **Example:** A comprehensive, copy-pasteable code example under a `### Examples` heading. Provide **multiple** examples to cover different use cases (e.g., basic usage vs. advanced configuration).

### Example

**Bad (Generic/Descriptive):**
<!-- SPDX-SnippetBegin -->
<!--
  SPDX-SnippetCopyrightText: 2025 Kerrick Long <me@kerricklong.com>
  SPDX-License-Identifier: MIT-0
-->
```ruby
# A class for managing resources.
# It allows the user to store objects by integer ID.
# Supports adding, fetching, and closing.
```
<!-- SPDX-SnippetEnd -->

**Good (Alexandrian/Zinsser/Plain Language):**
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

## 4. Method and Attribute Documentation

### Prose Style

*   **Attributes:** Use concise noun phrases. Avoid "This attribute returns..." or "Getter for...".
    *   *Bad:* "This is the label of the webview."
    *   *Good:* "The unique label identifying this webview."
*   **Methods:** Use active, third-person present tense verbs.
    *   *Bad:* "Will calculate the total."
    *   *Good:* "Calculates the total."
*   **Context:** For complex methods, you may use a condensed version of the Context-Problem-Solution pattern, but keep it brief.

### Syntax Standards

Doc comments go on the declarations in the gem's `sig/`, and RDoc reads them as Markdown (`doc/contributors/design/gate.md`, "Doc comments in sig/"). A gem that `DOCS_IN_SIG` in `tasks/ferro_gems.rb` does not list yet keeps RDoc markup in its `lib/` until its comments move.

*   **Examples:** All public methods must include at least one usage example, under a `### Example` heading, as a code block indented four spaces.
*   **Attributes:** Write the comment directly above the `attr_reader` declaration.
*   **Parameters:** List the parameters of `self.new` or `initialize` as a definition list: the name on one line, then `:   description` on the next.
*   **Formatting:** Use backticks for code (`` `nil` ``, `` `width * height * 4` ``), and `[text](url)` for a link. A class or method name such as `Clipboard#set` links itself.
    *   Do **not** use RDoc markup (`+code+`, `<tt>`, `===`, `[name] description`) in `sig/`: RDoc reads it there as Markdown, and it renders wrong.
    *   Do **not** use smart quotes.

### Example

<!-- SPDX-SnippetBegin -->
<!--
  SPDX-SnippetCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
  SPDX-License-Identifier: MIT-0
-->
```rbs
  # What went wrong, in the platform's words.
  attr_reader description: String

  # Creates the error, with arboard's message around `description`.
  #
  # description
  # :   String, what went wrong.
  def initialize: (?String description) -> void
```
<!-- SPDX-SnippetEnd -->

## 5. RDoc Specifics

*   **No Endless Methods:** Do **not** use Ruby 3.0+ endless method definitions (`def foo = bar`). RDoc currently has a bug where it fails to correctly parse the end of the method, causing subsequent methods to lose their visibility and comment attachment (they show up as undocumented public methods in `rake rdoc:coverage`). Always use standard `def ... end` blocks.
*   **No YARD:** Do not use `@param`, `@return`, or other YARD tags.
*   **No directives in `sig/`:** RDoc runs none there, so `:nodoc:`, `:call-seq:`, and `:method:` print as text. RDoc shows each method's RBS signature where a call sequence would go. To keep a method out of the docs, make it private, in Ruby and in its declaration (`private def name: ...`).
*   **Headings:** Use `###` for section headers like `### Examples`.
*   **SPDX:** Wrap SPDX headers and snippet markers in `#--` / `#++` (per AGENTS.md). In `sig/`, give them a comment block of their own, a blank line from any declaration, so that RDoc reads them as no declaration's documentation. In `.rdoc` files, a block between a `--` line and a `++` line is hidden.
*   **Native methods:** RDoc cannot read Rust, but it reads the method's declaration in `sig/`. Write the doc comment there, as for a method Ruby defines.

## 6. Checklist for Agents

Before finalizing documentation, ask:
1.  Did I explain the *problem* this code solves?
2.  Are my sentences short and active? (Did I remove "allows the user to"?)
3.  Is the code example valid and copy-pasteable?
4.  Did I cite the crate source this mirrors, at the bound version?
5.  Did I preserve every behavioral claim and caveat from the crate's rustdoc?
6.  Did I translate or drop Rust machinery instead of porting it?
7.  Did I use backticks for symbols and code values?
8.  Did I document every attribute and parameter?
9.  Did I document every deviation from the crate, and why?
