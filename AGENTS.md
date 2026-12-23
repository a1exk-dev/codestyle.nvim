# codestyle.nvim

The Core of the codestyle Neovim plugins. The skills, the process policies (commits, branches and versions, changelog, issues), and the decisions that cover more than one repo live in [codestyle-home](https://github.com/a1exk-dev/codestyle-home). Follow its `AGENTS.md` for process. This repo keeps no copy of the skills or policies ([home ADR-0009](https://github.com/a1exk-dev/codestyle-home/blob/main/docs/adr/0009-only-the-home-keeps-the-skills-and-policies.md)): start agent sessions at the home root. Agent issues are tracked in `a1exk-dev/codestyle-home`.

## Knowledge

- Before you examine or change this repo, read `GLOSSARY.md` for the project terms. Before you change a part of the Core, read the ADRs in `docs/adr/` that are related to that part. Obey these ADRs, because each ADR records a decision that the code does not show. An ADR that moved to the home keeps a stub here that links to it.

## System design

- For each system design decision, examine SOLID. Use composition, not inheritance.
- Design the code and its tests for standard use, and for the failures that production inputs, dependencies, or code paths can cause. Do not design for failures that only test code can cause.

## Checks

- The rulesets of `main` and `develop` require five checks: the tests on Neovim 0.11.7 and stable, StyLua, and lua-language-server in `.github/workflows/ci.yml`, and `typos` in `.github/workflows/spelling.yml` (ADR-0017). `main` also requires `source-branch` of `.github/workflows/source-branch.yml`, so it takes only `release/*` and `hotfix/*` branches. Before you add or remove a required check, ask the operator, who picks checks from the CI of popular Neovim plugins.
