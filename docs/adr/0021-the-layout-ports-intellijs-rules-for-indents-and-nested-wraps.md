# The layout ports IntelliJ's rules for indents and nested Wraps

The layout copies two rules of IntelliJ for all languages, although their output can surprise. The indent of a line counts from the nearest parent Block that starts its own line, not from the indent of the line where its container opens. When Wraps are nested, the outer container breaks first, and a break of a nested Wrap chops an outer `chop_down` group. We chose the port, not rules of our own, because a Code Style must give the output that PhpStorm gives. The operator accepted the indent rule for all languages ("How does each JSON Option map onto Blocks, Wraps, Alignments and Spacing?", a1exk-dev/codestyle-home#89, and "Port PhpStorm's indent rule into the layout", a1exk-dev/codestyle-home#96).

## Considered Options

- **Count the indent from the line where the container opens** (the Core before a1exk-dev/codestyle-home#96). It is easier to predict, but the items of a container that opens after a sibling on the same line then differ from PhpStorm.
- **Break the last Block that fits, at any depth** (the Core before a1exk-dev/codestyle-home#95). Rejected: a nested container broke before the one around it.
- **Stop after a fixed number of passes when Alignments shift each other.** Rejected: the output would depend on that number.

## Consequences

- **Alignment cycles:** a backward shift is refused when the group would then count from its own column, also through other groups. IntelliJ also stops such a cycle, but only after it runs into it.
- **First member:** a member that is the first of its group gets no line break from its Wrap without `wrap_first`, also when its line is too long. This is deliberate, and the Core did this before too.
- **A second format can still change Wraps**, as in IntelliJ, when `keep_line_breaks` is off for some Gaps. The second run joins the breaks that a Wrap made in these Gaps and keeps the others, so it starts from other lines (`WhiteSpace.arrangeLineFeeds`, `WrapProcessor.processWrap`).
