# shellcheck shell=bash
# D200 profile — Jio JHSD200 v3 ("franklin"), Bluebank board. This is the ORIGINAL
# target of Massacre80/franklin-twrp. Values from that repo's release + analysis.
# Sourced by flash-twrp.sh after the model is detected.

PROFILE_NAME="JHSD200 (D200)"
EXPECT_MODEL="JHSD200"

# --- TWRP image for this model ------------------------------------------------
# D200 uses the upstream Massacre80 release image AS-IS (it is built for this board).
# It is NOT redistributed here — download it from the repo's Releases and drop it in
# images/, or pass --image. See images/README.md.
IMAGE_DEFAULT="images/franklin-twrp-3.7.1_12-20261202.img"
IMAGE_SHA256="d6ba93120ffe9d7da9b90561d74147b80a8f66ae1956c1b07de64b5499910f1f"  # full digest from the GitHub release
IMAGE_SIZE=25165824
IMAGE_SHA256_ALT=""

# --- stock recovery (for restore-on-failure) ----------------------------------
# D200 stock recovery hash is device-build specific; the toolkit backs YOURS up live
# before flashing and restores THAT on failure, so no fixed hash is pinned here.
STOCK_RECOVERY_SHA256=""

# --- back-button / recovery key programming -----------------------------------
# Same as the original repo: D200 remote map (IR custom code 0xfb04). The rear
# recovery key and gpio_keypad layout are the D200 device-tree ones shipped in the
# upstream image; this toolkit does not alter them.
RECOVERY_REMOTE_TAB="remote.tab1"
RECOVERY_IR_CODE="0xfb04"          # D200 remote custom code (upstream repo value)
REAR_KEY_GPIO="GPIOE_2"
REAR_KEY_NOTE="Power off, hold the rear pin-hole button (arrow mark near a bottom leg), plug power in, release at the logo."
