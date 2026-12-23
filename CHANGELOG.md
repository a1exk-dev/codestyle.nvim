# Changelog

## [0.3.0] - 2026-12-23

### Changed

- **Breaking:** Judge the cases of a Flagged Option in `codestyle.testing` as all others: the run ignores `flagged`, and only `expected_failures` permits a failure ([`4b7989a`](https://github.com/a1exk-dev/codestyle.nvim/commit/4b7989a)) ([#146](https://github.com/a1exk-dev/codestyle.nvim/pull/146)) (Aliaksandr Katkou)
- Write the blank lines between Blocks by "Keep indents on empty lines": with the indent of the next line when it is on, else empty ([`eb90ed2`](https://github.com/a1exk-dev/codestyle.nvim/commit/eb90ed2)) ([#148](https://github.com/a1exk-dev/codestyle.nvim/pull/148)) (Aliaksandr Katkou)
- Count the indent of a line from the nearest parent Block that starts its own line, as PhpStorm does, so the lines of a container that opens in the middle of a line can move ([`eb90ed2`](https://github.com/a1exk-dev/codestyle.nvim/commit/eb90ed2)) ([#148](https://github.com/a1exk-dev/codestyle.nvim/pull/148)) (Aliaksandr Katkou)
- Break the outer container before the nested one when a line is too long, and chop down an outer `chop_down` group when a nested Wrap breaks the line, as IntelliJ does ([`eb90ed2`](https://github.com/a1exk-dev/codestyle.nvim/commit/eb90ed2)) ([#148](https://github.com/a1exk-dev/codestyle.nvim/pull/148)) (Aliaksandr Katkou)

### Added

- Add import cases to `codestyle.testing`: a case folder with a hand-written `scheme.xml` checks the `scheme` module of a Language Plugin ([`27fca70`](https://github.com/a1exk-dev/codestyle.nvim/commit/27fca70)) ([#147](https://github.com/a1exk-dev/codestyle.nvim/pull/147)) (Aliaksandr Katkou)
- Try the next installed parser of a Language Plugin's list when a parser finds an error in the text ([`eb90ed2`](https://github.com/a1exk-dev/codestyle.nvim/commit/eb90ed2)) ([#148](https://github.com/a1exk-dev/codestyle.nvim/pull/148)) (Aliaksandr Katkou)
- Add a line break that depends on the container to Spacing: with `depends_on_parent`, or the second argument of `spaces` and `space_if` in `codestyle.spacing_builder`, a Gap gets a line break when its parent Block is on 2 or more lines ([`eb90ed2`](https://github.com/a1exk-dev/codestyle.nvim/commit/eb90ed2)) ([#148](https://github.com/a1exk-dev/codestyle.nvim/pull/148)) (Aliaksandr Katkou)
- Add the Wrap type `always` to `codestyle.wrap`: each member of the group starts a line, the first only with `wrap_first` ([`eb90ed2`](https://github.com/a1exk-dev/codestyle.nvim/commit/eb90ed2)) ([#148](https://github.com/a1exk-dev/codestyle.nvim/pull/148)) (Aliaksandr Katkou)
- Add `move_inner_lines` to `codestyle.block`: the inner lines of a multi-line Block, such as a comment, move with its first line ([`eb90ed2`](https://github.com/a1exk-dev/codestyle.nvim/commit/eb90ed2)) ([#148](https://github.com/a1exk-dev/codestyle.nvim/pull/148)) (Aliaksandr Katkou)
- Add `ctx.filetype`, the filetype of the buffer; `codestyle.testing` takes it, and the parsers of a case, from the name of the `input.*` file ([`eb90ed2`](https://github.com/a1exk-dev/codestyle.nvim/commit/eb90ed2)) ([#148](https://github.com/a1exk-dev/codestyle.nvim/pull/148)) (Aliaksandr Katkou)

### Removed

- **Breaking:** Remove `corpus_dir` from `codestyle.testing`, with its checks of Behaviour Records, Arrangement cases and Presets, and its `skip` verdict ([`4b7989a`](https://github.com/a1exk-dev/codestyle.nvim/commit/4b7989a)) ([#146](https://github.com/a1exk-dev/codestyle.nvim/pull/146)) (Aliaksandr Katkou)

### Fixed

- Save an imported Arrangement rule with no conditions as `{}`, not as `[]` ([`27fca70`](https://github.com/a1exk-dev/codestyle.nvim/commit/27fca70)) ([#147](https://github.com/a1exk-dev/codestyle.nvim/pull/147)) (Aliaksandr Katkou)
- Keep up to `keep_blank_lines` blank lines in a Gap whose Spacing has `keep_line_breaks = false`, as IntelliJ does ([`eb90ed2`](https://github.com/a1exk-dev/codestyle.nvim/commit/eb90ed2)) ([#148](https://github.com/a1exk-dev/codestyle.nvim/pull/148)) (Aliaksandr Katkou)
- Let a Wrap break a Gap that has no Spacing, such as the Gap after a comment. Before, a line that was too long there made the format run never end ([`eb90ed2`](https://github.com/a1exk-dev/codestyle.nvim/commit/eb90ed2)) ([#148](https://github.com/a1exk-dev/codestyle.nvim/pull/148)) (Aliaksandr Katkou)
- Drop the shift of aligned Blocks when a Wrap then puts them on other lines, so a second format does not remove extra spaces ([`eb90ed2`](https://github.com/a1exk-dev/codestyle.nvim/commit/eb90ed2)) ([#148](https://github.com/a1exk-dev/codestyle.nvim/pull/148)) (Aliaksandr Katkou)
- Count a fallback parser that does not load as not installed when the parsers before it are missing: the user gets the notice about the parsers, not an error ([`eb90ed2`](https://github.com/a1exk-dev/codestyle.nvim/commit/eb90ed2)) ([#148](https://github.com/a1exk-dev/codestyle.nvim/pull/148)) (Aliaksandr Katkou)

## [0.2.0] - 2026-11-18

### Added

- Add `:help codestyle`, the full user reference ([`ddc1773`](https://github.com/a1exk-dev/codestyle.nvim/commit/ddc1773)) ([#138](https://github.com/a1exk-dev/codestyle.nvim/pull/138)) (Aliaksandr Katkou)
- Add the README with the install specs, the Language Plugins table and a first run ([`ddc1773`](https://github.com/a1exk-dev/codestyle.nvim/commit/ddc1773)) ([#138](https://github.com/a1exk-dev/codestyle.nvim/pull/138)) (Aliaksandr Katkou)
- Add `lazy.lua`, so lazy.nvim installs snacks.nvim when a spec leaves it out ([`ddc1773`](https://github.com/a1exk-dev/codestyle.nvim/commit/ddc1773)) ([#138](https://github.com/a1exk-dev/codestyle.nvim/pull/138)) (Aliaksandr Katkou)

## [0.1.0] - 2026-11-15

_Initial release._

[0.3.0]: https://github.com/a1exk-dev/codestyle.nvim/releases/tag/v0.3.0
[0.2.0]: https://github.com/a1exk-dev/codestyle.nvim/releases/tag/v0.2.0
[0.1.0]: https://github.com/a1exk-dev/codestyle.nvim/releases/tag/v0.1.0
