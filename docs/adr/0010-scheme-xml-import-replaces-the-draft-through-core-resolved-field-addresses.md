# Scheme XML import replaces the Draft through Core-resolved field addresses

A Scheme XML import writes into the Draft of the Code Style that is being edited, as one undo step, and nothing reaches the file until the user saves. Unlike a Preset (ADR-0006), the import replaces: `general` and every installed language are reset to their defaults, and then the XML values are applied. PhpStorm writes only non-default values, so an absent field means "default", and only a replace formats exactly like the IDE. The Core reads the XML with its own strict Lua reader and resolves each field address that a Language Plugin's `scheme` module names. So the plugins share one mapping (the golden tests that also used it are gone: [home ADR-0011](https://github.com/a1exk-dev/codestyle-home/blob/main/docs/adr/0011-no-public-repo-keeps-the-research-corpus.md)) ("How is Scheme XML imported into a Code Style?", #17).

## Considered Options

- **Merge, as a Preset does.** Rejected, because values left over from before the import would stay wherever PhpStorm meant "default".
- **Write the file at once.** Rejected for the Draft, where the Preview shows the result before the save, and undo works.
- **Store the raw fields of languages with no installed plugin** in the file, and convert them when the plugin is installed. Rejected, because unvalidated values would reach the file (ADR-0006), and PhpStorm field names would become part of our file format.
- **The user's Tree-sitter `xml` parser.** It is a full XML 1.0 grammar, but the import would then depend on a parser that only the XML Language Plugin needs, and its error recovery would accept a broken file without a word.
- **Plugins that read the raw XML tree.** Rejected, because every plugin would repeat the lookup and conversion, and the golden tests would have no common mapping.
- **`Project.xml` wins over a path that the user gives,** with a warning that names the ignored path. Rejected by the operator: the user could not import another file into a repo that has `Project.xml`, and PhpStorm reads the file that the user selects.
- **Follow `codeStyleConfig.xml` to an IDE scheme** in the PhpStorm config directory. Rejected by the operator: we have our own store, so the import reads only what the user gives it.

## Consequences

- **Sources:** an import reads only the file that the user selects, as PhpStorm's Import Scheme does (decided by the operator in "Keep the warning when Project.xml beats a given import path?", codestyle-home#20). The Core can suggest `.idea/codeStyles/Project.xml` at the Project root (ADR-0001), but it never imports that file unasked. The Core never reads `codeStyleConfig.xml` or IDE scheme directories.
  - A path that the user gives is the file that the Core imports, also when the repo has `Project.xml`.
  - With no path, when `Project.xml` exists, the Core asks "Import <path of Project.xml>?". Yes imports it. No opens an empty path prompt.
  - With no path, when there is no `Project.xml`, the Core opens an empty path prompt.
  - "Import Project.xml" in the scope choice of a repo with no Project Code Style is the user's selection, so it imports at once.
- **Where to start it:** `i` in the Menu imports into the Code Style that is being edited, Global or Project. `:Codestyle import [path]` opens the Menu and starts the import there. This adds to the import places of ADR-0004.
- **The XML reader:** the Core's reader handles elements, attributes in either quote style, self-closing tags, text, comments, `<?xml?>`, CDATA, the five named entities and numeric references. It rejects DOCTYPE. It unwraps `<component name="ProjectCodeStyleConfiguration">` to reach `<code_scheme>`. On malformed XML, the import stops with one error that gives the line, and the Draft is untouched.
- **What a `scheme` module declares:** its `language=` attribute (`"PHP"`) and its own custom element (`"PHPCodeStyleSettings"`).
- **Field addresses:** each entry names its fields as address strings that the Core resolves:
  - `common:NAME`
  - `indent:NAME`
  - `custom:NAME`
  - `tag:<Element>:NAME` (another plugin's custom element)
  - `lang:<Language>:common:NAME` and `lang:<Language>:indent:NAME` (another language's block)
  - `root:NAME`
  - `other_indent:NAME`
- **Value conversion:** the Core converts by Option type. `true`/`false` becomes a boolean, a number an integer, and comma-separated text a list. A choice uses the entry's `values` map from PhpStorm's int or enum name to a choice id. Joins of several fields use `from(fields)` (ADR-0007).
- **Defaults:** an absent field, or the inherit value `-1`, leaves the Option at its default, which already inherits `general` (ADR-0003).
- **`general`:** the Core owns the mapping of `general` (`root:` and `other_indent:`).
- **No PhpStorm legacy migrations:** an old or renamed field counts as unknown, and `version` attributes are ignored.
- **Languages with no installed plugin:** their fields are skipped, including those of the languages left out of v1 (ADR-0009). To get them, the user installs the plugin and imports again. The values of such a language that are already stored stay as they are (ADR-0001), and the report says that they were not updated.
- **Arrangement:** the Core converts each language's `<arrangement>` element through the token map in that plugin's spec, and it lists what it cannot import in the report (ADR-0011). A language whose XML has no `<arrangement>` gets the default Arrangement.
- **The report:** one `vim.notify` line gives the totals. `R` in the Menu opens the full report in a scratch buffer. For each language, it lists:
  - the imported values;
  - the fields of Options that v1 leaves out;
  - unknown fields;
  - invalid values, with the default used in their place;
  - whether the plugin is not installed.
