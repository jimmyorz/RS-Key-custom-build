# RS-Key Custom Build

Unofficial firmware builder for [RS-Key](https://github.com/RS-Key/RS-Key). Builds upstream stable release source with its pinned Nix toolchain, without patching the firmware. Not an official RS-Key release, security certification or hardware test.

> [!WARNING]
> For normal updates use only the matching firmware. **Running `recovery/rsk-wipe.uf2` erases all flash, including credentials and firmware.** Never select it for an update. Both images are unsigned. For Secure Boot keep ELF files enabled and sign locally.

## Usage

Both workflows are manual. The shared `firmware.yml` worker can only be called by another workflow.

### Single board

1. Open [Actions → Build Single Firmware](https://github.com/jimmyorz/RS-Key-custom-build/actions/workflows/build.yml).
2. Choose **Run workflow**, branch **main**.
3. Enter `latest` for the latest stable release, or an exact stable tag such as `v0.5.0`.
4. Choose a board and feature options, then run.
5. After the build and attestation jobs succeed, download the ZIP whose filename contains `-verified-` from the run's **Artifacts** section. The earlier ZIP is an intermediate build package.
6. Extract the verified ZIP once, check its contents and verify the firmware before flashing. If publish is checked, a **draft** Release containing the same verified ZIP is created; review and publish manually if desired.

### All boards

Open [Build All Firmware](https://github.com/jimmyorz/RS-Key-custom-build/actions/workflows/build-all.yml) and choose **Run workflow**. Select one stable version and one set of options for all four boards. The matrix checks the same signed tag object and commit on each runner. A failed board does not cancel the others, but blocks the entire release.

- **Publish** (default) stages a draft and publishes only after all uploaded assets match their local SHA-256 digests.
- **Draft** leaves the verified release for manual review.
- **Artifacts only** skips release creation.

Release dates use Asia/Taipei at packaging time. For example, `RS-Key v0.5.1 — 20261229` uses tag `v0.5.1-20261229`. Repeated releases for the same version that day append `-rc1`, `-rc2`, etc. These are build counters, not prereleases. Existing tags and drafts reserve names. If uploading fails, inspect the incomplete draft before retrying. Single-board drafts use a separate board suffix and keep the full verified ZIP.

Release ZIPs use `rs-key-<version>-<board>-<YYYYMMDD>[-rcN].zip` for both workflows. For example, a second XIAO build that day uses `rs-key-v0.5.1-xiao-rp2350-2mb-20261229-rc1.zip`.

All-board release assets (example):

```text
rs-key-v0.5.1-xiao-rp2350-2mb-20261229.zip
rs-key-v0.5.1-pico2-20261229.zip
rs-key-v0.5.1-pico2w-20261229.zip
rs-key-v0.5.1-waveshare-rp2350-zero-20261229.zip
rs-key-v0.5.1-upstream-source-20261229.tar.gz
SHA256SUMS
```

The release manifest covers the ZIPs and shared source archive. On macOS, download all six files together and run `shasum -a 256 -c SHA256SUMS`, or compare the digest of your selected ZIP to its entry. Each ZIP has a separate internal manifest. Actions ZIPs keep the complete source archive.

No fork synchronization or local compiler is needed. Review upstream release notes before each update.

## Boards

| Board ID | Board | Flash | KVMAIN | LED | Presence |
|---|---|---|---|---|---|
| `xiao-rp2350-2mb` | Seeed XIAO RP2350 | 2 MiB | 896 KiB | WS2812 GPIO22, GRB, power GPIO23; GPIO25 user LED held off | BOOTSEL |
| `pico2` | Raspberry Pi Pico 2 (non-W) | 4 MiB | 1408 KiB | GPIO25 | BOOTSEL |
| `pico2w` | Raspberry Pi Pico 2 W (hardware unverified) | 4 MiB | 1408 KiB | Disabled (CYW43439) | BOOTSEL |
| `waveshare-rp2350-zero` | Waveshare RP2350-Zero (4 MiB) | 4 MiB | 1408 KiB | WS2812 GPIO16, RGB | BOOTSEL |

Seeed XIAO RP2350 is the primary and default board and uses the existing upstream `seeed-xiao` board configuration.

**Pico 2 W:** Hardware support is experimental and has not yet been verified on physical hardware. Its onboard LED is controlled by the CYW43439 wireless chip rather than RP2350 GPIO25. This build disables LED status indication (`LED_KIND=none`, `LED_PIN` unset) and does not integrate the CYW43 driver or enable Wi-Fi/Bluetooth. BOOTSEL remains the physical presence input; follow host-side prompts when a button press is required. The flash and storage layout is identical to Pico 2.

The storage layout is fixed at 1 MiB firmware / 896 KiB KVMAIN / 128 KiB KVCNT for XIAO, or 2560 KiB / 1408 KiB / 128 KiB for the 4 MiB boards. Do not flash a different geometry onto a provisioned device.

## Options

| Option | Default | Effect |
|---|---|---|
| strict_config | true | Authorize sensitive configuration writes |
| strong_pin | true | Stronger PIN policy, six code point minimum |
| pqc | false | Advertise ML-DSA; native negotiation remains upstream-defined |
| always_uv | true | Default alwaysUv; may affect U2F |
| strict_up | false | Additional presence on silent preflight; nonstandard behavior |
| fips | false | FIPS-style restrictions, including refusal of seed export; not FIPS certification |
| rebuild | true | Nix firmware rebuild and recovery ELF clean rebuild comparison |
| include_elf | true | Include both ELF files after validation. Disable to package only the UF2 images and supporting files. |
| publish | false | Single board only: create a draft after checks |
| release_mode | Publish | All boards only: Publish, Draft or Artifacts only |

No no-touch, fake key, debug benchmark, Secure Boot signing or OTP provisioning options are exposed. TrustZone and the upstream partitioned image builder are retained. The upstream signed annotated tag must be verified by GitHub and resolve to the fetched commit; this is not independent local PGP verification.

## Output packages

Every successful build and attestation produces two explicitly named ZIP files. They are uploaded as-is, not wrapped in a second ZIP archive.

| Package | Purpose |
|---|---|
| `rs-key-<version>-<board>-<run-id>-<attempt>.zip` | Intermediate firmware build and static validation results |
| `rs-key-<version>-<board>-verified-<run-id>-<attempt>.zip` | Final package containing the same build results plus GitHub build provenance; use this one |

Example (illustrative filenames using the first build's run identifiers):

```text
rs-key-v0.5.0-xiao-rp2350-2mb-47654582654-1.zip
rs-key-v0.5.0-xiao-rp2350-2mb-verified-47654582654-1.zip
```

- `version`: upstream release tag, including the leading `v`.
- `board`: internal board ID (`xiao-rp2350-2mb`, `pico2`, `pico2w`, or `waveshare-rp2350-zero`).
- `verified`: the package includes GitHub build provenance; it is not a hardware test or a certification.
- `run-id`: GitHub's unique workflow run ID, not a timestamp.
- `attempt`: the build's run attempt, starting at 1 and increasing when the run is rerun.

The run ID and attempt distinguish builds of the same version and board. Check `build-info.json` for the selected feature settings. Actions artifacts are retained for 30 days. Only verified builds are used for Releases.

### ZIP contents

Extract the ZIP using macOS Archive Utility, Finder, Windows Explorer or another ZIP extractor. Full verified Actions ZIP layout (both ELF files are optional):

```text
firmware.uf2
firmware.elf
recovery/rsk-wipe.uf2
recovery/rsk-wipe.elf
SHA256SUMS
build-info.json
partition-table.json
build-report.txt
build-provenance.intoto.jsonl
upstream-source.tar.gz
UPSTREAM-LICENSE
flake.lock
Cargo.lock
```

| File | Purpose / how to use |
|---|---|
| `firmware.uf2` | Unsigned firmware for the selected board. This is the only file to load in the Web Flasher or copy to the BOOTSEL drive. |
| `firmware.elf` | Partitioned executable with inspection/debug information; retain for analysis or future local Secure Boot signing. Not a private key. |
| `recovery/rsk-wipe.uf2` | **Destructive SRAM recovery utility. Erases all flash when run.** |
| `recovery/rsk-wipe.elf` | Unsigned upstream SRAM-only recovery utility for the selected board's flash capacity; retain for local signing. Erases the entire flash if executed. Optional with Include ELF files. |
| `SHA256SUMS` | Plain-text SHA-256 manifest for the build files; use the checksum command below. |
| `build-info.json` | Plain-text JSON recording upstream tag, commit, board, features and workflow run. Check before flashing. |
| `partition-table.json` | Plain-text JSON recording verified flash and storage boundaries. |
| `build-report.txt` | Plain-text static validation report. |
| `build-provenance.intoto.jsonl` | GitHub provenance bundle for both UF2 images and any included ELF files, present only in the verified ZIP. |
| `upstream-source.tar.gz` | Corresponding upstream source archive; no need to extract for normal flashing. |
| `UPSTREAM-LICENSE` | Plain-text upstream license. |
| `flake.lock`, `Cargo.lock` | Pinned Nix and Rust dependency records; no action required for flashing. |

### Verify and use

1. Download the verified ZIP and extract it once.
2. Open `build-info.json` with a text editor and confirm the upstream version, board, flash size and feature settings.
3. In Terminal on macOS, change into the extracted directory and run:

```sh
shasum -a 256 -c SHA256SUMS
gh attestation verify firmware.uf2 --repo jimmyorz/RS-Key-custom-build
gh attestation verify recovery/rsk-wipe.uf2 --repo jimmyorz/RS-Key-custom-build
# Only when Include ELF files was enabled:
gh attestation verify firmware.elf --repo jimmyorz/RS-Key-custom-build
gh attestation verify recovery/rsk-wipe.elf --repo jimmyorz/RS-Key-custom-build
```

All checksum and attestation checks must succeed. GitHub CLI is needed only for provenance verification (install with `brew install gh` if needed). The verified package manifest includes the provenance bundle. GitHub CLI verifies provenance for each image. This proves our build identity, not the official upstream release signature.

4. Review `build-report.txt` and the storage layout. Open the [RS-Key Web Flasher](https://flash.rskey.dev/) in a supported Chromium browser, enter BOOTSEL mode on the matching board, and select the local `firmware.uf2` file. Alternatively, copy only `firmware.uf2` to the RP2350 BOOTSEL drive.
5. Keep the entire verified ZIP for future reference and verify device functionality before enrolling important accounts. Do not flash the ZIP, ELF or any other file.

### Secure Boot recovery image

`recovery/rsk-wipe.elf` is compiled from the same upstream tag using its Nix development shell and locked Cargo dependencies. It is not the normal firmware. Use it only for intentional full flash erasure, with the matching board and flash size. The upstream recovery utility uses WS2812 indication; it is built with LED indication disabled for Pico 2 and Pico 2 W. XIAO LED indication is not hardware-verified. Do not rely on the LED to prove erasure.

For a provisioned device, sign the recovery ELF locally using the same trusted private key and allowed rollback version as the firmware, then convert the signed ELF to UF2 with `picotool`. For a fresh board using rollback version 1, for example:

```sh
picotool seal --sign --hash recovery/rsk-wipe.elf -t elf rsk-wipe-signed.elf -t elf \
  /path/to/secure_boot_key.pem --major 1 --minor 0 --rollback 1
picotool uf2 convert rsk-wipe-signed.elf -t elf rsk-wipe-signed.uf2
picotool info -a rsk-wipe-signed.uf2
```

Check the signature, hash, rollback version and SRAM image before retaining it for recovery. Use the device's actual rollback floor for an already provisioned board. Keep the signed recovery image alongside the signed firmware before enabling Secure Boot; launching the recovery image destroys all flash credentials and firmware, not OTP fuses. No Nix or Rust installation is needed on the signing host. See [upstream production setup](https://github.com/RS-Key/RS-Key/blob/main/docs/production.md).

## Flashing and safety

Use the [RS-Key Web Flasher](https://flash.rskey.dev/) local UF2 mode or ordinary BOOTSEL flashing on a matching unprovisioned board. Keep independent account recovery methods. Test LED (on boards with LED support), presence, PIN policy, enrollment, authentication and persistence on a noncritical test account before use. Existing hardware-provisioned devices require their own compatible signing procedure; do not flash unsigned firmware to them. Do not upload signing keys, PINs, seeds, MKEK or DEVK to GitHub.

The image checks are not hardware verification or a full security audit. If a new upstream version changes the build interface or storage geometry, a build may fail and require maintenance. Never bypass a failed gate merely to get a firmware image.

Upstream: [build documentation](https://github.com/RS-Key/RS-Key/blob/main/docs/build.md), [production signing](https://github.com/RS-Key/RS-Key/blob/main/docs/production.md), [releases](https://github.com/RS-Key/RS-Key/releases).

License: AGPL-3.0-only; RS-Key and its source remain under upstream licensing.
