#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
bin_dir="$HOME/.local/bin"

"$project_root/Scripts/build-app.sh" release

source "${DOTFILES_DIR:-$HOME/Projects/dotfiles}/lib/install-mac.zsh"
MAC_APP_NAME="Flyder"
MAC_SOURCE_APP="$project_root/.build/app/Flyder.app"
mac_install_app

mkdir -p "$bin_dir"
ln -sfn "$MAC_INSTALL_DIR/Flyder.app/Contents/MacOS/flyder-cli" "$bin_dir/flyder"
print -- "CLI command: $bin_dir/flyder"
