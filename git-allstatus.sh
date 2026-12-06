#!/usr/bin/env bash
# Scan Git repositories and optionally synchronize their current branches.
Version=2.0.0

usage() {
    cat <<EOF
Automate Git status checks in repositories under a folder.

Usage: $0 [-p PATH] [-r] [-y] [-v] [-n|--nigthly] [-x FOLDER]... [-h]

Options:
  -h, --help          Show this help.
  -p, --path PATH     Start from PATH (default: current folder).
  -r, --recurse       Scan nested folders recursively.
  -y, --yes    Run safe actions without asking.
  -v, --verbose       List needed actions only; never change anything.
  -n, --nigthly       Commit local changes on branch nigthly, based on origin/nigthly.
  -x, --exclude NAME  Skip folder NAME during scanning; may be repeated.
EOF
}

fail() { printf 'Errore: %s\n' "$*" >&2; exit 2; }

START_PATH=$PWD
RECURSE=false
ONLY_VERBOSE=false
ASK_TO_EXECUTE=true
NIGHTLY=false
EXCLUDES=()
repo_count=0

while (($#)); do
    case $1 in
        -h|--help) usage; exit 0 ;;
        -p|--path)
            (($# >= 2)) || fail "manca il percorso dopo $1"
            START_PATH=$2; shift 2 ;;
        -r|--recurse) RECURSE=true; shift ;;
        -y|--yes) ASK_TO_EXECUTE=false; shift ;;
        -v|--verbose) ONLY_VERBOSE=true; shift ;;
        -n|--nigthly) NIGHTLY=true; shift ;;
        -x|--exclude)
            (($# >= 2)) || fail "manca il nome cartella dopo $1"
            EXCLUDES+=("$2"); shift 2 ;;
        *) fail "opzione sconosciuta: $1" ;;
    esac
done

[[ -d "$START_PATH" ]] || fail "cartella non trovata: $START_PATH"
START_PATH=$(cd -- "$START_PATH" && pwd -P) || fail "impossibile accedere a $START_PATH"

is_excluded() {
    local name=$1 excluded
    for excluded in "${EXCLUDES[@]}"; do [[ $name == "$excluded" ]] && return 0; done
    return 1
}

run_action() {
    local label=$1; shift
    if $ONLY_VERBOSE; then printf '  Anteprima: %s\n' "$label"; return 0; fi
    if $ASK_TO_EXECUTE; then
        local answer
        read -r -p "  $label? (Y/n) " answer || answer=n
        [[ -z $answer || $answer =~ ^[Yy]$ ]] || { echo '  Saltato'; return 1; }
    else
        printf '  Eseguo: %s\n' "$label"
    fi
    "$@"
}

nightly_commit() {
    local repo=$1 original branch_exists=0 stash_id='' dirty=0
    original=$(git -C "$repo" symbolic-ref --quiet --short HEAD) || {
        echo '  Nightly non eseguibile: HEAD scollegato.'; return 1;
    }
    git -C "$repo" show-ref --verify --quiet refs/remotes/origin/nigthly || {
        echo '  Nightly non eseguibile: origin/nigthly non esiste (eseguire fetch e creare il branch remoto).'; return 1;
    }
    if [[ -n $(git -C "$repo" status --porcelain=v1 --untracked-files=all) ]]; then dirty=1; fi
    if ((dirty)); then
        $ONLY_VERBOSE && { echo '  Anteprima: stash modifiche, checkout nigthly da origin/nigthly, ripristino modifiche, commit e push, ritorno al branch iniziale.'; return 0; }
        git -C "$repo" stash push --include-untracked -m "git-allstatus nightly $(date +%Y%m%d%H%M%S)" || return 1
        stash_id=$(git -C "$repo" rev-parse -q --verify refs/stash 2>/dev/null || true)
    fi
    if git -C "$repo" show-ref --verify --quiet refs/heads/nigthly; then
        git -C "$repo" checkout nigthly || return 1
        git -C "$repo" merge --ff-only origin/nigthly || { echo '  Branch nigthly locale non aggiornabile in fast-forward;'; git -C "$repo" checkout "$original"; return 1; }
    else
        git -C "$repo" checkout -b nigthly --track origin/nigthly || { git -C "$repo" checkout "$original"; return 1; }
    fi
    if [[ -n $stash_id ]]; then
        if ! git -C "$repo" stash pop; then
            echo '  Ripristino stash non riuscito; modifiche conservate nello stash. Risolvi i conflitti e riprova.'
            git -C "$repo" checkout "$original" || true
            return 1
        fi
    fi
    if [[ -n $(git -C "$repo" status --porcelain=v1 --untracked-files=all) ]]; then
        git -C "$repo" add -A -- && git -C "$repo" commit -m "Nightly Commit" || { git -C "$repo" checkout "$original" || true; return 1; }
        git -C "$repo" push origin nigthly || { git -C "$repo" checkout "$original" || true; return 1; }
    else
        echo '  Nessuna modifica da committare su nigthly.'
    fi
    git -C "$repo" checkout "$original"
}

process_repo() {
    local repo=$1 branch upstream ahead behind dirty untracked staged unstaged action answer
    ((repo_count++))
    printf '\nRepository: %s\n' "$repo"
    git -C "$repo" rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo '  Repository non valido; saltato.'; return; }
    git -C "$repo" fetch --all --prune
    local fetch_rc=$?
    ((fetch_rc == 0)) || { echo '  Fetch fallito; nessuna azione automatica.'; return; }

    if $NIGHTLY; then
        if $ONLY_VERBOSE; then
            [[ -n $(git -C "$repo" status --porcelain=v1 --untracked-files=all) ]] && nightly_commit "$repo" || echo '  Nessuna modifica locale: nightly non necessario.'
        else
            if $ASK_TO_EXECUTE; then
                read -r -p "  Creare/aggiornare nigthly da origin/nigthly e pubblicare le modifiche? (Y/n) " answer || answer=n
                [[ -z $answer || $answer =~ ^[Yy]$ ]] || { echo '  Saltato'; return; }
            fi
            nightly_commit "$repo"
        fi
        return
    fi

    branch=$(git -C "$repo" symbolic-ref --quiet --short HEAD 2>/dev/null || echo '(detached HEAD)')
    upstream=$(git -C "$repo" rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null || true)
    dirty=$(git -C "$repo" status --porcelain=v1 --untracked-files=all)
    if [[ -z $upstream ]]; then
        echo "  Branch $branch senza upstream; controlla la configurazione manualmente."
        [[ -z $dirty ]] && echo '  Albero di lavoro pulito.' || echo '  Modifiche locali presenti.'
        return
    fi
    read -r ahead behind < <(git -C "$repo" rev-list --left-right --count "$upstream...HEAD" 2>/dev/null | awk '{print $2, $1}')
    ahead=${ahead:-0}; behind=${behind:-0}
    [[ -z $dirty ]] && echo '  Albero di lavoro pulito.' || echo '  Modifiche locali presenti (staged, unstaged o non tracciate).'
    printf '  Branch %s: %s commit da push, %s da pull.\n' "$branch" "$ahead" "$behind"
    if ((ahead > 0 && behind > 0)); then echo '  Branch divergenti; serve un intervento manuale.'; return; fi

    if [[ -n $dirty ]]; then
        echo '  Azione necessaria: commit delle modifiche locali.'
        if ((behind > 0)); then echo '  Pull sospeso finché ci sono modifiche locali.'; fi
        if $ONLY_VERBOSE; then return; fi
        if $ASK_TO_EXECUTE; then read -r -p '  Aggiungere, committare e pushare le modifiche? (Y/n) ' answer || answer=n; [[ -z $answer || $answer =~ ^[Yy]$ ]] || return
        fi
        git -C "$repo" add -A -- && git -C "$repo" commit -m "$(date '+%Y-%m-%d %H:%M:%S %z')" || { echo '  Commit fallito.'; return; }
        git -C "$repo" push || echo '  Push fallito.'
        return
    fi
    if ((behind > 0)); then
        echo '  Azione necessaria: pull fast-forward.'
        if $ONLY_VERBOSE; then return; fi
        if $ASK_TO_EXECUTE; then read -r -p '  Eseguire il pull? (Y/n) ' answer || answer=n; [[ -z $answer || $answer =~ ^[Yy]$ ]] || return; fi
        git -C "$repo" pull --ff-only || echo '  Pull fallito; verificare manualmente.'
        return
    fi
    if ((ahead > 0)); then
        echo '  Azione necessaria: push.'
        if $ONLY_VERBOSE; then return; fi
        if $ASK_TO_EXECUTE; then read -r -p '  Eseguire il push? (Y/n) ' answer || answer=n; [[ -z $answer || $answer =~ ^[Yy]$ ]] || return; fi
        git -C "$repo" push || echo '  Push fallito.'
        return
    fi
    echo '  Aggiornato.'
}

scan_dir() {
    local dir=$1 depth=${2:-0} child name gitdir
    # A repository is a scan leaf, so nested repositories inside it are not visited.
    if git -C "$dir" rev-parse --show-toplevel >/dev/null 2>&1; then
        local top
        top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)
        top=$(cd -- "$top" && pwd -P) || return
        process_repo "$top"
        return
    fi
    if [[ $RECURSE != true && $depth -ge 1 ]]; then return; fi
    while IFS= read -r -d '' child; do
        name=${child##*/}
        is_excluded "$name" && { printf 'Esclusa: %s\n' "$child"; continue; }
        scan_dir "$child" $((depth + 1))
    done < <(find "$dir" -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null)
}

printf '%s\n' "-- $(basename "$0") Ver. $Version --"
scan_dir "$START_PATH"
if ((repo_count == 0)); then echo 'Nessun repository trovato.'; else printf '\n-- Processati %s repository --\n' "$repo_count"; fi


