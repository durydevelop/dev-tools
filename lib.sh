#!/bin/bash

# Foreground colors
BLACK='\033[30m'
RED='\033[31m'
GREEN='\033[32m'
YELLOW='\033[33m'
BLUE='\033[34m'
MAGENTA='\033[35m'
CYAN='\033[36m'
WHITE='\033[37m'

# Background colors
BG_BLACK='\033[40m'
BG_RED='\033[41m'
BG_GREEN='\033[42m'
BG_YELLOW='\033[43m'
BG_BLUE='\033[44m'
BG_MAGENTA='\033[45m'
BG_CYAN='\033[46m'
BG_WHITE='\033[47m'

# Modify colors
BOLD='\033[1m'
UNDERLINE='\033[4m'
INVERSE='\033[7m'
NC='\033[0m'

# Print color helpers
echo_info()  { echo -e "${BOLD}${GREEN}$1${NC}"; }
echo_ask()   { echo -e "${BOLD}${WHITE}$1${NC}"; }
echo_warn()  { echo -e "${BOLD}${YELLOW}$1${NC}"; }
echo_error() { echo -e "${BOLD}${WHITE}${BG_RED}$1${NC}"; }

# Write text line in a file: if does not exist, add it
# $1    ->  filename
# $2    ->  string to add as line
# Returns 0 when the line exists or was added, 1 on failure.
function write_line_in_file_if_not_exists() {
    local file="${1:-}"
    local line="${2:-}"
    if [[ -z "$file" ]]; then
        echo "write_line_in_file_if_not_exists: filename required" >&2
        return 1
    fi
    if [[ ! -f "$file" ]]; then
        mkdir -p -- "$(dirname -- "$file")" || return 1
        touch -- "$file" || return 1
    fi
    if grep -Fqx -- "$line" "$file"; then
        return 0
    fi
    if [[ -s "$file" ]] && [[ $(tail -c 1 -- "$file" | wc -l) -eq 0 ]]; then
        printf '\n' >> "$file" || return 1
    fi
    printf '%s\n' "$line" >> "$file"
}

# Check access to a repository before installing packages.
# $1	->	git repo to check
# Returns 0 when accessible, 1 when inaccessible/not found, 2 when status is ambiguous.
function git_check_repo() {
	local repo="${1:-}"
	local check_output
	local check_status
	if [[ -z "$repo" ]]; then
		echo "git_check_repo: repository URL required" >&2
		return 2
	fi
	if ! command -v git >/dev/null 2>&1; then
		echo "git_check_repo: git is not installed" >&2
		return 1
	fi
	
	echo -n -e "Check access for \e[33m$1\e[0m repo "
	check_output=$(git ls-remote --exit-code "$repo" HEAD 2>&1)
	check_status=$?
	if [[ $check_status -eq 0 ]]; then
		echo -e "\e[32mOK\e[0m"
		return 0
	elif [[ "$check_output" =~ [Pp]ermission\ denied|[Aa]uthentication\ failed|[Aa]ccess\ denied|[Cc]ould\ not\ resolve\ host|[Cc]onnection\ timed\ out|[Nn]etwork\ is\ unreachable|[Hh]ost\ key\ verification\ failed ]]; then
		echo -e "\e[31mExists or may exist, but inaccessible (network or credentials)\e[0m" >&2
		return 1
	elif [[ "$check_output" =~ [Rr]epository\ not\ found|[Pp]roject\ not\ found|[Rr]emote\ repository\ does\ not\ exist ]]; then
		if [[ "$check_output" =~ [Oo]r\ you\ don.t\ have\ permission|[Nn]o\ permission|[Nn]ot\ have\ permission ]]; then
			echo -e "\e[33mNot found or inaccessible; server does not distinguish the two\e[0m" >&2
			return 2
		else
			echo -e "\e[31mRepository does not exist (or is hidden from this account)\e[0m" >&2
			return 1
		fi
	else
		echo -e "\e[33mCould not determine repository status: $check_output\e[0m" >&2
		return 2
	fi
}

