#!/usr/bin/env bash
VERSION=1.0.2
GOLDLAKE_REPO="git@gitlab.com:durydevelop/cpp/src-mcu/rpi/goldlake.git"
EMSDK_REPO="https://github.com/emscripten-core/emsdk.git"

CURR_DIR=$(cd -- "$(dirname -- "$0")" && pwd) || exit 1
LIB_FILE="$CURR_DIR/lib.sh"
if [[ ! -f "$LIB_FILE" ]]; then echo "Required library not found: $LIB_FILE" >&2; exit 1; fi
echo "Using $LIB_FILE"
source "$LIB_FILE" || exit 1

if [[ -z "$DDEV_ROOT" ]]; then
	echo "DDEV_ROOT is not set. Source the DDEV environment and rerun this script." >&2
	exit 2
fi
DDEV_ROOT=$(realpath -m -- "$DDEV_ROOT") || exit 2

if [[ $(id -u) -eq 0 && -n "$SUDO_USER" ]]; then
	user_home=$(getent passwd "$SUDO_USER" | cut -d: -f6)
	if [[ -n "$user_home" ]]; then
		HOME=$user_home
	fi
fi
if [[ -z "$HOME" ]]; then
	echo "Cannot determine the user's home directory." >&2
	exit 2
fi

GOLDLAKE_PATH="$DDEV_ROOT/cpp/src-mcu/rpi/goldlake"
EMSDK_ROOT="$DDEV_ROOT/cpp/lib/emsdk"

echo "Checking repository access..."
git_check_repo "$GOLDLAKE_REPO"
repo_status=$?
if [[ $repo_status -ne 0 ]]; then
	echo "Goldlake repository check failed (status $repo_status); no packages were installed." >&2
	exit 1
fi

INSTALL_EMSDK=0
if [[ -x "$EMSDK_ROOT/emsdk" ]]; then
	INSTALL_EMSDK=1
elif [[ -e "$EMSDK_ROOT" ]]; then
	echo "Emscripten destination exists but is incomplete: $EMSDK_ROOT" >&2
	exit 1
else
	echo -n "emsdk is not installed, install it? "
	read -p "(Y/n) " -n 1 -r || REPLY=""
	echo
	if [[ "$REPLY" =~ ^[Nn]$ ]]; then
		exit 1
	fi
	git_check_repo "$EMSDK_REPO"
	repo_status=$?
	if [[ $repo_status -ne 0 ]]; then
		echo "emsdk repository check failed (status $repo_status); no packages were installed." >&2
		exit 1
	fi
	INSTALL_EMSDK=1
fi

install_if_not_exists mesa-common-dev --no-ask || exit 1
install_if_not_exists libx11-dev --no-ask || exit 1
install_if_not_exists libxrandr-dev --no-ask || exit 1
install_if_not_exists libxinerama-dev --no-ask || exit 1
install_if_not_exists libxi-dev --no-ask || exit 1
install_if_not_exists libgbm-dev --no-ask || exit 1
install_if_not_exists libsdbus-c++-dev --no-ask || exit 1
install_if_not_exists doxygen --no-ask || exit 1
if [[ "$OSTYPE" == linux* ]]; then
	install_if_not_exists libxcursor-dev --no-ask || exit 1
fi
if [[ ! -x "$EMSDK_ROOT/emsdk" ]]; then
	install_if_not_exists bzip2 --no-ask || exit 1
fi

dir_create_if_not_exists "$(dirname -- "$GOLDLAKE_PATH")" || exit 1
dir_create_if_not_exists "$(dirname -- "$EMSDK_ROOT")" || exit 1
git_clone_if_not_exists "$GOLDLAKE_PATH" "$GOLDLAKE_REPO" || exit 1

if [[ $INSTALL_EMSDK -eq 1 ]]; then
	git_clone_if_not_exists "$EMSDK_ROOT" "$EMSDK_REPO" || exit 1
	echo -e "\e[33mInstall and activate emsdk\e[0m"
	if ! (cd "$EMSDK_ROOT" && EMSDK_QUIET=1 ./emsdk install latest); then
		echo "emsdk install failed." >&2
		exit 1
	fi
	if ! (cd "$EMSDK_ROOT" && EMSDK_QUIET=1 ./emsdk activate latest --permanent); then
		echo "emsdk activation failed." >&2
		exit 1
	fi
fi

shell_rc="$HOME/.bashrc"
if [[ ! -f "$shell_rc" ]]; then
	if [[ -f "$HOME/.zshrc" ]]; then
		shell_rc="$HOME/.zshrc"
	else
		shell_rc="$HOME/.bashrc"
	fi
fi
touch "$shell_rc" || { echo "Cannot update $shell_rc" >&2; exit 1; }

# Remove the hardcoded block written by older versions.
if grep -Fq '/home/fabio/Dev/cpp/lib/emsdk/emsdk_env.sh' "$shell_rc"; then
	sed -i '/^# Emscripten SDK$/,/^fi$/d' "$shell_rc" || exit 1
fi

managed_marker="# Managed Emscripten SDK environment (install-goldlake-dev.sh)"
printf -v emsdk_env_path '%q' "$EMSDK_ROOT/emsdk_env.sh"
if grep -Fqx "$managed_marker" "$shell_rc"; then
	if ! grep -Fqx "if [ -f $emsdk_env_path ]; then" "$shell_rc" || \
	   ! grep -Fqx "    EMSDK_QUIET=1 . $emsdk_env_path" "$shell_rc" || \
	   ! grep -Fqx "fi # End Managed Emscripten SDK environment" "$shell_rc"; then
		sed -E -i '/^# Managed Emscripten SDK environment \(install-goldlake-dev\.sh\)$/,/^fi( # End Managed Emscripten SDK environment)?$/d' "$shell_rc" || exit 1
	fi
fi
write_line_in_file_if_not_exists "$shell_rc" "$managed_marker" || exit 1
write_line_in_file_if_not_exists "$shell_rc" "if [ -f $emsdk_env_path ]; then" || exit 1
write_line_in_file_if_not_exists "$shell_rc" "    EMSDK_QUIET=1 . $emsdk_env_path" || exit 1
write_line_in_file_if_not_exists "$shell_rc" "fi # End Managed Emscripten SDK environment" || exit 1

if [[ -z "$EMSDK" ]]; then
	echo 'Restart your shell to load Emscripten, or source the updated shell configuration.'
fi
