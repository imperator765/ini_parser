#!/bin/bash
# SPDX-License-Identifier: Apache-2.0

# Requires Bash 4.3 or later. Pass the name of an empty associative array
# declared with declare -A. Use the API to keep values and indexes in sync.
# The library reserves the __ini_ prefix for internal variables.
# Use an empty section name for global options.

# Set the caller's __ini_type, __ini_field and __ini_value as applicable.
__ini_decode_line() {
    local __ini_text=${1%$'\r'}
    __ini_text=${__ini_text#"${__ini_text%%[![:blank:]]*}"}
    __ini_text=${__ini_text%"${__ini_text##*[![:blank:]]}"}

    case $__ini_text in
        ''|\;*|\#*)
            __ini_type=ignored
            ;;
        \[*\])
            __ini_type=section
            __ini_field=$__ini_text
            local __ini_name=${__ini_text:1:-1}
            if [[ $__ini_name == *'['* || $__ini_name == *']'* ]]; then
                __ini_type=invalid
            fi
            ;;
        [!=]*=*)
            __ini_type=option
            __ini_field=${__ini_text%%=*}
            __ini_field=${__ini_field%"${__ini_field##*[![:blank:]]}"}
            __ini_value=${__ini_text#*=}
            __ini_value=${__ini_value#"${__ini_value%%[![:blank:]]*}"}
            ;;
        *)
            __ini_type=invalid
            ;;
    esac
}

# The array stores values under [section]option alongside the list indexes.
# An empty parent owns the section list. Each [section] owns its option list.
# Every node has a prev entry, even at the head, so it doubles as a membership test.
# These helpers share the caller's __ini_data nameref.
__ini_append() {
    local __ini_tail=${__ini_data[tail:$1]-}
    if [[ -n $__ini_tail ]]; then
        __ini_data["next:$__ini_tail"]=$2
    else
        __ini_data["head:$1"]=$2
    fi
    __ini_data["prev:$2"]=$__ini_tail
    __ini_data["next:$2"]=''
    __ini_data["tail:$1"]=$2
}

# In Bash 5.1, assoc_expand_once prevents unset from expanding the subscript variable.
__ini_erase() {
    local __ini_key __ini_restore=0
    if [[ :$BASHOPTS: == *:assoc_expand_once:* ]]; then
        shopt -u assoc_expand_once
        __ini_restore=1
    fi
    for __ini_key in "$@"; do
        unset -v '__ini_data[$__ini_key]'
    done
    if (( __ini_restore )); then shopt -s assoc_expand_once; fi
}

__ini_unlink() {
    local __ini_prev=${__ini_data[prev:$2]} __ini_next=${__ini_data[next:$2]}
    if [[ -z $__ini_prev && -z $__ini_next ]]; then
        __ini_erase "head:$1" "tail:$1" "prev:$2" "next:$2"
        return
    fi
    if [[ -n $__ini_prev ]]; then
        __ini_data["next:$__ini_prev"]=$__ini_next
    else
        __ini_data["head:$1"]=$__ini_next
    fi
    if [[ -n $__ini_next ]]; then
        __ini_data["prev:$__ini_next"]=$__ini_prev
    else
        __ini_data["tail:$1"]=$__ini_prev
    fi
    __ini_erase "prev:$2" "next:$2"
}

# $1 includes the section brackets. An empty $2 registers only the section.
__ini_put() {
    if [[ ! ${__ini_data[prev:$1]+set} ]]; then
        __ini_append '' "$1"
    fi
    if [[ -n $2 ]]; then
        if [[ ! ${__ini_data[prev:$1$2]+set} ]]; then
            __ini_append "$1" "$1$2"
        fi
        __ini_data[$1$2]=$3
    fi
}

# Check the destination before clearing it. Use a case-sensitive test for
# the array attribute even when the caller has enabled nocasematch.
__ini_check_array() {
    local __ini_decl
    if [[ -z $1 || $1 == __ini_* || $1 == *[!a-zA-Z0-9_]* ]] ||
       ! __ini_decl=$(declare -p -- "$1" 2>/dev/null) ||
       [ "${__ini_decl%%=*}" != "declare -$2 $1" ]; then
        printf 'Error: Expected an array declared with declare -%s.\n' "$2" >&2
        return 1
    fi
}

# Merge settings into the caller's configuration.
ini_parse() {
    __ini_read "$1" "$2" merge
}

# Replace the configuration only after the entire file passes validation.
ini_reload() {
    __ini_check_array "$2" A || return 1
    __ini_read "$1" "$2" replace
}