# Clone a git repo using $1 as dest folder and $2 as git url
function git_clone_if_not_exists() {
    local destination="${1:-}"
    local repo="${2:-}"
    local current_remote
    if [[ -z "$destination" || -z "$repo" ]]; then
        echo "git_clone_if_not_exists: destination and repository URL required" >&2
        return 1
    fi
    echo -n -e "Check for \e[33m$destination\e[0m repo folder"
    if git -C "$destination" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        current_remote=$(git -C "$destination" remote get-url origin 2>/dev/null) || {
            echo -e "\e[1;41mRepository has no origin remote\e[0m"
            return 1
        }
        if ! git -C "$destination" rev-parse --verify HEAD >/dev/null 2>&1; then
            echo -e "\e[1;41mRepository has no valid HEAD commit\e[0m"
            return 1
        fi
        if [[ "$current_remote" != "$repo" ]]; then
            echo -e "\e[1;41mWrong origin: $current_remote (expected $repo)\e[0m"
            return 1
        fi
        echo -e "\e[32mOK\e[0m"
        return 0
    fi
    if [[ -e "$destination" && ! -d "$destination" ]]; then
        echo -e "\e[1;41mDestination exists and is not a directory\e[0m"
        return 1
    fi
    mkdir -p -- "$(dirname -- "$destination")" || return 1
    if [[ -d "$destination" ]] && [[ -n "$(find "$destination" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; then
        echo -e "\e[1;41mDestination exists but is not an empty directory or Git repository\e[0m"
        return 1
    fi
    echo ""
    echo -e "\e[33mCloning $repo\e[0m"
    if ! git clone "$repo" "$destination"; then
        echo -e "\e[1;41mClone failed\e[0m" >&2
        return 1
    fi
    current_remote=$(git -C "$destination" remote get-url origin 2>/dev/null) || return 1
    if ! git -C "$destination" rev-parse --verify HEAD >/dev/null 2>&1; then
        echo -e "\e[1;41mClone completed without a valid HEAD commit\e[0m" >&2
        return 1
    fi
    if [[ "$current_remote" != "$repo" ]]; then
        echo -e "\e[1;41mCloned repository has an unexpected origin\e[0m" >&2
        return 1
    fi
    echo -e "Cloned \e[32mOK\e[0m"
    return 0
}

# Create $1 folder if does not exists
function dir_create_if_not_exists() {
    local directory="${1:-}"
    if [[ -z "$directory" ]]; then
        echo "dir_create_if_not_exists: directory required" >&2
        return 1
    fi
    echo -n -e "Check for \e[33m$directory\e[0m folder "
    if [[ -d "$directory" ]]; then
        echo -e "\e[32mOK\e[0m"
        return 0
    fi
    if mkdir -p -- "$directory"; then
        echo -e "\e[32mCREATED\e[0m"
        return 0
    fi
    echo -e "\e[31mCannot create folder\e[0m" >&2
    return 1
}

# Add a permanent share to fstab
# $1    ->  Windows share       //vsgiove/prodig
# $2    ->  Local path          /mnt/vsgiove/prodig
# $3    ->  Username
# $4    ->  Password
# $5    ->  Domain
function add_share_if_not_exists() {
    if [[ -f /etc/fstab ]]; then
        ENTRY="$1 $2 cifs username=$3,password=$4,domain=$5,file_mode=0666,dir_mode=0777,uid=1000,gid=1000 0 0"
        ret=$(grep -xF "$ENTRY" /etc/fstab || echo $ENTRY >> /etc/fstab)
        #grep -xF "$1" /etc/fstab
        if [[ $ret == "" ]]; then
            if [[ $SHARE_ADDED != true ]]; then
                echo
            fi
            echo -e "$1 \e[32maggiunta\e[0m"
            SHARE_ADDED=true
        fi
        SHARE_DONE=true
    else
        echo -e "etc/fstab \e[33mnon trovato\e[0m"
        SHARE_DONE=false
    fi
}

# Mount a cifs share
# $1    ->  Windows share       //vsgiove/prodig
# $2    ->  Local path          /mnt/vsgiove/prodig
# $3    ->  Username
# $4    ->  Password
# $5    ->  Domain
function mount_share() {
	if [[ ! -d $2 ]]; then
        echo -e "\e[33mCreo  $2\e[0m"
        mkdir  -p $2
    fi

    if [[ $(findmnt -M "$2") ]]; then
        echo -e "\e[33m$2 già montata, la smonto...\e[0m"
        RET=$(umount $2)
        if [[ $RET == "" ]];then
            echo "...fatto"
        fi
    fi

    if [[ $3 != "" ]]; then
        OPTIONS="-o user=$3,pass=$4,dom=$5,nounix,noserverino"
    fi
        echo -e "\e[33mMonto:\e[0m"
        RET=$(mount -t cifs $OPTIONS $1 $2)
    if [[ $RET == "" ]];then
        echo "...fatto"
    fi
}

# Test if a cifs share works
# $1    ->  Windows share       //vsgiove/prodig
# $2    ->  Username
# $3    ->  Password
# $4    ->  Domain
# &?	-> 0 on success otherwise 1
function test_share() {
	TMP_SHARE="/tmp/share_test"
	local FUNC_RET=0
	if [[ ! -d $2 ]]; then
        echo -e "\e[33mCreo  $TMP_SHARE \e[0m"
        mkdir -p $TMP_SHARE
    fi

    if [[ $(findmnt -M $TMP_SHARE) ]]; then
        echo -e "\e[33m$TMP_SHARE già montata, la smonto...\e[0m"
        RET=$(umount $TMP_SHARE)
        if [[ $RET == "" ]];then
            echo "...fatto"
        fi
    fi

    if [[ $3 != "" ]]; then
        OPTIONS="-o user=$2,pass=$3,dom=$4,nounix,noserverino"
    fi
        echo -e "\e[33mMonto con: mount -t cifs $OPTIONS $1 $TMP_SHARE\e[0m"
        RET=$(mount -t cifs $OPTIONS $1 $TMP_SHARE)
    if [[ $(findmnt -M $TMP_SHARE) ]]; then
        echo -e "\e[33mTest riuscito, smonto ed elimino...\e[0m"
        RET=$(umount $TMP_SHARE)
        if [[ $RET == "" ]];then
            echo "...fatto"
        fi
    else
        echo -e "\e[31mTest NON riuscito\e[0m"
	FUNC_RET=1
    fi
    
    rmdir $TMP_SHARE
    return $FUNC_RET
}

# Install pkg if does not exists
# $1	     ->  pkg name (e.g. smb)
# [$2]	     ->  command name used to check pkg (e.g. smbpasswd)
# [--no-ask] -> install without asking; may be placed anywhere
# return 0 on success (or already installed), 1 on failure or declined install
# Usage: install_if_not_exists package [command] [--no-ask]
function install_if_not_exists() {
	local NO_ASK=0
	local arg
	local -a ARGS=()
	for arg in "$@"; do
		if [[ "$arg" == "--no-ask" ]]; then
			NO_ASK=1
		else
			ARGS+=("$arg")
		fi
	done

	local PKG="${ARGS[0]:-}"
	local CMD="${ARGS[1]:-}"
	if [[ -z "$PKG" ]]; then
		echo "install_if_not_exists: package name required" >&2
		return 1
	fi

	if [[ -n "$CMD" ]]; then
		if command -v "$CMD" >/dev/null 2>&1; then return 0; fi
	elif [[ $(dpkg-query -W -f='${db:Status-Status}' "$PKG" 2>/dev/null) == "installed" ]]; then
		return 0
	fi

	if [[ $NO_ASK -eq 0 ]]; then
		echo ""
		echo -e -n "\e[33m$PKG is not installed, install it? \e[0m"
		read -p "(Y/n) " -n 1 -r || REPLY=""
		echo
		if [[ $REPLY =~ ^[Nn]$ ]]; then return 1; fi
	fi

	if [[ $EUID -eq 0 ]]; then
		if ! apt-get install -y -- "$PKG"; then
			echo -e "\e[1;41m$PKG install failed\e[0m" >&2
			return 1
		fi
	else
		if ! sudo apt-get install -y -- "$PKG"; then
			echo -e "\e[1;41m$PKG install failed\e[0m" >&2
			return 1
		fi
	fi

	if [[ $EUID -eq 0 ]]; then
		if ! apt-get install -y -f; then
			echo -e "\e[1;41mDependency repair failed after installing $PKG\e[0m" >&2
			return 1
		fi
	else
		if ! sudo apt-get install -y -f; then
			echo -e "\e[1;41mDependency repair failed after installing $PKG\e[0m" >&2
			return 1
		fi
	fi

	if [[ -n "$CMD" ]]; then
		if ! command -v "$CMD" >/dev/null 2>&1; then
			echo "Command $CMD is still unavailable after installing $PKG" >&2
			return 1
		fi
	elif [[ $(dpkg-query -W -f='${db:Status-Status}' "$PKG" 2>/dev/null) != "installed" ]]; then
		echo "Package $PKG is still not installed" >&2
		return 1
	fi
	echo -e "\e[32m$PKG install done\e[0m"
	return 0
}

# Replace pattern in file
# $1    ->  Source filename
# $2    ->  Source pattern
# $3    ->  Replace pattern
# [$4]  ->  Destination filename (if omitted, source file is updated)
function replace-in-file() {
	if [[ ! -f "$1" ]]; then
		echo -e "\e[1;41m$1 does not exist\e[0m"
		exit 1
	fi
	
	if [[ -z $4 ]]; then
		# 4th argument not found, update source file
		sed -i "s/$2/$3/g" $1
	else
		sed "s/$2/$3/g" $1 > $4
	fi
}

# removes duplicate strings in a list
function dedupe-list {
	local list delimiter retVal
	list=${1-}
	if [[ "${list}" == "" ]]; then
	return 1
	fi
	delimiter=${2-}
	if [[ "${delimiter}" == "" ]]; then
	delimiter=","
	fi

	echo "${list}" | tr "'${delimiter}'" '\n' | sort -u | xargs | tr ' ' ','
}
  
# Checks if a value is likely an IP address
function is-ip {
	local param pattern
	param="${1}"
	pattern="^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$"
	if [[ "${param}" =~ $pattern ]]; then
	return 0
	fi
	return 1
}
