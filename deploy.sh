#!/usr/bin/env bash
# Copie l'addon dans le dossier AddOns de WoW Forever (puis /reload en jeu)
set -euo pipefail
DEST="/mnt/d/Battle.net/World of Warcraft/_forever_/Interface/AddOns/ForgeProfit"
SRC="$(cd "$(dirname "$0")" && pwd)/ForgeProfit"
mkdir -p "$DEST"
cp "$SRC"/*.toc "$SRC"/*.lua "$DEST"/
echo "ForgeProfit déployé dans $DEST"
