#!/usr/bin/env bash
set -euo pipefail

# Guida allo script
# -----------------
# Configura l'ambiente di sviluppo Goldlake installando i componenti mancanti.
# Lo schema seguente mostra il flusso principale:
#
#   install-goldlake-dev.sh
#       |
#       +--> Verifica/crea goldlake
#       |       |
#       |       +--> Clona il repository solo se necessario
#       |
#       +--> Verifica/installa Emscripten SDK
#       |       |
#       |       +--> Aggiorna e attiva SDK latest
#       |       +--> Configura ~/.bashrc
#       |
#       +--> Verifica/installa dipendenze grafiche e di sviluppo
#               |
#               +--> mesa-common-dev
#               +--> librerie X11, Xrandr, Xi, Xinerama e Xcursor
#               +--> libgbm-dev
#               +--> libsdbus-c++-dev
#               +--> doxygen
#
# Il script e' pensato per essere rilanciato: repository, directory, righe
# .bashrc e pacchetti gia' presenti vengono normalmente lasciati invariati.


VERSION=1.1.0

## Use lib.sh as functions library
# Full path of the current script
THIS=`readlink -f "${BASH_SOURCE[0]}" 2>/dev/null||echo $0`
# The directory where current script resides
DIR=`dirname "${THIS}"`
# Include script library ('Dot' means 'source', i.e. 'include':)
echo "Using $DIR/lib.sh"
source "$DIR/lib.sh"

usage() {
	cat <<'EOF'
Uso:
  install-goldlake-dev.sh [--check] [--yes]

--check  Verifica lo stato senza installare o modificare.
--yes    Non chiede conferme durante l'installazione.
EOF
}

CHECK_ONLY=0
ASSUME_YES=0
for arg in "$@"; do
	case "$arg" in
		--check) CHECK_ONLY=1 ;;
		--yes) ASSUME_YES=1 ;;
		-h|--help) usage; exit 0 ;;
		*) echo "Opzione sconosciuta: $arg" >&2; usage >&2; exit 2 ;;
	esac
done

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
APP_DIR=$(cd -- "$SCRIPT_DIR/../.." && pwd)
CPP_ROOT=$(cd -- "$APP_DIR/../../../" && pwd)
GOLDLAKE_ROOT=${GOLDLAKE_ROOT:-$APP_DIR}
DDEV_ROOT=${DDEV_ROOT:-$(cd -- "$CPP_ROOT/.." && pwd)}
EMSDK_ROOT=${EMSDK_ROOT:-"$CPP_ROOT/lib/emsdk"}

if [[ $CHECK_ONLY -eq 0 && $ASSUME_YES -eq 0 && ! -t 0 ]]; then
	echo "Lo script richiede conferme ma stdin non è un terminale. Usa --yes o --check." >&2
	exit 2
fi

#################################### entry-point ####################################
if [[ -d "$GOLDLAKE_ROOT/.git" ]]; then
	echo -e "Checking for \e[33m$GOLDLAKE_ROOT\e[0m repo \e[32mOK\e[0m"
elif [[ $CHECK_ONLY -eq 1 ]]; then
	echo -e "\e[33mRepository Goldlake mancante: $GOLDLAKE_ROOT\e[0m"
else
	dir_create_if_not_exists "$(dirname "$GOLDLAKE_ROOT")"
	git_clone_if_not_exists "$GOLDLAKE_ROOT" git@gitlab.com:durydevelop/cpp/src-mcu/rpi/goldlake.git
fi

if [[ ! -d "$EMSDK_ROOT/.git" ]]; then
	if [[ $CHECK_ONLY -eq 1 ]]; then
		echo -e "\e[33mEMSDK non installato: $EMSDK_ROOT\e[0m"
	else
		if [[ $ASSUME_YES -eq 0 ]]; then
			read -r -p "emsdk non è installato. Installarlo? [Y/n] " REPLY
			echo
			if [[ $REPLY =~ ^[Nn]$ ]]; then
				exit 1
			fi
		fi
		install_if_not_exists bzip2 --no-ask
		dir_create_if_not_exists "$(dirname "$EMSDK_ROOT")"
		git_clone_if_not_exists "$EMSDK_ROOT" https://github.com/emscripten-core/emsdk.git
	fi
fi

if [[ -d "$EMSDK_ROOT/.git" && $CHECK_ONLY -eq 0 ]]; then
	EMSDK_QUIET=1
	if [[ ! -f "$EMSDK_ROOT/emsdk_env.sh" || ! -f "$EMSDK_ROOT/.emscripten" ]]; then
		echo -e "\e[33mInstall and activate emsdk latest\e[0m"
		(
			cd "$EMSDK_ROOT"
			./emsdk install latest
			./emsdk activate latest --permanent
		)
	fi
fi

if [[ $CHECK_ONLY -eq 0 && -f "$EMSDK_ROOT/emsdk_env.sh" ]]; then
	replace_managed_block \
		"$HOME/.bashrc" \
		"GOLDLAKE EMSDK" \
		$'if [ -f "'"$EMSDK_ROOT"'/emsdk_env.sh" ]; then\n    EMSDK_QUIET=1 . "'"$EMSDK_ROOT"'/emsdk_env.sh"\nfi'
	if [[ -z "${EMSDK:-}" ]]; then
		echo -e "\e[38;5;9mYou need to restart your shell or run: source ~/.bashrc\e[0m"
	fi
elif [[ $CHECK_ONLY -eq 1 && -f "$EMSDK_ROOT/emsdk_env.sh" ]]; then
	echo -e "\e[32mEMSDK installato: $EMSDK_ROOT\e[0m"
fi

PACKAGES=(mesa-common-dev libx11-dev libxrandr-dev libxinerama-dev libxi-dev libgbm-dev libsdbus-c++-dev doxygen)
if [[ "$OSTYPE" == linux* ]]; then
	PACKAGES+=(libxcursor-dev)
fi

for pkg in "${PACKAGES[@]}"; do
	if [[ $CHECK_ONLY -eq 1 ]]; then
		if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q '^install ok installed$'; then
			echo -e "\e[32mOK\e[0m $pkg"
		else
			echo -e "\e[33mMISSING\e[0m $pkg"
		fi
	else
		install_if_not_exists "$pkg" --no-ask
	fi
done