__ini_read() {
    local __ini_file=$1
    # The argument names an associative array in the caller.
    # shellcheck disable=SC2178
    local -n __ini_data=$2
    if [[ ! -f $__ini_file ]]; then
        printf "Error: File '%s' not found.\n" "$__ini_file" >&2
        return 1
    fi

    local __ini_line __ini_type __ini_field __ini_value __ini_pos __ini_section='[]'
    local __ini_number=0
    local -a __ini_fields=() __ini_values=()
    while IFS= read -r __ini_line || [[ -n $__ini_line ]]; do
        __ini_number=$((__ini_number + 1))
        __ini_decode_line "$__ini_line"
        case $__ini_type in
            section) __ini_fields[__ini_number]=$__ini_field ;;
            option)
                __ini_fields[__ini_number]=$__ini_field
                __ini_values[__ini_number]=$__ini_value
                ;;
            invalid)
                printf 'Error: Invalid line at %s:%d: %s\n' "$__ini_file" "$__ini_number" "$__ini_line" >&2
                return 1
                ;;
        esac
    done < "$__ini_file" || return 1

    if [[ $3 == replace ]]; then
        __ini_data=()
    fi
    for __ini_pos in "${!__ini_fields[@]}"; do
        if [[ ${__ini_values[__ini_pos]+set} ]]; then
            __ini_put "$__ini_section" "${__ini_fields[__ini_pos]}" "${__ini_values[__ini_pos]}"
        else
            __ini_section=${__ini_fields[__ini_pos]}
            __ini_put "$__ini_section" '' ''
        fi
    done
}

ini_get() {
    # The argument names an associative array in the caller.
    # shellcheck disable=SC2178
    local -n __ini_data=$3
    local __ini_index="[$1]$2"
    if [[ $1 == *'['* || $1 == *']'* || ! ${__ini_data[$__ini_index]+set} ]]; then
        printf "Error: Section '%s' or option '%s' not found.\n" "$1" "$2" >&2
        return 1
    fi
    printf '%s\n' "${__ini_data[$__ini_index]}"
}

ini_set() {
    local -n __ini_data=$4
    local __ini_type __ini_field __ini_value
    if [[ $1 == *'['* || $1 == *']'* || $1 == *$'\n'* || $1 == *$'\r'* ]]; then
        printf 'Error: Invalid section name.\n' >&2
        return 1
    fi
    # Accept only keys and values that survive a save and reload unchanged.
    __ini_decode_line "$2=$3"
    if [[ $2$3 == *$'\n'* || $2$3 == *$'\r'* || $__ini_type != option ||
          $__ini_field != "$2" || $__ini_value != "$3" ]]; then
        printf 'Error: Option or value cannot be represented in INI format.\n' >&2
        return 1
    fi
    __ini_put "[$1]" "$2" "$3"
}

ini_remove() {
    local -n __ini_data=$3
    local __ini_section="[$1]" __ini_index="[$1]$2"
    if [[ -z $2 || $1 == *'['* || $1 == *']'* ]]; then
        printf 'Error: Invalid section or option name.\n' >&2
        return 1
    fi
    [[ ${__ini_data[prev:$__ini_index]+set} ]] || return 0
    __ini_unlink "$__ini_section" "$__ini_index"
    __ini_erase "$__ini_index"
    if [[ ! ${__ini_data[head:$__ini_section]+set} ]]; then
        __ini_unlink '' "$__ini_section"
    fi
}

ini_remove_section() {
    local -n __ini_data=$2
    local __ini_section="[$1]" __ini_index __ini_next
    [[ $1 != *'['* && $1 != *']'* ]] || return 1
    [[ ${__ini_data[prev:$__ini_section]+set} ]] || return 0
    __ini_index=${__ini_data[head:$__ini_section]-}
    while [[ -n $__ini_index ]]; do
        __ini_next=${__ini_data[next:$__ini_index]-}
        __ini_erase "$__ini_index" "prev:$__ini_index" "next:$__ini_index"
        __ini_index=$__ini_next
    done
    __ini_erase "head:$__ini_section" "tail:$__ini_section"
    __ini_unlink '' "$__ini_section"
}

ini_list_options() {
    __ini_list "[$1]" "${@:2}"
}

ini_list_sections() {
    __ini_list '' "$@"
}

