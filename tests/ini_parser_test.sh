#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT
original_trap=$(trap -p EXIT)
source "$(dirname -- "${BASH_SOURCE[0]}")/../ini_parser.sh"

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

assert_equal() {
    if [[ $1 != "$2" ]]; then
        printf 'Expected %q, got %q\n' "$2" "$1" >&2
        fail "$3"
    fi
}

assert_equal "$(trap -p EXIT)" "$original_trap" 'sourcing preserves the caller EXIT trap'

config=$work_dir/config.ini
printf '%s\r\n' '  ; comment' 'global = original' '' ' [Server East] ' \
    '  # comment' 'empty=' 'value=first' 'deleted=old' '[Server East]' \
    'value=last' '[unused]' 'old=yes' > "$config"
printf '%s' 'last=line' >> "$config"
chmod 640 "$config"

declare -A ini_data=() reloaded=()
ini_parse "$config" ini_data
assert_equal "$(ini_get '' global ini_data)" original 'reads a global option'
assert_equal "$(ini_get 'Server East' value ini_data)" last 'last duplicate option wins'
assert_equal "$(ini_get 'Server East' empty ini_data)" '' 'reads an empty option'
assert_equal "$(ini_get unused last ini_data)" line 'reads the final line without a newline'
ini_has_option 'Server East' empty ini_data || fail 'finds an empty option'
if ini_has_option 'Server East' missing ini_data || ini_get 'Server East' missing ini_data 2>/dev/null; then
    fail 'distinguishes a missing option from an empty option'
fi

declare -A key=()
ini_set '' 'key with spaces' '-n' key
assert_equal "$(ini_get '' 'key with spaces' key)" '-n' 'returns values that look like shell options'
assert_equal "$(ini_list_options '' key)" 'key with spaces' 'lists global options'
ini_remove '' 'key with spaces' key
assert_equal "${#key[@]}" 0 'removing the last global option clears its index'
if ini_has_section '' key; then
    fail 'removes a global option'
fi
ini_set 'One Section' first yes key
ini_set 'One Section' second yes key
assert_equal "$(ini_list_sections key)" 'One Section' 'lists a section with spaces once'

printf 'valid=new\n==invalid\n' > "$work_dir/invalid.ini"
before=$(declare -p ini_data)
if ini_parse "$work_dir/invalid.ini" ini_data 2> "$work_dir/error"; then
    fail 'rejects an option without a name'
fi
assert_equal "$(declare -p ini_data)" "$before" 'a parse error leaves the array intact'
[[ $(< "$work_dir/error") == *invalid.ini:2:* ]] || fail 'reports the invalid line number'

ini_set '' new-global added ini_data
ini_set 'Server East' value 'changed=1' ini_data
ini_set 'Server East' new-option yes ini_data
ini_set 'New Section' empty '' ini_data
ini_remove 'Server East' deleted ini_data
ini_remove_section unused ini_data
before=$(declare -p ini_data)
ini_save "$config" ini_data
assert_equal "$(declare -p ini_data)" "$before" 'saving preserves the caller array'
assert_equal "$(stat -c '%a' -- "$config")" 640 'saving preserves file permissions'
printf '%s\r\n' '  ; comment' 'global = original' '' 'new-global=added' \
    ' [Server East] ' '  # comment' 'empty=' 'value=first' '[Server East]' \
    'value=changed=1' 'new-option=yes' '[New Section]' 'empty=' > "$work_dir/expected.ini"
cmp "$config" "$work_dir/expected.ini" || fail 'saving preserves comments, layout, and CRLF'
ini_parse "$config" reloaded
assert_equal "${#reloaded[@]}" "${#ini_data[@]}" 'round-trip retains values and index entries'
for index in "${!ini_data[@]}"; do
    [[ ${reloaded[$index]+set} ]] || fail "round-trip lost $index"
    assert_equal "${reloaded[$index]}" "${ini_data[$index]}" "round-trip preserves $index"
done

ini_save "$work_dir/new.ini" ini_data
reloaded=()
ini_parse "$work_dir/new.ini" reloaded
assert_equal "$(ini_get '' new-global reloaded)" added 'creates a file with global options'
assert_equal "$(ini_get 'New Section' empty reloaded)" '' 'writes new sections with empty options'
: > "$work_dir/empty.ini"
declare -A empty=()
ini_parse "$work_dir/empty.ini" empty
sections=$(ini_list_sections empty)
options=$(ini_list_options missing empty)
assert_equal "$sections" '' 'listing an empty configuration succeeds with nounset'
assert_equal "$options" '' 'listing a missing section succeeds with nounset'
ini_save "$work_dir/empty.ini" empty
assert_equal "${#empty[@]}" 0 'an empty file creates no index entries'
[[ ! -s $work_dir/empty.ini ]] || fail 'saves an empty file'

if (
    # ini_save calls this override to simulate a failed rename.
    # shellcheck disable=SC2317
    mv() { return 1; }
    ini_save "$config" ini_data
); then
    fail 'reports replacement failure'
