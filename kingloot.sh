#!/usr/bin/env bash

set -uo pipefail

KINGLOOT_DIR="${HOME}/.kingloot"
GTFOBINS_DIR="${KINGLOOT_DIR}/gtfobins"
GTFOBINS_SUBDIR="_gtfobins"
GTFOBINS_REPO="https://github.com/GTFOBins/GTFOBins.github.io.git"
PARSE_PY="${KINGLOOT_DIR}/parse.py"
PARSE_VERSION="v2"

RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[1;33m'
CYAN=$'\033[0;36m'
BOLD=$'\033[1m'
RESET=$'\033[0m'

die()  { echo -e "${RED}[!] $*${RESET}" >&2; exit 1; }
info() { echo -e "${CYAN}[*] $*${RESET}"; }
ok()   { echo -e "${GREEN}[+] $*${RESET}"; }
warn() { echo -e "${YELLOW}[-] $*${RESET}"; }

ensure_db() {
    if [[ ! -d "${GTFOBINS_DIR}/${GTFOBINS_SUBDIR}" ]]; then
        die "GTFOBins database not found. Run 'kingloot -u' first."
    fi
    write_parser
}

ensure_python() {
    command -v python3 >/dev/null 2>&1 \
        || die "python3 is required. Install it with 'sudo apt install python3'."
    if ! python3 -c "import yaml" >/dev/null 2>&1; then
        die "PyYAML is required. Install it with one of:
    sudo apt install python3-yaml
    pip3 install --user pyyaml
  (or on newer distros: pip3 install pyyaml --break-system-packages)"
    fi
}

write_parser() {
    mkdir -p "${KINGLOOT_DIR}"
    if [[ -f "${PARSE_PY}" ]] && grep -q "PARSE_VERSION_TAG = \"${PARSE_VERSION}\"" "${PARSE_PY}" 2>/dev/null; then
        return 0
    fi
    cat > "${PARSE_PY}" << 'PYEOF'
import sys, os, yaml

PARSE_VERSION_TAG = "v2"

def load(base, binary):
    path = os.path.join(base, binary)
    if not os.path.isfile(path):
        return None
    try:
        with open(path) as f:
            return yaml.safe_load(f)
    except Exception:
        return None

def iter_techniques(data):
    functions = (data or {}).get('functions') or {}
    for ftype, entries in functions.items():
        for entry in entries or []:
            yield ftype, entry

def effective(entry, ctx_name):
    contexts = entry.get('contexts') or {}
    ctx_val = contexts.get(ctx_name)
    code = entry.get('code')
    comment = entry.get('comment')
    if isinstance(ctx_val, dict):
        code = ctx_val.get('code', code)
        comment = ctx_val.get('comment', comment)
    return code, comment

def cmd_show(base, binary, filt):
    data = load(base, binary)
    if data is None:
        print('NOTFOUND'); return 1
    printed = False
    for ftype, entry in iter_techniques(data):
        contexts = entry.get('contexts') or {}
        names = list(contexts.keys())
        target = [filt] if filt else names
        for ctx_name in target:
            if ctx_name not in contexts:
                continue
            code, comment = effective(entry, ctx_name)
            if not code and not comment:
                continue
            print(f"\n## {ftype} [{ctx_name}]")
            if code:
                print(code.strip())
            if comment:
                print(f"# {comment.strip()}")
            printed = True
    if not printed:
        print('NOTFOUND'); return 1
    return 0

def cmd_contexts(base, binary):
    data = load(base, binary)
    if data is None:
        return 1
    ctxs = set()
    for ftype, entry in iter_techniques(data):
        ctxs.update((entry.get('contexts') or {}).keys())
    print(','.join(sorted(ctxs)))
    return 0

def cmd_dump(base):
    try:
        names = sorted(os.listdir(base))
    except OSError:
        return 1
    for name in names:
        path = os.path.join(base, name)
        if not os.path.isfile(path):
            continue
        data = load(base, name)
        if data is None:
            continue
        ctxs = set()
        for ftype, entry in iter_techniques(data):
            ctxs.update((entry.get('contexts') or {}).keys())
        if ctxs:
            print(f"{name}\t{','.join(sorted(ctxs))}")
    return 0

if __name__ == '__main__':
    cmd = sys.argv[1]
    base = sys.argv[2] if len(sys.argv) > 2 else ''
    binary = sys.argv[3] if len(sys.argv) > 3 else None
    filt = sys.argv[4] if len(sys.argv) > 4 and sys.argv[4] else None
    if cmd == 'show':
        sys.exit(cmd_show(base, binary, filt))
    elif cmd == 'contexts':
        sys.exit(cmd_contexts(base, binary))
    elif cmd == 'dump':
        sys.exit(cmd_dump(base))
    else:
        print('UNKNOWN CMD'); sys.exit(1)
PYEOF
}

cmd_update() {
    mkdir -p "${KINGLOOT_DIR}"
    if [[ -d "${GTFOBINS_DIR}/.git" ]]; then
        info "Updating existing GTFOBins database..."
        git -C "${GTFOBINS_DIR}" pull --quiet || die "git pull failed. Check your connection."
    else
        info "Cloning GTFOBins database (first run)..."
        git clone --quiet --depth 1 "${GTFOBINS_REPO}" "${GTFOBINS_DIR}" \
            || die "git clone failed. Check your connection."
    fi
    write_parser
    ensure_python
    local count
    count=$(find "${GTFOBINS_DIR}/${GTFOBINS_SUBDIR}" -maxdepth 1 -type f 2>/dev/null | wc -l)
    ok "Database ready: ${count} binaries indexed."
}

find_entries() {
    local filter="${1:-}"
    find "${GTFOBINS_DIR}/${GTFOBINS_SUBDIR}" -maxdepth 1 -type f 2>/dev/null \
        | sed 's#.*/##' \
        | grep -i -- "${filter}" \
        | sort
}

cmd_list() {
    ensure_db
    local filter="${1:-}"
    local results
    results=$(find_entries "${filter}")
    if [[ -z "${results}" ]]; then
        warn "No binaries matched '${filter}'."
        return 1
    fi
    echo -e "${BOLD}Matching binaries:${RESET}"
    echo "${results}" | sed 's/^/  - /'
}

colorize_show() {
    sed "s/^## .*/${BOLD}${CYAN}&${RESET}/"
}

cmd_show() {
    ensure_db
    ensure_python
    local binary="${1:-}" ctx="${2:-}"
    [[ -z "$binary" ]] && die "Usage: kingloot -s <binary> [context]"
    if [[ ! -f "${GTFOBINS_DIR}/${GTFOBINS_SUBDIR}/${binary}" ]]; then
        local close
        close=$(find_entries "$binary")
        if [[ -n "$close" ]]; then
            warn "No exact match for '${binary}'. Closest matches:"
            echo "$close" | sed 's/^/  - /'
        else
            warn "No match for '${binary}' in the GTFOBins database."
        fi
        return 1
    fi
    local out
    out=$(python3 "${PARSE_PY}" show "${GTFOBINS_DIR}/${GTFOBINS_SUBDIR}" "${binary}" "${ctx}")
    if [[ "$out" == "NOTFOUND" ]]; then
        warn "No matching context '${ctx}' for '${binary}'. Available contexts:"
        python3 "${PARSE_PY}" contexts "${GTFOBINS_DIR}/${GTFOBINS_SUBDIR}" "${binary}"
        return 1
    fi
    echo "$out" | colorize_show
}

cmd_enum() {
    ensure_db
    ensure_python
    info "Enumerating SUID binaries, sudo rights, and capabilities on this host..."

    local suid_bins sudo_out cap_bins
    suid_bins=$(find / -xdev -perm -4000 -type f 2>/dev/null \
        | xargs -r -n1 basename 2>/dev/null | sort -u)
    sudo_out=$(sudo -ln 2>/dev/null)
    cap_bins=$(getcap -r / 2>/dev/null | awk '{print $1}' \
        | xargs -r -n1 basename 2>/dev/null | sort -u)

    local -A CTX_MAP=()
    while IFS=$'\t' read -r bin ctxs; do
        [[ -z "$bin" ]] && continue
        CTX_MAP["$bin"]="$ctxs"
    done < <(python3 "${PARSE_PY}" dump "${GTFOBINS_DIR}/${GTFOBINS_SUBDIR}" 2>/dev/null)

    resolve_bin() {
        local candidate="$1" i
        for i in 1 2 3 4; do
            if [[ -n "${CTX_MAP[$candidate]+x}" ]]; then
                echo "$candidate"; return 0
            fi
            if   [[ "$candidate" =~ ^(.+)\.[0-9]+$    ]]; then
                candidate="${BASH_REMATCH[1]}"
            elif [[ "$candidate" =~ ^(.+)[_-][0-9]+$  ]]; then
                candidate="${BASH_REMATCH[1]}"
            elif [[ "$candidate" =~ ^(.+[^0-9])[0-9]+$ ]]; then
                candidate="${BASH_REMATCH[1]}"
            else
                return 1
            fi
        done
        return 1
    }

    has_context() {
        local bin="$1" ctx="$2" resolved
        resolved=$(resolve_bin "$bin") || return 1
        [[ ",${CTX_MAP[$resolved]}," == *",$ctx,"* ]]
    }

    if [[ -z "$cap_bins" ]] && [[ "$(id -u)" -ne 0 ]]; then
        warn "getcap returned nothing (running as non-root; results may be partial)."
    fi

    echo
    echo -e "${BOLD}=== Cross-referencing against GTFOBins ===${RESET}"
    local any_found=0

    if [[ -n "$suid_bins" ]]; then
        echo -e "\n${BOLD}[SUID binaries with known GTFOBins entries]${RESET}"
        while IFS= read -r bin; do
            [[ -z "$bin" ]] && continue
            if has_context "$bin" "suid"; then
                local r; r=$(resolve_bin "$bin")
                echo -e "  ${GREEN}[+] ${bin}${RESET}  (run: kingloot -s ${r} suid)"
                any_found=1
            fi
        done <<< "$suid_bins"
    fi

    if [[ -n "$sudo_out" ]]; then
        echo -e "\n${BOLD}[Sudo rights with known GTFOBins entries]${RESET}"
        local sudo_hits=0 bin
        for bin in "${!CTX_MAP[@]}"; do
            if grep -qFw -- "$bin" <<< "$sudo_out"; then
                if [[ ",${CTX_MAP[$bin]}," == *",sudo,"* ]]; then
                    echo -e "  ${GREEN}[+] ${bin}${RESET}  (run: kingloot -s ${bin} sudo)"
                    any_found=1; sudo_hits=1
                fi
            fi
        done
        if [[ "$sudo_hits" -eq 0 ]]; then
            warn "No GTFOBins matches in 'sudo -ln' output."
        fi
    else
        echo -e "\n${BOLD}[Sudo rights]${RESET}"
        warn "sudo -ln returned nothing (a password is likely required)."
        warn "If you know the password, run 'sudo -l' manually and re-check with 'kingloot -s <bin> sudo'."
    fi

    if [[ -n "$cap_bins" ]]; then
        echo -e "\n${BOLD}[Binaries with capabilities set + known GTFOBins entries]${RESET}"
        while IFS= read -r bin; do
            [[ -z "$bin" ]] && continue
            if has_context "$bin" "capabilities"; then
                local r; r=$(resolve_bin "$bin")
                echo -e "  ${GREEN}[+] ${bin}${RESET}  (run: kingloot -s ${r} capabilities)"
                any_found=1
            fi
        done <<< "$cap_bins"
    fi

    echo
    if [[ "$any_found" -eq 0 ]]; then
        warn "No SUID/sudo/capability binaries with known GTFOBins exploits were found."
    else
        ok "Done. Use 'kingloot -s <binary> <context>' to grab a payload."
    fi
}

cmd_help() {
    cat << EOF
${BOLD}kingloot v1.1.2${RESET} - local GTFOBins lookup + privesc enumeration

  kingloot -u                 Download/update the local GTFOBins database
  kingloot -l [filter]        List known binaries (optional filter)
  kingloot -s <binary> [ctx]  Show techniques for a binary (optional context:
                               sudo/suid/capabilities/unprivileged/...)
  kingloot -e                 Enumerate this host and cross-reference GTFOBins
  kingloot -h                 Show this help

Requires: git, python3, python3-yaml

Examples:
  kingloot -u
  kingloot -l find
  kingloot -s find           # show every technique
  kingloot -s find sudo      # show just the sudo technique(s)
  kingloot -e
EOF
}

main() {
    local opt="${1:-}"
    case "$opt" in
        -u) cmd_update ;;
        -l) shift; cmd_list "${1:-}" ;;
        -s) shift; cmd_show "${1:-}" "${2:-}" ;;
        -e) cmd_enum ;;
        -h|--help|"") cmd_help ;;
        *) die "Unknown option '$opt'. Run 'kingloot -h' for usage." ;;
    esac
}

main "$@"
