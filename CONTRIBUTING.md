<!-- SPDX-License-Identifier: Apache-2.0 -->

# Contributing

Start a topic branch from the latest `main` and open a pull request against
`main`. Describe the behavior you changed and how you tested it. Resolve
review conversations and wait for all required checks before merging.
An approving review is optional so a sole maintainer can merge a passing PR.
Direct pushes, force pushes, and deletion of `main` are blocked.

## Library conventions

- Keep public functions compatible with Bash 4.3 and callers that use
  `set -euo pipefail`. Preserve the caller's traps and shell options.
- Use the `__ini_` prefix for library internals. Keep public function
  signatures and return statuses documented in the README.
- Add regression tests for behavior changes. For file edits, check both the
  saved text and the values after reloading. Use temporary files in tests.
- Write documentation, comments, and diagnostics in English.

## Local checks

Run these commands from the repository root with GNU coreutils and ShellCheck
installed.

```bash
shellcheck -x -P SCRIPTDIR ini_parser.sh tests/*.sh
bash -n ini_parser.sh
bash -n tests/ini_parser_test.sh
bash tests/ini_parser_test.sh
bash -O nocasematch tests/ini_parser_test.sh
```

CI runs ShellCheck and tests on Bash 4.3.30, Bash 5.3, and the system Bash
on Ubuntu 24.04. It runs on pull requests targeting `main` and on pushes to
`main`. When changing job names, update the required checks in the
[main ruleset](https://github.com/imperator765/ini_parser/rules/30607334)
after the new checks have run.
