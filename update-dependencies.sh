#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
APP_DIR=$(cd -- "${SCRIPT_DIR}/../.." && pwd)
CPP_ROOT=$(cd -- "${APP_DIR}/../../.." && pwd)

usage() {
    cat <<EOF
Uso:
  $0
  $0 --help

Senza opzioni, controlla dpplib, dwebsocket, dpplibmcu e raywui nelle
directory cpp/lib e cpp/lib-mcu, relative alla posizione di Goldlake.

Per ogni repository aggiorna i riferimenti remoti e segnala le azioni
necessarie. Esegue un pull fast-forward solo se il remoto è avanti e il
checkout locale è pulito. Non crea commit, non esegue push e non unisce
branch divergenti.

Se ci sono commit locali da pubblicare, modifiche non committate o branch
divergenti, li segnala per la gestione manuale.
I commit locali richiedono un push manuale; se ci sono commit remoti e
modifiche non committate, il pull è sospeso finché non vengono committate
o messe da parte.
Esce con codice 1 quando un pull fallisce o resta un'azione manuale necessaria.
EOF
}

if [[ $# -gt 0 ]]; then
    if [[ $# -eq 1 && ( "$1" == -h || "$1" == --help ) ]]; then
        usage
        exit 0
    fi
    echo "Opzione non valida: $*" >&2
    usage >&2
    exit 1
fi

DEPENDENCY_NAMES=(dpplib dwebsocket dpplibmcu raywui)
DEPENDENCY_DIRS=(
    "${CPP_ROOT}/lib/dpplib"
    "${CPP_ROOT}/lib/dwebsocket"
    "${CPP_ROOT}/lib-mcu/dpplibmcu"
    "${CPP_ROOT}/lib-mcu/raywui"
)

COLOR_RESET=''
COLOR_GREEN=''
COLOR_YELLOW=''
COLOR_RED=''
if [[ -t 1 ]]; then
    COLOR_RESET=$'\033[0m'
    COLOR_GREEN=$'\033[0;32m'
    COLOR_YELLOW=$'\033[0;33m'
    COLOR_RED=$'\033[0;31m'
fi

check_repo() {
    local name=$1
    local repo_dir=$2

    if ! git -C "${repo_dir}" rev-parse --is-inside-work-tree > /dev/null 2>&1; then
        echo "Repository ${name} non trovato: ${repo_dir}" >&2
        return 1
    fi

    if ! git -C "${repo_dir}" rev-parse --abbrev-ref --symbolic-full-name '@{u}' > /dev/null 2>&1; then
        echo "Repository ${name} non ha un branch remoto upstream configurato: ${repo_dir}" >&2
        return 1
    fi
}

AHEAD_COUNTS=()
BEHIND_COUNTS=()
DIRTY_FLAGS=()

inspect_repo() {
    local index=$1
    local name=${DEPENDENCY_NAMES[index]}
    local repo_dir=${DEPENDENCY_DIRS[index]}
    local upstream
    local ahead
    local behind
    local dirty
    local color
    local state

    upstream=$(git -C "${repo_dir}" rev-parse --abbrev-ref --symbolic-full-name '@{u}')
    printf 'Controllo %s (%s)...' "${name}" "${repo_dir}"
    if ! git -C "${repo_dir}" fetch --quiet; then
        printf ' %bERRORE%b\n' "${COLOR_RED}" "${COLOR_RESET}"
        return 1
    fi

    read -r ahead behind < <(git -C "${repo_dir}" rev-list --left-right --count "HEAD...${upstream}")
    AHEAD_COUNTS[index]=$ahead
    BEHIND_COUNTS[index]=$behind
    if [[ -n $(git -C "${repo_dir}" status --porcelain --untracked-files=all) ]]; then
        dirty=1
    else
        dirty=0
    fi
    DIRTY_FLAGS[index]=$dirty

    if [[ "${ahead}" -gt 0 && "${behind}" -gt 0 ]]; then
        state="merge manuale necessario (avanti ${ahead}, indietro ${behind})"
        color=${COLOR_RED}
    elif [[ "${ahead}" -gt 0 ]]; then
        state="push manuale necessario (${ahead} commit)"
        color=${COLOR_YELLOW}
    elif [[ "${behind}" -gt 0 && "${dirty}" -eq 1 ]]; then
        state="pull sospeso: commit o stash delle modifiche locali (${behind} commit remoti)"
        color=${COLOR_RED}
    elif [[ "${behind}" -gt 0 ]]; then
        state="pull necessario (${behind} commit)"
        color=${COLOR_YELLOW}
    elif [[ "${dirty}" -eq 1 ]]; then
        state='commit manuale necessario (modifiche locali)'
        color=${COLOR_YELLOW}
    else
        state='aggiornato'
        color=${COLOR_GREEN}
    fi
    printf ' %b%s%b\n' "${color}" "${state}" "${COLOR_RESET}"
}

for index in "${!DEPENDENCY_NAMES[@]}"; do
    check_repo "${DEPENDENCY_NAMES[index]}" "${DEPENDENCY_DIRS[index]}"
done

for index in "${!DEPENDENCY_NAMES[@]}"; do
    inspect_repo "${index}"
done

HAS_ERRORS=0
NEEDS_MANUAL_ACTION=0
for index in "${!DEPENDENCY_NAMES[@]}"; do
    name=${DEPENDENCY_NAMES[index]}
    repo_dir=${DEPENDENCY_DIRS[index]}
    ahead=${AHEAD_COUNTS[index]}
    behind=${BEHIND_COUNTS[index]}
    dirty=${DIRTY_FLAGS[index]}

    if [[ "${ahead}" -eq 0 && "${behind}" -gt 0 && "${dirty}" -eq 0 ]]; then
        if ! git -C "${repo_dir}" pull --ff-only --quiet; then
            echo "Pull di ${name} non riuscito." >&2
            git -C "${repo_dir}" status --short >&2
            HAS_ERRORS=1
        fi
    fi

    if [[ "${ahead}" -gt 0 || "${dirty}" -eq 1 ]]; then
        NEEDS_MANUAL_ACTION=1
    fi
done

if [[ "${HAS_ERRORS}" -ne 0 || "${NEEDS_MANUAL_ACTION}" -ne 0 ]]; then
    exit 1
fi
