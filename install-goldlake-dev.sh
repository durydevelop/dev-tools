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
	if [[ -n "$user_home" ]]; then HOME=$user_home; fi
fi
if [[ -z "$HOME" ]]; then echo "Cannot determine the user's home directory." >&2; exit 2; fi

GOLDLAKE_PATH="$DDEV_ROOT/cpp/src-mcu/rpi/goldlake"
EMSDK_ROOT="$DDEV_ROOT/cpp/lib/emsdk"

ensure_package() {
	local package="$1"
	if dpkg -s "$package" >/dev/null 2>&1; then return 0; fi
	# Confirm the package state even after a successful installer return.
	if [[ $(id -u) -eq 0 ]]; then
		apt-get install -y "$package" || { echo "Package installation failed: $package" >&2; return 1; }
		apt-get install -y -f || { echo "Dependency repair failed after installing $package" >&2; return 1; }
	else
		install_if_not_exists "$package" --no-ask || { echo "Package installation failed: $package" >&2; return 1; }
	fi
	if ! dpkg -s "$package" >/dev/null 2>&1; then
		echo "Package installation failed: $package" >&2
		return 1
	fi
	return 0
}
ensure_repo() {
	local destination="$1" remote="$2" actual_remote
	if git -C "$destination" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
		actual_remote=$(git -C "$destination" remote get-url origin 2>/dev/null) || { echo "Repository has no origin remote: $destination" >&2; return 1; }
		if [[ "$actual_remote" != "$remote" ]]; then echo "Wrong origin in $destination: $actual_remote (expected $remote)" >&2; return 1; fi
		return 0
	fi
	if [[ -e "$destination" ]]; then echo "Destination exists but is not a Git repository: $destination" >&2; return 1; fi
	if ! git clone "$remote" "$destination"; then echo "Clone failed: $remote" >&2; return 1; fi
	actual_remote=$(git -C "$destination" remote get-url origin 2>/dev/null) || return 1
	if [[ "$actual_remote" != "$remote" ]]; then echo "Cloned repository has an unexpected origin: $actual_remote" >&2; return 1; fi
	return 0
}

echo "Checking repository access..."
git_check_repo "$GOLDLAKE_REPO"
repo_status=$?
if [[ $repo_status -ne 0 ]]; then echo "Goldlake repository check failed (status $repo_status); no packages were installed." >&2; exit 1; fi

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
	if [[ "$REPLY" =~ ^[Nn]$ ]]; then exit 1; fi
	git_check_repo "$EMSDK_REPO"
	repo_status=$?
	if [[ $repo_status -ne 0 ]]; then echo "emsdk repository check failed (status $repo_status); no packages were installed." >&2; exit 1; fi
	INSTALL_EMSDK=1
fi

ensure_package mesa-common-dev || exit 1
ensure_package libx11-dev || exit 1
ensure_package libxrandr-dev || exit 1
ensure_package libxinerama-dev || exit 1
ensure_package libxi-dev || exit 1
ensure_package libgbm-dev || exit 1
ensure_package libsdbus-c++-dev || exit 1
ensure_package doxygen || exit 1
if [[ "$OSTYPE" == linux* ]]; then ensure_package libxcursor-dev || exit 1; fi
if [[ ! -x "$EMSDK_ROOT/emsdk" ]]; then ensure_package bzip2 || exit 1; fi

mkdir -p "$(dirname -- "$GOLDLAKE_PATH")" "$(dirname -- "$EMSDK_ROOT")" || exit 1
ensure_repo "$GOLDLAKE_PATH" "$GOLDLAKE_REPO" || exit 1
if [[ $INSTALL_EMSDK -eq 1 ]]; then
	ensure_repo "$EMSDK_ROOT" "$EMSDK_REPO" || exit 1
	echo -e "\e[33mInstall and activate emsdk\e[0m"
	if ! (cd "$EMSDK_ROOT" && EMSDK_QUIET=1 ./emsdk install latest); then echo "emsdk install failed." >&2; exit 1; fi
	if ! (cd "$EMSDK_ROOT" && EMSDK_QUIET=1 ./emsdk activate latest --permanent); then echo "emsdk activation failed." >&2; exit 1; fi
fi

shell_rc="$HOME/.bashrc"
if [[ ! -f "$shell_rc" ]]; then
	if [[ -f "$HOME/.zshrc" ]]; then shell_rc="$HOME/.zshrc"; else shell_rc="$HOME/.profile"; fi
fi
touch "$shell_rc" || { echo "Cannot update $shell_rc" >&2; exit 1; }

# Remove the hardcoded block written by older versions.
if grep -Fq '/home/fabio/Dev/cpp/lib/emsdk/emsdk_env.sh' "$shell_rc"; then
	sed -i '/^# Emscripten SDK$/,/^fi$/d' "$shell_rc" || exit 1
fi
managed_marker="# Managed Emscripten SDK environment (install-goldlake-dev.sh)"
printf -v emsdk_env_path '%q' "$EMSDK_ROOT/emsdk_env.sh"
if grep -Fqx "$managed_marker" "$shell_rc" && ! grep -Fqx "if [ -f $emsdk_env_path ]; then" "$shell_rc"; then
	sed -i '/^# Managed Emscripten SDK environment (install-goldlake-dev.sh)$/,/^fi$/d' "$shell_rc" || exit 1
fi
if ! grep -Fqx "$managed_marker" "$shell_rc"; then
	{
		printf '\n%s\n' "$managed_marker"
		printf 'if [ -f %s ]; then\n' "$emsdk_env_path"
		printf '    EMSDK_QUIET=1 . %s\n' "$emsdk_env_path"
		printf 'fi\n'
	} >> "$shell_rc" || { echo "Cannot update $shell_rc" >&2; exit 1; }
fi
if [[ -z "$EMSDK" ]]; then echo 'Restart your shell to load Emscripten, or source the updated shell configuration.'; fi
