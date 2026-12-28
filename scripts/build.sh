#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root/upstream"
case "$BOARD_ID" in
  xiao-rp2350-2mb) board=seeed-xiao; flash=2M; kv=896K; start=00100000; end=00200000; led=ws2812; pin=22; order=grb; power=23; usr=25 ;;
  pico2) board=""; flash=4M; kv=1408K; start=00280000; end=00400000; led=gpio; pin=25; order=rgb; power=none; usr=none ;;
  pico2w) board=""; flash=4M; kv=1408K; start=00280000; end=00400000; led=none; pin=""; order=rgb; power=none; usr=none ;;
  waveshare-rp2350-zero) board=""; flash=4M; kv=1408K; start=00280000; end=00400000; led=ws2812; pin=16; order=rgb; power=none; usr=none ;;
  *) echo "Unknown board" >&2; exit 1 ;;
esac
features=()
for pair in "strict-config:$STRICT_CONFIG" "strong-pin:$STRONG_PIN" "advertise-pqc:$PQC" "always-uv:$ALWAYS_UV" "strict-up:$STRICT_UP" "fips-profile:$FIPS"; do
  case "${pair#*:}" in
    true) features+=("${pair%:*}") ;;
    false) ;;
    *) exit 1 ;;
  esac
done
feature_csv=$(IFS=,; echo "${features[*]}")
unset FAKE_MKEK FAKE_DEVK FEATURES RSK_TZ_NO_TOUCH RSK_TZ_GATEWAY_PROBES RSK_TZ_PROBE_ADDRESS RSK_TZ_DISPLAY
export BOARD="$board" FLASH_SIZE="$flash" KVMAIN="$kv" LED_KIND="$led"
if [[ -n "$pin" ]]; then
  export LED_PIN="$pin"
else
  unset LED_PIN
fi
export LED_ORDER="$order" LED_POWER_PIN="$power" USR_LED_PIN="$usr" USR_LED_ACTIVE_HIGH=0
export VIDPID=RSKey PRESENCE_PIN=bootsel FEATURES="$feature_csv"
python3 - <<'PY'
import os,tomllib
with open("firmware/Cargo.toml","rb") as f: features=tomllib.load(f)["features"]
for x in filter(None,os.environ["FEATURES"].split(",")):
    if x not in features: raise SystemExit("Unsupported upstream feature: "+x)
PY
out=$(nix build --impure .#firmware --no-link --print-out-paths)
if [[ "$REBUILD" == true ]]; then
  nix build --impure .#firmware --rebuild --no-link
fi
mkdir -p "$root/dist"
cp "$out/firmware.elf" "$root/dist/firmware.elf"
cp "$out/firmware.uf2" "$root/dist/firmware.uf2"
# The upstream SRAM-only recovery tool is separate from the firmware.
# It currently drives WS2812 only, so on GPIO/no-LED boards opt out.
wipe_led_kind="$LED_KIND"
wipe_led_pin="${LED_PIN:-16}"
if [[ "$wipe_led_kind" != ws2812 ]]; then wipe_led_kind=none; fi
export WIPE_LED_KIND="$wipe_led_kind"
wipe_target="$PWD/target/custom-wipe"
build_wipe() {
  local board_env=()
  if [[ -n "$board" ]]; then board_env=("BOARD=$board"); fi
  nix develop -c env -u BOARD "${board_env[@]}" FLASH_SIZE="$flash" \
    LED_KIND="$wipe_led_kind" LED_PIN="$wipe_led_pin" LED_ORDER="$order" \
    CARGO_TARGET_DIR="$wipe_target" \
    cargo build --locked --release -p rsk-wipe --target thumbv8m.main-none-eabihf
}
# An explicit pin/flash size avoids falling back to an empty BOARD preset.
build_wipe
cp "$wipe_target/thumbv8m.main-none-eabihf/release/rsk-wipe" "$root/dist/rsk-wipe.elf"
if [[ "$REBUILD" == true ]]; then
  rm -rf -- "$wipe_target"
  build_wipe
  cmp "$root/dist/rsk-wipe.elf" "$wipe_target/thumbv8m.main-none-eabihf/release/rsk-wipe"
fi
nix develop -c bash "$root/scripts/verify.sh" "$root/dist" "$start" "$end"
mkdir "$root/dist/recovery"
mv "$root/dist/rsk-wipe."{elf,uf2} "$root/dist/recovery/"
case "$INCLUDE_ELF" in
  true) ;;
  false) rm "$root/dist/firmware.elf" "$root/dist/recovery/rsk-wipe.elf" ;;
  *) exit 1 ;;
esac
git archive --format=tar.gz --prefix="RS-Key-$UPSTREAM_TAG/" -o "$root/dist/upstream-source.tar.gz" "$UPSTREAM_COMMIT"
cp LICENSE "$root/dist/UPSTREAM-LICENSE"
cp flake.lock "$root/dist/flake.lock"
cp Cargo.lock "$root/dist/Cargo.lock"
python3 - "$root/dist" <<'PY'
import json,os,sys,pathlib
p=pathlib.Path(sys.argv[1])
keys=["UPSTREAM_TAG","UPSTREAM_COMMIT","BOARD_ID","BOARD","FLASH_SIZE","KVMAIN","LED_KIND","LED_PIN","LED_ORDER","LED_POWER_PIN","USR_LED_PIN","USR_LED_ACTIVE_HIGH","VIDPID","PRESENCE_PIN","FEATURES","REBUILD","GITHUB_SHA","GITHUB_RUN_ID","GITHUB_RUN_ATTEMPT","WIPE_LED_KIND","INCLUDE_ELF"]
info={k:os.environ[k] if k != "LED_PIN" else os.environ.get(k) for k in keys}
info.update({"recovery_uf2":"recovery/rsk-wipe.uf2","recovery_elf":"recovery/rsk-wipe.elf" if info["INCLUDE_ELF"]=="true" else None,"secure_boot_signing":False,"otp_provisioning":False,"upstream_source":"https://github.com/RS-Key/RS-Key","builder_source":"https://github.com/"+os.environ["GITHUB_REPOSITORY"]+"/tree/"+os.environ["GITHUB_SHA"],"runtime_tested":False})
(p/"build-info.json").write_text(json.dumps(info,indent=2)+"\n")
PY
(cd "$root/dist"; sha256sum firmware.* recovery/rsk-wipe.* partition-table.json build-report.txt build-info.json upstream-source.tar.gz UPSTREAM-LICENSE flake.lock Cargo.lock > SHA256SUMS)
