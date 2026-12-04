#!/usr/bin/env zsh
set -euo pipefail

APP_NAME="FlyderMobile"
SCHEME="FlyderMobile"
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED_DATA_DIR="${DERIVED_DATA_PATH:-$PROJECT_ROOT/.build/DerivedData}"

source "${DOTFILES_DIR:-$HOME/Projects/dotfiles}/lib/install-ios.zsh"

ios_install_app
