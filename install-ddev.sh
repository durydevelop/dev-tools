#! /bin/bash

# TODO: Check environments using array

Version=2.0.5
INSTALL_ALL=0
YES=0
UPDATE_REPOS=0
ENV_DDEV_GSOAP_TEMPLATES="DDEV_GSOAP_TEMPLATES"
ENV_DDEV_ROOT_PATH="DDEV_ROOT"
ENV_DDEV_TOOLS_PATH="DDEV_TOOLS"

REPO_DEV_TOOLS=git@github.com:durydevelop/dev-tools.git
REPO_DPPLIB=git@gitlab.com:durydevelop/cpp/lib/dpplib.git
REPO_DPPLIBMCU=git@gitlab.com:durydevelop/cpp/lib-mcu/dpplibmcu.git
REPO_DWEBSOCKET=git@gitlab.com:durydevelop/cpp/lib/dwebsocket.git
REPO_RAYWUI=git@gitlab.com:durydevelop/cpp/lib-mcu/raywui.git
REPO_QT_ADS=https://github.com/githubuser0xFFFF/Qt-Advanced-Docking-System.git

# Result structure:
# Dev\
#     |cpp\
#     |    |lib\
#     |    |   	|dpplib <git@gitlab.com:durydevelop/cpp/lib/dpplib.git> mirrored <https://github.com/durydevelop/dpplib.git>
#     |    |    |dwebsocket <git@gitlab.com:durydevelop/cpp/lib/dwebsocket.git> mirrored <https://github.com/durydevelop/dwebsocket.git>
#     |    |	|Qt-ads <https://github.com/githubuser0xFFFF/Qt-Advanced-Docking-System.git>
#     |    |
#     |    |lib-mcu\
#     |    |    |dpplib-mcu <git@gitlab.com:durydevelop/cpp/lib-mcu/dpplibmcu.git> mirrored <https://github.com/durydevelop/dpplibmcu.git>
#     |    |    |raywui <git@gitlab.com:durydevelop/cpp/lib-mcu/raywui.git>
#     |    |
#     |    |src\
#     |    |
#     |    |src-mcu\
#     |    
#     |dev-tools <git@gitlab.com:durydevelop/dev-tools.git> mirrored <https://github.com/durydevelop/dev-tools.git>

print-usage() {
    echo "Install Dury Develop Framework dependencies and repositories."
    echo "Usage: $(basename "$0") [-p <path>] [-y] [-u] [-h]"
    echo "Options:"
    echo -e "-p, --path <path>\tInstall in <path> folder."
    echo -e "-y, --yes\t\tSkip confirmations and install missing packages (sudo may request a password)."
    echo -e "-u, --update\tUpdate existing clean repositories with fast-forward only."
    echo -e "-h, --help\t\tPrint this help."
    echo "Before installing packages, the script checks access to every repository."
}

################################### Functions ####################################
# Install pkg if does not exists
# $1	     ->  pkg name (e.g. smb)
# [$2]	     ->  command used to check pkg (e.g. smbpasswd)
# [-y] 		 -> install without asking; may be placed anywhere
# return 0 on success, 1 on failure or declined installation
# How to check return value:
#if [[ $() == 0 ]]; then
#	echo ""
#	echo -e -n "\e[1;41m$1 install failed\e[0m"
#fi
function install_if_not_exists() {
	local NO_ASK=0
	local arg
	local -a ARGS=()
	for arg in "$@"; do
		if [[ "$arg" == "-y" ]]; then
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

	local MISSING=0
	if [[ -z "$CMD" ]]; then
		# 2nd argument not found use dpkg
		# search for "$PKG " or "$PKG:" (for lib like libboost-dev:amd64)
		#RET=$(dpkg -l | grep "$1 \|$1:")
		if ! dpkg -s "$PKG" >/dev/null 2>&1; then
		# pkg not found
		MISSING=1
		fi
	else
	    if ! command -v "$CMD" &> /dev/null; then
		# command not found
		MISSING=1
	    fi
	fi
	
	if [[ $MISSING == 1 ]]; then
		if [[ $NO_ASK == 0 && $INSTALL_ALL == 0 ]]; then
			echo ""
			echo -e -n "\e[33m$PKG is not installed, install it? \e[0m"
			read -p "(Y/n/a) " -n 1 -r
			echo
			if [[ $YES == 0 && $REPLY =~ ^[Nn]$ ]]; then
				return 1
			fi
			if [[ $REPLY =~ ^[Aa]$ ]]; then
				INSTALL_ALL=1
				NO_ASK=1
			fi
		fi
		if sudo apt-get install -y "$PKG"; then
			echo -e "\e[32m$PKG install done\e[0m"
		else
			return 1
		fi

		if ! sudo apt-get install -y -f; then
			echo -e "\e[1;41mMissed dependency install failed\e[0m"
			return 1
		fi
	fi
	return 0
}

