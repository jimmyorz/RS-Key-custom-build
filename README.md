# RS-Key Custom Build

Unofficial firmware builder for [RS-Key](https://github.com/TheMaxMur/RS-Key). Builds upstream stable release source with its pinned Nix toolchain, without patching the firmware. Not an official RS-Key release, security certification or hardware test.

## Usage

1. Open [Actions → Build RS-Key Firmware](https://github.com/jimmyorz/rs-key-custom-build/actions/workflows/build.yml).
2. Choose **Run workflow**, branch **main**.
3. Enter `latest` for the latest stable release, or an exact stable tag such as `v0.5.0`.
4. Choose a board and feature options, then run.
5. Only after **all required jobs succeed**, download the artifact named `verified-<run-id>-<attempt>`. The earlier build artifact is not the final attested package.
6. Extract, verify checksums, and verify provenance before flashing. If publish is checked, a **draft** Release is created; review and publish manually if desired.

No fork synchronization or local compiler is needed. Review upstream release notes before each update.

## Boards

| Actions option | Board | Flash | KVMAIN | LED | Presence |
|---|---|---|---|---|---|
| Seeed XIAO RP2350 | Seeed XIAO RP2350 | 2 MiB | 896 KiB | WS2812 GPIO22, GRB, power GPIO23; GPIO25 user LED held off | BOOTSEL |
| Raspberry Pi Pico 2 | Raspberry Pi Pico 2 (non-W) | 4 MiB | 1408 KiB | GPIO25 | BOOTSEL |
| Waveshare RP2350-Zero | Waveshare RP2350-Zero (4 MiB) | 4 MiB | 1408 KiB | WS2812 GPIO16, RGB | BOOTSEL |

**Compatibility:** Raspberry Pi Pico (RP2040) is not supported. RS-Key targets RP2350 and requires its Arm Cortex-M33 TrustZone architecture. Do not use the Pico 2 firmware on the original Pico. Seeed XIAO RP2350 uses the existing upstream `seeed-xiao` board configuration; no separate duplicate build option is needed.

The storage layout is fixed at 1 MiB firmware / 896 KiB KVMAIN / 128 KiB KVCNT for XIAO, or 2560 KiB / 1408 KiB / 128 KiB for the 4 MiB boards. Do not flash a different geometry onto a provisioned device.

## Options

| Option | Default | Effect |
|---|---|---|
| strict_config | true | Authorize sensitive configuration writes |
| strong_pin | true | Stronger PIN policy, six code point minimum |
| pqc | false | Advertise ML-DSA; native negotiation remains upstream-defined |
| always_uv | false | Default alwaysUv; may affect U2F |
| strict_up | false | Additional presence on silent preflight; nonstandard behavior |
| fips | false | FIPS-style restrictions, including refusal of seed export; not FIPS certification |
| rebuild | true | Nix rebuild comparison |
| publish | false | Create draft GitHub Release after checks |

No no-touch, fake key, debug benchmark, Secure Boot signing or OTP provisioning options are exposed. TrustZone and the upstream partitioned image builder are retained. The upstream signed annotated tag must be verified by GitHub and resolve to the fetched commit; this is not independent local PGP verification.

## Outputs

- firmware.uf2 — unsigned flash image.
- firmware.elf — unsigned partitioned executable, for inspection or future local signing.
- SHA256SUMS — checksums.
- build-info.json — source, commit, settings and run identity.
- partition-table.json and build-report.txt — static image checks.
- upstream-source.tar.gz, UPSTREAM-LICENSE, flake.lock, Cargo.lock — corresponding source and pinned dependency references.
- build-provenance.intoto.jsonl — GitHub attestation for ELF and UF2.

On macOS, from the extracted folder:

```sh
shasum -a 256 -c SHA256SUMS
gh attestation verify firmware.uf2 --repo jimmyorz/rs-key-custom-build
gh attestation verify firmware.elf --repo jimmyorz/rs-key-custom-build
```

GitHub CLI is needed only for local attestation verification (e.g. install with Homebrew). This proves our build identity, not the official upstream release signature. Review the build log, source and metadata as well.

## Flashing and safety

Use the [RS-Key Web Flasher](https://rskey.fob.wtf/) local UF2 mode or ordinary BOOTSEL flashing on a matching unprovisioned board. Keep independent account recovery methods. Test LED, presence, PIN policy, enrollment, authentication and persistence on a noncritical test account before use. Existing hardware-provisioned devices require their own compatible signing procedure; do not flash unsigned firmware to them. Do not upload signing keys, PINs, seeds, MKEK or DEVK to GitHub.

The image checks are not hardware verification or a full security audit. If a new upstream version changes the build interface or storage geometry, a build may fail and require maintenance. Never bypass a failed gate merely to get a firmware image.

Upstream: [build documentation](https://github.com/TheMaxMur/RS-Key/blob/main/docs/build.md), [production signing](https://github.com/TheMaxMur/RS-Key/blob/main/docs/production.md), [releases](https://github.com/TheMaxMur/RS-Key/releases).

License: AGPL-3.0-only; RS-Key and its source remain under upstream licensing.
