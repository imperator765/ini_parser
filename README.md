<!-- SPDX-License-Identifier: Apache-2.0 -->

# ini_parser.sh

Read, edit, and save INI files from Bash. When you update an existing file,
the library preserves comments, blank lines, and the formatting of unchanged entries.

Requires Bash 4.3 or later. Saving files also requires GNU coreutils.

## Quick start

Run this example from the repository root with an existing `app.ini`.
It sets the port to `8080`, prints the new value, and saves the change.

```bash
source ./ini_parser.sh
declare -A config=()
ini_parse ./app.ini config || exit 1
ini_set server port 8080 config || exit 1
ini_get server port config
ini_save ./app.ini config || exit 1
```

To create a new file, skip `ini_parse` and save to a new path.

## API

In these examples, `config` is the name of an associative array created with
`declare -A config=()`. The list functions accept an optional output array.
Use an empty section name for global options, as in `ini_get '' version config`.

| Example | Behavior |
| --- | --- |
| `ini_parse app.ini config` | Merge entries into the array. A syntax error leaves the array unchanged. |
| `ini_reload app.ini config` | Replace all settings with the contents of the file after validation. |
| `ini_get server port config` | Print the value. Return status 1 if the option is missing. |
| `ini_set server port 8080 config` | Add or update an option. |
| `ini_has_section server config` | Succeed if the section exists, even if it is empty. |
| `ini_has_option server port config` | Succeed if the option exists, even if its value is empty. |
| `ini_list_sections config` | Print section names in insertion order. |
| `ini_list_sections config sections` | Store each section name in a separate element of `sections`. |
| `ini_list_options server config` | Print option names in insertion order for the given section. |
| `ini_list_options server config options` | Store each option name in a separate element of `options`. |
| `ini_remove server port config` | Remove an option. Removing the last option also removes its section. |
| `ini_remove_section server config` | Remove the section and all its options. |
| `ini_save app.ini config` | Write to a temporary file in the destination directory, then replace the destination. |

The array holds both settings and indexes. Its element count includes index
entries. Use the functions above to change individual settings so the indexes
stay in sync. To clear all settings and indexes, use `config=()`. The library
reserves variable names starting with `__ini_`.

### Merge or reload

Use `ini_parse` to layer settings. A later file overrides matching keys and
keeps earlier keys that the later file omits. Use `ini_reload` to start fresh
from a single file. It drops removed keys and sections, including unsaved
changes, and uses the file's order. Reloading an empty file clears the array.
Both functions return status 1 for a missing file or a syntax error and leave
the previous settings intact.

```bash
ini_parse defaults.ini config || exit 1
ini_parse local.ini config || exit 1

# Discard the local overrides and read the defaults again.
ini_reload defaults.ini config || exit 1
```

### Iterate over names

Without an output array, both list functions print space-separated names.
For scripts, pass a separate indexed array to preserve names such as
`Server East` and the empty string used for global options. Iterating over
the indexes also works with empty arrays under Bash 4.3 with `set -u`.

```bash
declare -a sections=() options=()
ini_list_sections config sections || exit 1
for i in "${!sections[@]}"; do
    section=${sections[i]}
    ini_list_options "$section" config options || exit 1
    for j in "${!options[@]}"; do
        printf '[%s] %s\n' "$section" "${options[j]}"
    done
done
```

Array output replaces previous elements in insertion order and prints nothing.
An empty list, including a missing section, clears the output array and succeeds.
An invalid output array returns status 1.

## File format and saving

- Section and option names are case-sensitive.
- The parser skips blank lines and lines whose first nonblank character is
  `#` or `;`. These characters are literal within a value.
- The first `=` separates the key from its value. The parser trims spaces
  and tabs around both. `ini_set` rejects input that would change on reload,
  including multiline values and values with leading or trailing whitespace.
- Duplicate keys keep their first position and take their last value.
  Saving an update changes only the last definition. Removing a key deletes
  every definition in that section.
- `ini_save` reads the destination at save time to preserve its layout.
  A new file contains only the settings. Saving to a symbolic link fails.

## Indexes and performance

The array stores a doubly linked list of sections and a separate list of
options for each section. Assuming average constant-time hash lookups,
existence checks and individual option reads, updates, and removals take
O(1) on average. Listing sections takes O(S) for S sections. Listing a
section's options or removing that section takes O(K) for K options in it.

Building the indexes costs memory and parsing time. Each save parses the
destination once and discards the temporary line index when it finishes.

## Tests

```bash
bash tests/ini_parser_test.sh
```

See [Contributing](CONTRIBUTING.md) for local checks and pull request guidelines.

## License

Licensed under the [Apache License, Version 2.0](LICENSE).