# Create $1 folder if does not exists
function dir_create_if_not_exists() {
    echo -n -e "Check for \e[33m$1\e[0m folder "
    if [[ ! -d "$1" ]]; then
        mkdir -p "$1"
        if [[ ! -d "$1" ]]; then
            echo -e "\e[31mCan not create...stopping\e[0m"
            exit 1
        fi
        echo -e "\e[32mCREATED\e[0m"
    else
        echo -e "\e[32mOK\e[0m"
    fi
}

# Clone a git repo using $1 as dest folder and $2 as git url
function git_clone_if_not_exists() {
    echo -n -e "Check \e[33m$1\e[0m repo folder"
    if git -C "$1" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        local current_remote
        current_remote=$(git -C "$1" remote get-url origin 2>/dev/null) || {
            echo -e "\e[1;41mRepository has no origin remote\e[0m"
            return 1
        }
        if [[ "$current_remote" != "$2" ]]; then
            echo -e "\e[1;41mWrong origin: $current_remote (expected $2)\e[0m"
            return 1
        fi
        echo -e "\e[32mOK (correct origin)\e[0m"
        if [[ $UPDATE_REPOS == 1 ]]; then
            local worktree_status
            worktree_status=$(git -C "$1" status --porcelain --untracked-files=normal)
            if [[ -n "$worktree_status" ]]; then
                echo -e "\e[1;41mRepository has local changes; refusing to update\e[0m"
                return 1
            fi
            echo -e "Updating repository with fast-forward only..."
            if ! git -C "$1" pull --ff-only; then
                echo -e "\e[1;41mRepository update failed\e[0m"
                return 1
            fi
        fi
    elif [[ ! -e "$1" ]]; then
        echo ""
        echo -e "\e[33mCloning $2\e[0m"
        git clone "$2" "$1"
        ret=$?
        if [[ $ret -eq 0 ]]; then
            echo -e "Cloned \e[32mOK\e[0m"
        else
            echo -e "\e[1;41mERROR $ret\e[0m"
			return 1
        fi
    else
        echo -e "\e[1;41mDestination exists but is not a Git repository\e[0m"
        return 1
    fi
    return 0
}

# Check access to a repository before installing packages.
# $1	->	git repo to check
# Returns 0 when accessible, 1 when inaccessible/not found, 2 when status is ambiguous.
function git_check_repo() {
	local repo="$1"
	local check_output
	local check_status
	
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

# Write text line in a file: if does not exist, add it
# $1    ->  filename
# $2    ->  string to add as line
function write_line_in_file_if_not_exists() {
	if [[ -f "$1" ]]; then
		grep -qxF "$2" "$1" || echo "$2" >> "$1"
    else
        echo -e "\e[31m $1 NOT FOUND\e[0m"
    fi
}

#################################### entry-point ####################################

# Full path of the current script
THIS=`readlink -f "${BASH_SOURCE[0]}" 2>/dev/null||echo $0`

# The directory where current script resides
DIR=`dirname "${THIS}"`

# Parse command line
POSITIONAL=()
    while [[ $# -gt 0 ]]; do
        key="$1"
        case $key in
            -y|--yes)
                YES=1
                INSTALL_ALL=1
                shift
                ;;
            -u|--update)
                UPDATE_REPOS=1
                shift
                ;;
            -p|--path)
                if [[ $# -lt 2 || -z "$2" ]]; then
                    echo "Option $1 requires a path" >&2
                    exit 2
                fi
                echo -e "Forcing $ENV_DDEV_ROOT_PATH to \e[33m$2\e[0m"
                DDEV_ROOT_PATH="$2"
                shift # past argument
                shift # past value
                ;;
            -h|--help)
                print-usage
                exit
            ;;
            *)    # unknown option
				echo "Unkown option: $1"
				print-usage
				exit
            POSITIONAL+=("$1") # save it in an array for later
            shift # past argument
            ;;
        esac
    done
set -- "${POSITIONAL[@]}" # restore positional parameters

## Main info
echo "-- $(basename "$0") Ver. $Version --"
if [ $(id -u) -ne 0 ]; then
  # No sudo
  HOME="$HOME"
else
	if [[ -n "$SUDO_USER" ]]; then
		HOME=$(getent passwd "$SUDO_USER" | cut -d: -f6)
	fi
	if [[ -z "$HOME" || "$HOME" == "/root" ]]; then
		echo "Cannot determine the target user's home directory when running as root." >&2
		exit 2
	fi
fi
#if [[ "$(uname -s)" =~ ^MSYS_NT.* ]]; then
#	MSYS=true
#    echo "MSYS environment"
#else
#	MSYS=false
#    #echo "Not in MSYS"
#fi

