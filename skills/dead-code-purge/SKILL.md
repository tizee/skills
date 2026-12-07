---
name: dead-code-purge
description: "Find and delete everything in the codebase with no live path from a real entry point, using whole-program reachability analysis and behavior-preserving verification. Use for /dead-code-purge."
disable-model-invocation: true
---

Before deleting anything, stop at one checkpoint and wait for confirmation. Show:

- The entry points you treat as roots, each with a `file_path:line_number` anchor. Include binaries, exported or public APIs, CLI commands, HTTP routes, build scripts, plugin or reflection targets, and anything that config loads by name.
- Tests are not roots. Code that only tests reach is dead, and its tests go with it. List these test deletions separately, because they shrink the baseline.
- The baseline you will record: the exact test and output commands.
- How you will run the reachability analysis (tool or method).

Ask the user to add, remove, or approve roots. Do not delete code until the user confirms. After confirmation, do the task below.

Find and delete everything in this codebase that has no live path from a real entry point. That covers dead code, unused dependencies, flags that never change, duplicate helpers, and unused config, assets and strings. Aim for a big cut, at least 15% of the code. Find what's dead with whole-program reachability analysis, the way a linker drops unused code. Prove that behavior didn't change by recording the test and output results before you start and checking they still match after each deletion. Finish with a before/after table of lines, files, dependencies and build size, and a list of anything that looks dead but has to stay, with the reason for each. If you can't reach 15%, say why and give the number you actually reached.
