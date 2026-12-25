# shellcheck shell=bash
# C200 profile — Jio JHSC200 ("franklin"), SDMC board. Values verified on a real JHSC200.
# Sourced by flash-twrp.sh after the model is detected.

PROFILE_NAME="JHSC200 (C200)"
EXPECT_MODEL="JHSC200"

# --- TWRP image for this model ------------------------------------------------
# The C200 image is a repack of Massacre80's franklin-twrp: TWRP userspace on the
# JHSC200 stock recovery kernel+DTB, C200 remote map, flashimg stripped from
# vbmeta/dtbo, display + BCB-safety services added. Built by repack/.
# Default path is relative to the toolkit; override with --image.
IMAGE_DEFAULT="../tools/twrp_repack/out/twrp-3.7.1_12-jhsc200-repack.img"
IMAGE_SHA256="16fd07ef65e84219aa4886db74cff776e074db838a42350e2221fa563e168779"  # tested v2 (display fix)
IMAGE_SIZE=25165824
# If that file is missing, flash-twrp.sh builds the image from this box's stock recovery and
# Massacre80's release, which it offers to download (see get_upstream there).
# Other known-good C200 builds accepted by the verifier (older, still bootable):
IMAGE_SHA256_ALT="266243846de5f9ae938ba09478545ec68f700914484a04b3dae55047088d0ede"  # v1 (no display fix)

# --- stock recovery (for restore-on-failure) ----------------------------------
STOCK_RECOVERY_SHA256="07ec1087926289ab733f5389405492bcb84a09dae95f3d72bc7c968a418264c4"  # 11.4.5

# --- back-button / recovery key programming -----------------------------------
# On C200 the rear pin-hole button is the U-Boot upgrade key on GPIOE_2 (held at
# cold boot -> recovery). We do NOT reflash that GPIO; it is firmware behaviour.
# What differs per model, and what this profile selects, is the recovery's
# IR/remote key map so the on-screen Back/OK keys match this box's remote.
RECOVERY_REMOTE_TAB="remote.tab1"
RECOVERY_IR_CODE="0xf708"          # C200 remote custom code (this box). D200 repo uses 0xfb04.
REAR_KEY_GPIO="GPIOE_2"            # upgrade/recovery key, cold-boot-hold entry
REAR_KEY_NOTE="Power off, hold the rear pin-hole button (arrow mark near a bottom leg), plug power in, release at the logo."