## Main dependences
if ! command -v git >/dev/null 2>&1; then
	echo "Cannot check repository access because git is not installed. Install git manually, then rerun this script." >&2
	exit 1
fi

echo "Checking access to required repositories..."
REPOSITORY_CHECK_FAILED=0
REPOSITORY_CHECK_UNKNOWN=0
for repo in \
	"$REPO_DEV_TOOLS" \
	"$REPO_DPPLIB" \
	"$REPO_DPPLIBMCU" \
	"$REPO_DWEBSOCKET" \
	"$REPO_RAYWUI" \
	"$REPO_QT_ADS"; do
	git_check_repo "$repo"
	check_status=$?
	if [[ $check_status -eq 1 ]]; then
		REPOSITORY_CHECK_FAILED=1
	elif [[ $check_status -eq 2 ]]; then
		REPOSITORY_CHECK_UNKNOWN=1
	fi
done

if [[ $REPOSITORY_CHECK_FAILED -ne 0 ]]; then
	echo "Repository check failed. No packages were installed." >&2
	exit 1
fi
if [[ $REPOSITORY_CHECK_UNKNOWN -ne 0 ]]; then
	echo "Repository status is ambiguous. Check the URLs and credentials; no packages were installed." >&2
	exit 1
fi

for pkg in git cmake build-essential lldb libboost-dev libopencv-dev libgl1-mesa-dev libxkbcommon-dev; do
	install_if_not_exists "$pkg" || { echo "Failed to install $pkg" >&2; exit 1; }
done

## Qt dependences
# possible:
# qt6-default
# qt6-base-dev
# qt6-base-private-dev
# qt6-tools-dev
# libqt6svg6
# qt6-qtdeclarative
if apt-cache show qt6-base-dev >/dev/null 2>&1; then
	QT_PACKAGE=qt6-base-dev
elif apt-cache show qtbase5-dev >/dev/null 2>&1; then
	QT_PACKAGE=qtbase5-dev
else
	echo "No supported Qt development package found in apt repositories." >&2
	exit 1
fi
install_if_not_exists "$QT_PACKAGE" || { echo "Failed to install $QT_PACKAGE" >&2; exit 1; }

DEFAULT_DDEV_ROOT_PATH="$HOME/Dev"
echo -e "DEFAULT_DDEV_ROOT_PATH=$DEFAULT_DDEV_ROOT_PATH"

#Check folders structure
CURR_DDEV_ROOT_PATH=$(printenv $ENV_DDEV_ROOT_PATH)
if [[ $CURR_DDEV_ROOT_PATH == "" ]]; then
	## No DDEV_ROOT found
	# set default
	if [[ $DDEV_ROOT_PATH == "" ]]; then
		# No manual entered root path
		echo "Seems DDEV-TOOLS are not installed, use $DEFAULT_DDEV_ROOT_PATH as ENV_DDEV_ROOT_PATH environment?"
		DDEV_ROOT_PATH=$DEFAULT_DDEV_ROOT_PATH
	else
		# Manual entered root path
		DDEV_ROOT_PATH=$(realpath -m -- "$DDEV_ROOT_PATH")
		echo -n "Use $DDEV_ROOT_PATH as $ENV_DDEV_ROOT_PATH environment?"
	fi
	if [[ $YES == 0 ]]; then read -p "(Y/n)" -n 1 -r; fi
	echo
	if [[ $YES == 0 && $REPLY =~ ^[Nn]$ ]]; then
		read -p "New path: " -r
		if [[ $REPLY = "" ]]; then
			exit 1
		else
			DDEV_ROOT_PATH=$(realpath -m -- "$REPLY")
		fi
	fi
	dir_create_if_not_exists "$DDEV_ROOT_PATH"
else
	echo "DDEV_ROOT_PATH=$DDEV_ROOT_PATH"
	echo "CURR_DDEV_ROOT_PATH=$CURR_DDEV_ROOT_PATH"
	if [[ $DDEV_ROOT_PATH != "" ]]; then
		# Manual entered root path
		DDEV_ROOT_PATH=$(realpath -m -- "$DDEV_ROOT_PATH")
		if [[ $DDEV_ROOT_PATH != $CURR_DDEV_ROOT_PATH ]]; then
			# Different from now
			echo -e -n "Current $ENV_DDEV_ROOT_PATH env is \e[33m$CURR_DDEV_ROOT_PATH\e[0m, you entered \e[33m$DDEV_ROOT_PATH\e[0m "
			echo -n "use it as new $ENV_DDEV_ROOT_PATH environment."
			if [[ $YES == 0 ]]; then read -p "(Y/n)" -n 1 -r; fi
			echo
			if [[ $YES == 0 && $REPLY =~ ^[Nn]$ ]]; then
				exit 1
			fi
			dir_create_if_not_exists "$DDEV_ROOT_PATH"
			CURR_DDEV_ROOT_PATH=$DDEV_ROOT_PATH
		fi
	else
		DDEV_ROOT_PATH=$CURR_DDEV_ROOT_PATH
	fi