fi
cmp "$config" "$work_dir/expected.ini" || fail 'replacement failure preserves the original file'
if compgen -G "$work_dir/.ini-parser.*" > /dev/null; then
    fail 'cleans up temporary files after save'
fi

# Check insertion order and list links after updates, removals and reinsertion.
declare -A indexed=()
printf '%s\n' '[First]' a=1 b=2 c=3 d=4 '[Empty]' '[Last]' z=9 '[First]' b=5 > "$work_dir/index.ini"
ini_parse "$work_dir/index.ini" indexed
assert_equal "$(ini_list_sections indexed)" 'First Empty Last' 'lists sections in first appearance order'
assert_equal "$(ini_list_options First indexed)" 'a b c d' 'duplicate keys retain their first position'
assert_equal "$(ini_get First b indexed)" 5 'duplicate key uses its last value'
ini_has_section Empty indexed || fail 'empty sections exist'
ini_save "$work_dir/index.ini" indexed
grep -Fxq '[Empty]' "$work_dir/index.ini" || fail 'saves an empty section'
ini_remove First b indexed
ini_remove First a indexed
ini_remove First d indexed
ini_set First b 6 indexed
ini_set First c 7 indexed
assert_equal "$(ini_list_options First indexed)" 'c b' 'unlink middle, head and tail, then append'
ini_remove_section Empty indexed
ini_remove_section Last indexed
ini_remove_section Last indexed
ini_set Last z 10 indexed
assert_equal "$(ini_list_sections indexed)" 'First Last' 'section deletion and reinsertion'
ini_save "$work_dir/ordered.ini" indexed
printf '%s\n' '[First]' c=7 b=6 '[Last]' z=10 > "$work_dir/ordered.expected"
cmp "$work_dir/ordered.ini" "$work_dir/ordered.expected" || fail 'new file follows insertion order'
ini_remove_section First indexed
ini_remove Last z indexed
assert_equal "${#indexed[@]}" 0 'removing all options leaves no stale index entries'

# Verify exact name matching even when the caller changes shell options.
(
    shopt -s nocasematch
    shopt -s assoc_expand_once 2>/dev/null || :
    options_before=$BASHOPTS
    ini_set Prod name abc indexed
    ini_set prod name def indexed
    ini_set 'a *' 'x] y' literal indexed
    ini_remove_section prod indexed
    ini_has_section Prod indexed || fail 'removal is case sensitive'
    ini_remove 'a *' 'x] y' indexed
    assert_equal "$(ini_list_sections indexed)" Prod 'literal section and option names'
    printf '[Prod]\nname=abc\n' > "$work_dir/case.ini"
    ini_set Prod name ABC indexed
    ini_save "$work_dir/case.ini" indexed
    grep -Fxq name=ABC "$work_dir/case.ini" || fail 'saves a case-only change'
    assert_equal "$BASHOPTS" "$options_before" 'preserves caller shell options'
)

ini_set Existing x 1 indexed
printf '%s\n' '[Added]' 'new=ok' '[Existing]' 'x=2' > "$work_dir/merge.ini"
ini_parse "$work_dir/merge.ini" indexed
assert_equal "$(ini_list_sections indexed)" 'Existing Added' 'parse merges into existing indexes'
assert_equal "$(ini_get Existing x indexed)" 2 'parse updates an existing key'
assert_equal "$(ini_list_options Existing indexed)" x 'merged keys occur only once'
assert_equal "$(ini_get 'Server East' value ini_data)" changed=1 'independent arrays retain their values'
printf '; edited separately\n' >> "$work_dir/merge.ini"
ini_set Existing y new indexed
ini_save "$work_dir/merge.ini" indexed
grep -Fxq '; edited separately' "$work_dir/merge.ini" || fail 'preserves comments added after parsing'
grep -Fxq 'y=new' "$work_dir/merge.ini" || fail 'appends to an existing section'

before=$(declare -p indexed)
for invalid in '' '#comment' ';comment' 'k=v' $'k\nb'; do
    if ini_set Added "$invalid" value indexed 2>/dev/null; then fail 'accepted invalid key'; fi
done
if ini_set Added name $'a\nb=2' indexed 2>/dev/null; then fail 'accepted multiline value'; fi
if ini_set Added name ' trim ' indexed 2>/dev/null; then fail 'accepted a value that would be trimmed'; fi
assert_equal "$(declare -p indexed)" "$before" 'invalid keys and values leave indexes intact'
declare -A unindexed=(["[s]key"]=value)
if ini_save "$work_dir/merge.ini" unindexed 2>/dev/null; then fail 'saved an unindexed array'; fi
assert_equal "${unindexed["[s]key"]}" value 'a failed save preserves the input array'
grep -Fxq 'y=new' "$work_dir/merge.ini" || fail 'unindexed save damaged the destination'
ln -s "$work_dir/merge.ini" "$work_dir/link.ini"
if ini_save "$work_dir/link.ini" indexed 2>/dev/null; then fail 'replaced a symbolic link'; fi
[[ -L $work_dir/link.ini ]] || fail 'symbolic link remains intact'

printf 'INI parser tests passed.\n'
