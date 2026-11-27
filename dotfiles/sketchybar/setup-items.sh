#!/bin/bash

# Lua has already created the Spaces and focused-app items.
ITEM_DIR="$CONFIG_DIR/items"

source "$ITEM_DIR"/keyboard_mode.sh

# -- Right Side Items, added right to left --
source "$ITEM_DIR"/calendar.sh
source "$ITEM_DIR"/wifi.sh
source "$ITEM_DIR"/vpn.sh
source "$ITEM_DIR"/mic.sh
source "$ITEM_DIR"/volume.sh
source "$ITEM_DIR"/battery.sh
source "$ITEM_DIR"/ram.sh
source "$ITEM_DIR"/cpu.sh

# -- Shared backgrounds, after their members exist --
source "$ITEM_DIR"/brackets.sh
