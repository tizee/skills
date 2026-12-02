---
urls:
  - https://clang.llvm.org/docs/ClangFormatStyleOptions.html
  - https://clang.llvm.org/docs/ClangFormat.html
  - https://clangd.llvm.org/config
  - https://git-scm.com/docs/gitattributes
  - https://git-scm.com/docs/git-blame#Documentation/git-blame.txt---ignore-revs-fileltfilegt
  - https://editorconfig.org/
---

# Formatting, Style Enforcement, and Editor Tooling

Humans do not review whitespace, brace placement, include order, or line endings. One checked-in tool decides, CI enforces it, and review time goes to ownership and behavior. A style rule that exists only in prose is not enforced; either a tool checks it or it is a suggestion.

This file covers `clang-format`, line endings, and `clangd`. The `clang-tidy` tiers and the progressive-adoption policy live in [tooling-testing.md](tooling-testing.md); naming conventions in [headers-build.md](headers-build.md).

## Baseline `.clang-format`

Start from an established style and override only what the project cares about. If the project already has a `.clang-format`, keep it.

```yaml
---
Language: Cpp
BasedOnStyle: Google          # or LLVM / Chromium / Mozilla -- pick one, do not hand-roll
Standard: Latest
ColumnLimit: 100
IndentWidth: 4
InsertBraces: true            # braces on every if/else/for/while body
InsertNewlineAtEOF: true
LineEnding: LF
QualifierAlignment: Left      # `T const&` -> `const T&`
IncludeBlocks: Regroup
IncludeCategories:
  - Regex: '^<.*\.h>$'        # C system headers
    Priority: 1
  - Regex: '^<[a-z_]+>$'      # C++ standard library
    Priority: 2
  - Regex: '^<.*>$'           # third-party
    Priority: 3
  - Regex: '.*'               # project
    Priority: 4
```

- `InsertBraces` and `QualifierAlignment` change tokens, not only whitespace. clang-format's documentation warns they can produce incorrect code because it lacks full semantic information. Build and run the tests after the first application, and read that diff.
- `InsertBraces` removes the "goto fail" class of bug: a second statement added under a brace-less `if` that silently runs unconditionally.
- Pin the clang-format **major version** in CI, the pre-commit hook, and the developer docs. Output changes between major versions; mixed versions produce formatting churn in every PR.

## Line Endings and Editor Settings

`LineEnding: LF` only covers files clang-format touches. Make git normalize everything:

```gitattributes
# .gitattributes
* text=auto eol=lf
*.bat text eol=crlf
*.png binary
```

```ini
# .editorconfig
root = true

[*]
end_of_line = lf
insert_final_newline = true
charset = utf-8

[*.{cpp,cc,cxx,hpp,hh,h}]
indent_style = space
indent_size = 4
```

A repository with CRLF files, mixed indentation, or a missing `.gitattributes` is a P3 finding; a diff where whole files change because of line endings is a P2 process finding (it hides the real change from review).

## Adopting Formatting

| Situation | Approach |
| --- | --- |
| New project or new directory | format everything from the first commit; CI checks all files |
| Legacy code, few long-lived branches | one reformat-only commit, then add it to `.git-blame-ignore-revs` |
| Legacy code, many long-lived branches or forks | format only changed lines (`clang-format-diff.py`, `git clang-format`) until branches drain, then do the one-time reformat |

```bash
# One-time reformat (its own commit, no other changes in it)
git ls-files '*.cpp' '*.cc' '*.hpp' '*.h' | xargs clang-format -i
git commit -am "style: apply clang-format"
git rev-parse HEAD >> .git-blame-ignore-revs   # commit this file
git config blame.ignoreRevsFile .git-blame-ignore-revs
```

Never mix a reformat into a behavior change; the reviewer cannot see the behavior change.

## CI and Pre-Commit Commands

```bash
# Whole repo (new projects): fails if any file is not formatted
git ls-files '*.cpp' '*.cc' '*.hpp' '*.h' | xargs clang-format --dry-run --Werror

# Changed lines only (legacy): non-zero exit when the diff needs formatting
git diff -U0 origin/main...HEAD -- '*.cpp' '*.hpp' '*.h' | clang-format-diff.py -p1

# Pre-commit: format only the staged lines
git clang-format --staged
```

`clang-format-diff.py` ships with LLVM (for Homebrew: `$(brew --prefix llvm)/share/clang/`). Exclude generated and vendored code with a `.clang-format-ignore` file or by scoping the file list; do not add `// clang-format off` blocks without a reason.

## clangd and the Compilation Database

An editor that cannot parse the code makes C++20/23 features look like errors, and developers learn to ignore red squiggles -- including real ones. `clang-tidy`, `clangd`, and `misc-include-cleaner` all depend on the same compilation database.

- Generate it: `set(CMAKE_EXPORT_COMPILE_COMMANDS ON)` in CMake (or `bear -- make` for Make projects).
- Point clangd at it when the build directory is not the source root:

```yaml
# .clangd
CompileFlags:
  CompilationDatabase: build
```

- Verify: `clangd --check=src/some_file.cpp` must report `All checks completed, 0 errors`. Without the database, clangd falls back to its default `-std` and reports errors such as `expected '(' for function-style cast` on `std::bit_cast` or `std::expected` -- the code is fine, the tooling is not.

## Review Questions

- Is there a checked-in `.clang-format`, and does CI enforce it (whole repo or changed lines)?
- Is the clang-format major version pinned?
- Do `.gitattributes` and `.editorconfig` pin line endings and indentation? Any CRLF files in a LF repo?
- Was any reformat mixed into a behavior change? Are reformat commits listed in `.git-blame-ignore-revs`?
- Does `clangd --check` parse a representative file with 0 errors? Is `compile_commands.json` generated?
- Any `// clang-format off` or `NOLINT` without a stated reason?