fi
echo "DDEV_ROOT_PATH=$DDEV_ROOT_PATH"
echo "CURR_DDEV_ROOT_PATH=$CURR_DDEV_ROOT_PATH"

if [[ ! -d "$DDEV_ROOT_PATH" ]]; then
    echo -e "\e[33mSomething was wrong, folder <$DDEV_ROOT_PATH> does not exist. Try to use -p option to set new path.\e[0m"
    exit 2
fi
cd "$DDEV_ROOT_PATH" || exit 2
echo -e  "DDEV_ROOT is \e[33m$DDEV_ROOT_PATH\e[0m"

DDEV_TOOLS_PATH=$DDEV_ROOT_PATH/dev-tools

## Create folder structure
echo "Create folder structure..."
# cpp
dir_create_if_not_exists "$DDEV_ROOT_PATH/cpp"

# cpp/lib
dir_create_if_not_exists "$DDEV_ROOT_PATH/cpp/lib"

# cpp/src
dir_create_if_not_exists "$DDEV_ROOT_PATH/cpp/src"

# cpp/lib-mcu
dir_create_if_not_exists "$DDEV_ROOT_PATH/cpp/lib-mcu"

# cpp/src-mcu
dir_create_if_not_exists "$DDEV_ROOT_PATH/cpp/src-mcu"

## Clone repositories
echo "Cloning repositories..."

# Clone dev-tools
git_clone_if_not_exists "$DDEV_TOOLS_PATH" "$REPO_DEV_TOOLS" || exit 1

## cpp/lib
# Clone dpplib
git_clone_if_not_exists "$DDEV_ROOT_PATH/cpp/lib/dpplib" "$REPO_DPPLIB" || exit 1
# Clone dwebsocket
git_clone_if_not_exists "$DDEV_ROOT_PATH/cpp/lib/dwebsocket" "$REPO_DWEBSOCKET" || exit 1
# Clone Qt Advanced Docking
git_clone_if_not_exists "$DDEV_ROOT_PATH/cpp/lib/Qt-Advanced-Docking-System" "$REPO_QT_ADS" || exit 1

## cpp/lib-mcu
# Clone dpplibmcu
git_clone_if_not_exists "$DDEV_ROOT_PATH/cpp/lib-mcu/dpplibmcu" "$REPO_DPPLIBMCU" || exit 1
# Clone raywui
git_clone_if_not_exists "$DDEV_ROOT_PATH/cpp/lib-mcu/raywui" "$REPO_RAYWUI" || exit 1

# Update environments
echo "Update environments..."

# Create ddev-env
dir_create_if_not_exists "$HOME/.ddev"
printf 'export PATH=%q:$PATH\nexport %s=%q\nexport %s=%q\nexport %s=%q\n' \
	"$DDEV_TOOLS_PATH" "$ENV_DDEV_ROOT_PATH" "$DDEV_ROOT_PATH" \
	"$ENV_DDEV_TOOLS_PATH" "$DDEV_TOOLS_PATH" \
	"$ENV_DDEV_GSOAP_TEMPLATES" "$DDEV_TOOLS_PATH/gsoap/templates" \
	> "$HOME/.ddev/ddev-env.tmp.$$"
if ! cmp -s "$HOME/.ddev/ddev-env.tmp.$$" "$HOME/.ddev/ddev-env" 2>/dev/null; then
	if ! mv -f "$HOME/.ddev/ddev-env.tmp.$$" "$HOME/.ddev/ddev-env"; then
		echo "Cannot update $HOME/.ddev/ddev-env" >&2
		rm -f "$HOME/.ddev/ddev-env.tmp.$$"
		exit 1
	fi
else
	rm -f "$HOME/.ddev/ddev-env.tmp.$$"
fi

# Update .shell file
if [[ -f "$HOME/.zshrc" ]]; then
	echo "Update .zshrc"
	write_line_in_file_if_not_exists "$HOME/.zshrc" '. "$HOME/.ddev/ddev-env"'
fi
if [[ -f "$HOME/.bashrc" ]]; then
	echo "Update .bashrc"
	write_line_in_file_if_not_exists "$HOME/.bashrc" '. "$HOME/.ddev/ddev-env"'
else
	echo "Update .profile"
	write_line_in_file_if_not_exists "$HOME/.profile" '. "$HOME/.ddev/ddev-env"'
fi

if [[ $(printenv $ENV_DDEV_ROOT_PATH) != $CURR_DDEV_ROOT_PATH ]]; then
	echo -e "\e[38;5;9mYou need to restart your shell. Close and reopen it or type \"source ~/.profile\" or \"source ~/.zprofile\" (if you use zsh).\e[0m"
fi
