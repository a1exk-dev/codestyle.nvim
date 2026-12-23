# codestyle.nvim

A Neovim plugin that edits PhpStorm-style code style settings in a menu with a live preview, and formats real buffers with them.

## Language

**Code Style**:
The complete set of option values that decides how code is formatted.
_Avoid_: Settings, config, scheme

**Global Code Style**:
The user's own Code Style, used for every buffer that has no Project Code Style.
_Avoid_: Default scheme, IDE scheme

**Project Code Style**:
The Code Style in `.codestyle.json` at the Project root, shared by everyone who works in that project. It replaces the Global Code Style completely for each buffer under the Project root.
_Avoid_: Project scheme, local config

**Project root**:
Neovim's working directory (`:pwd`) of the current window. The project is the files under it, as a folder opened in PhpStorm is.
_Avoid_: Repo root, repo top

**Option**:
One item of a Code Style that the user sets, with one typed value, such as how method parameters wrap. One Option can stand for several PhpStorm fields, for example one choice of upper or lower case for the two PhpStorm case flags.
_Avoid_: Setting, field (reserved for PhpStorm's stored items)

**Tab**:
One page of a language's options in the Menu, such as Tabs and Indents, Spaces, or Wrapping and Braces.
_Avoid_: Section (reserved for an `.editorconfig` glob block such as `[*.php]`)

**Group**:
A labelled set of Options inside a Tab, such as "Keep maximum blank lines". A Group can have an Option of its own, such as a wrap choice whose children are its alignment Options.
_Avoid_: Section, category

**Menu**:
The Code Style editor inside Neovim: the language list, each language's Tabs, and the Preview.
_Avoid_: Settings window, dialog

**Preview**:
The sample code in the Menu that is reformatted at once when an option changes.

**Draft**:
The changes made in the Menu that are not saved yet. The Preview shows them at once, but no file or real buffer gets them until the user saves.
_Avoid_: Pending changes, unsaved settings

**Core**:
The codestyle.nvim plugin itself: the Menu, the Code Style storage, the formatting engine, and the contract that Language Plugins implement.

**Language Plugin**:
A separate Neovim plugin that supplies one language's Tabs, Options, Preview samples, and formatting rules to the Core.
_Avoid_: Language module, provider

**Flagged Option**:
An Option that a Language Plugin offers although its output differs from PhpStorm's. The Menu marks it, and its tests must pass.
_Avoid_: Approximate option, partial option

**Preset**:
A named set of Option values in one language's "Set from…" list, such as PSR-12, that overwrites those Options in one step. It can also set Options of other languages, and a Code Style never records which Preset was applied.
_Avoid_: Predefined style, template

**Block**:
A part of a file that the formatter places as one unit. Formatting changes only the Gaps between Blocks, and the leading blanks of the inner lines of a Block that its Language Plugin marks, such as a multi-line comment.
_Avoid_: Node (reserved for an item of a Tree-sitter parse tree)

**Gap**:
The whitespace between two adjacent Blocks. The lowest Block that holds both of them owns the Gap.
_Avoid_: Whitespace token

**Host Language**:
The language of a file that also contains code of another language, such as PHP or Twig around HTML.
_Avoid_: Outer language, template language

**Embedded Language**:
The language of code inside a file of a Host Language, such as the HTML in a PHP or Twig file.
_Avoid_: Injected language, inner language, template data language

**Embed Point**:
A place in a Host Language file that the host's Language Plugin marks as code of one Embedded Language, such as a `<script>` body or a Blade `<?php ?>` block.
_Avoid_: Injection (reserved for Tree-sitter's injection queries), embedded region

**Arrangement**:
The reordering of code elements (class members, attributes, CSS properties) by matching rules, separate from formatting options.
_Avoid_: Rearrange, sorting

**Arrangement Entry**:
One code element that Arrangement can move as a unit, such as a class member, a tag, an attribute, or a CSS declaration.
_Avoid_: Block (reserved for formatting), member

**Slot**:
One place in the ordered list of an Arrangement. It holds matching rules, and each Arrangement Entry goes to the first Slot with a rule that matches it.
_Avoid_: Section (reserved for an `.editorconfig` glob block)

**Keep-Together Rule**:
An Arrangement setting that keeps related Arrangement Entries next to each other, such as getters with their setters or a method with the methods it calls.
_Avoid_: Grouping, Group (reserved for the Menu)

## Reference

**Research Corpus**:
The PhpStorm 2026.2.3 Code Style reference in `~/Projects/phpstorm-editorconfig/`: every option, its UI place, values, defaults, and observed behaviour.

**Behaviour Record**:
A Research Corpus entry with PhpStorm's formatter output for one option and value on targeted inputs. No public repo keeps a Behaviour Record or tests against it ([home ADR-0011](https://github.com/a1exk-dev/codestyle-home/blob/main/docs/adr/0011-no-public-repo-keeps-the-research-corpus.md)).

**Scheme XML**:
PhpStorm's own file format for a Code Style, such as `.idea/codeStyles/Project.xml`. It is the only PhpStorm format we import.