# An optional indexed array receives each name as a separate element.
# Otherwise collect names locally for the original space-separated output.
__ini_list() {
    local -n __ini_data=$2
    local __ini_node=${__ini_data[head:$1]-}
    local -a __ini_names=()
    if (( $# > 2 )); then
        (( $# == 3 )) || return 1
        __ini_check_array "$3" a || return 1
    fi
    local -n __ini_result=${3-__ini_names}
    __ini_result=()
    while [[ -n $__ini_node ]]; do
        if [[ -n $1 ]]; then
            __ini_result+=("${__ini_node#*\]}")
        else
            __ini_result+=("${__ini_node:1:-1}")
        fi
        __ini_node=${__ini_data[next:$__ini_node]-}
    done
    if (( $# == 2 )); then
        local IFS=' '
        printf '%s\n' "${__ini_names[*]-}"
    fi
}

ini_has_section() {
    local -n __ini_data=$2
    local __ini_section="[$1]"
    [[ $1 != *'['* && $1 != *']'* && ${__ini_data[prev:$__ini_section]+set} ]]
}

ini_has_option() {
    local -n __ini_data=$3
    local __ini_index="[$1]$2"
    [[ $1 != *'['* && $1 != *']'* && ${__ini_data[$__ini_index]+set} ]]
}

# Scan the destination once to map lines to nodes and options to their last line.
# An entry in __ini_original identifies an option even when its value is empty.
__ini_index_lines() {
    local __ini_pos __ini_type __ini_field __ini_value __ini_section='[]'
    for __ini_pos in "${!__ini_lines[@]}"; do
        __ini_decode_line "${__ini_lines[__ini_pos]}"
        case $__ini_type in
            section)
                __ini_end[$__ini_section]=$((__ini_pos - 1))
                __ini_section=$__ini_field
                __ini_nodes[__ini_pos]=$__ini_section
                ;;
            option)
                __ini_nodes[__ini_pos]=$__ini_section$__ini_field
                __ini_original[__ini_pos]=$__ini_value
                __ini_last_line[$__ini_section$__ini_field]=$__ini_pos
                ;;
        esac
    done
    __ini_end[$__ini_section]=$((${#__ini_lines[@]} - 1))
}

# Append missing keys at the end of an existing section or after a new header.
__ini_write_additions() {
    local __ini_index=${__ini_data[head:$1]-}
    while [[ -n $__ini_index ]]; do
        if [[ ! ${__ini_last_line[$__ini_index]+set} ]]; then
            printf '%s=%s%s' "${__ini_index#*\]}" "${__ini_data[$__ini_index]}" "$__ini_newline" || return 1
        fi
        __ini_index=${__ini_data[next:$__ini_index]-}
    done
}

__ini_render() {
    local __ini_section='[]' __ini_pos __ini_line __ini_index __ini_cr
    if [[ ${__ini_end[$__ini_section]} == -1 ]]; then
        if [[ ${__ini_data[prev:$__ini_section]+set} && ! ${__ini_data[head:$__ini_section]+set} ]]; then
            printf '[]%s' "$__ini_newline" || return 1
        fi
        __ini_write_additions "$__ini_section" || return 1
    fi
    for __ini_pos in "${!__ini_lines[@]}"; do
        __ini_line=${__ini_lines[__ini_pos]}
        __ini_index=${__ini_nodes[__ini_pos]-}
        if [[ ${__ini_original[__ini_pos]+set} ]]; then
            if [[ ${__ini_data[$__ini_index]+set} ]]; then
                if [[ ${__ini_last_line[$__ini_index]} == "$__ini_pos" &&
                      ${__ini_data[$__ini_index]} != "${__ini_original[__ini_pos]}" ]]; then
                    __ini_cr=''
                    if [[ $__ini_line == *$'\r' ]]; then __ini_cr=$'\r'; fi
                    __ini_line="${__ini_index#*\]}=${__ini_data[$__ini_index]}$__ini_cr"
                fi
                printf '%s\n' "$__ini_line" || return 1
            fi
        elif [[ -n $__ini_index ]]; then
            __ini_section=$__ini_index
            if [[ ${__ini_data[prev:$__ini_section]+set} ]]; then
                printf '%s\n' "$__ini_line" || return 1
            fi
        else
            printf '%s\n' "$__ini_line" || return 1
        fi
        if [[ ${__ini_end[$__ini_section]} == "$__ini_pos" ]]; then
            __ini_write_additions "$__ini_section" || return 1
        fi
    done

    __ini_section=${__ini_data[head:]-}
    while [[ -n $__ini_section ]]; do
        if [[ ! ${__ini_end[$__ini_section]+set} ]]; then
            printf '%s%s' "$__ini_section" "$__ini_newline" || return 1
            __ini_write_additions "$__ini_section" || return 1
        fi
        __ini_section=${__ini_data[next:$__ini_section]-}
    done
}

# Use the destination file as a template. Saving requires GNU coreutils.
ini_save() (
    local __ini_file=$1
    local -n __ini_data=$2
    local -a __ini_lines=() __ini_nodes=() __ini_original=()
    local -A __ini_last_line=() __ini_end=()
    local __ini_newline=$'\n'
    shopt -u nocasematch
    if [[ ! ${__ini_data[head:]+set} && ${#__ini_data[@]} != 0 ]]; then
        printf 'Error: Missing INI index. Initialize the array with ini_parse or ini_set.\n' >&2
        return 1
    fi
    if [[ -L $__ini_file || ( -e $__ini_file && ! -f $__ini_file ) ]]; then
        printf "Error: '%s' is a symlink or not a regular file.\n" "$__ini_file" >&2
        return 1
    fi
    if [[ -f $__ini_file ]]; then
        mapfile -t __ini_lines < "$__ini_file" || return 1
        if [[ ${__ini_lines[0]-} == *$'\r' ]]; then
            __ini_newline=$'\r\n'
        fi
    fi
    __ini_index_lines || return 1

    local __ini_dir=. __ini_temp
    if [[ $__ini_file == */* ]]; then
        __ini_dir=${__ini_file%/*}
    fi
    __ini_temp=$(mktemp -- "$__ini_dir/.ini-parser.XXXXXX") || return 1
    trap 'rm -f -- "$__ini_temp"' EXIT
    __ini_render > "$__ini_temp" || return 1
    if [[ -f $__ini_file ]]; then
        chmod --reference="$__ini_file" -- "$__ini_temp" || return 1
    fi
    mv -fT -- "$__ini_temp" "$__ini_file"
)
