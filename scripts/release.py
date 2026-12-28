# SPDX-License-Identifier: AGPL-3.0-only
"""Verify this run's packages before creating a draft and optionally publishing."""
import hashlib
import json
import os
import re
import subprocess
import tempfile
import zipfile
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

BOARDS = {"xiao-rp2350-2mb": "Seeed XIAO RP2350", "pico2": "Raspberry Pi Pico 2",
          "pico2w": "Raspberry Pi Pico 2 W", "waveshare-rp2350-zero": "Waveshare RP2350-Zero"}
FEATURES = {"strict_config": "strict-config", "strong_pin": "strong-pin",
            "pqc": "advertise-pqc", "always_uv": "always-uv",
            "strict_up": "strict-up", "fips": "fips-profile"}
LABELS = dict(zip(FEATURES, ["Strict configuration writes", "Strong PIN",
              "Advertise PQC algorithms", "Always UV", "Strict UP", "FIPS-style profile"]))
LABELS.update(rebuild="Rebuild and compare", include_elf="Include ELF files")
SOURCE = "upstream-source.tar.gz"
BUNDLE = "build-provenance.intoto.jsonl"


def gh(*args):
    return subprocess.check_output(["gh", *args], text=True)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def manifest(files):
    return "".join(f"{digest(data)}  {name}\n" for name, data in sorted(files.items())).encode()


def next_tag(base, occupied):
    numbers = [int(m[1] or 0) for tag in occupied
               if (m := re.fullmatch(re.escape(base) + r"(?:-rc(\d+))?", tag))]
    return base if not numbers else f"{base}-rc{max(numbers)+1}"


def verify(board, opts, env, repo):
    prefix = f"rs-key-{env['TAG']}-{board}-verified-{env['GITHUB_RUN_ID']}-"
    # Successful boards may be from a previous attempt after re-running failed jobs.
    candidates = [p for p in Path("incoming").glob(prefix + "*.zip")
                  if p.stem[len(prefix):].isdigit()]
    if not candidates:
        raise ValueError(f"Missing verified package for {board}")
    package = max(candidates, key=lambda p: int(p.stem[len(prefix):]))
    subjects = ["firmware.uf2", "recovery/rsk-wipe.uf2"]
    if opts["include_elf"]:
        subjects += ["firmware.elf", "recovery/rsk-wipe.elf"]
    expected = set(subjects) | {SOURCE, BUNDLE, "build-info.json", "build-report.txt",
                                "partition-table.json", "UPSTREAM-LICENSE", "Cargo.lock",
                                "flake.lock", "SHA256SUMS"}
    with zipfile.ZipFile(package) as z:
        names = [i.filename for i in z.infolist() if not i.is_dir()]
        if set(names) != expected or len(names) != len(expected):
            raise ValueError(f"Unexpected ZIP contents for {board}")
        files = {name: z.read(name) for name in names}
    sums = files.pop("SHA256SUMS")
    if sorted(sums.splitlines()) != sorted(manifest(files).splitlines()):
        raise ValueError(f"Checksum mismatch for {board}")
    info = json.loads(files["build-info.json"])
    checks = {"BOARD_ID": board, "UPSTREAM_TAG": env["TAG"], "UPSTREAM_COMMIT": env["COMMIT"],
              "GITHUB_SHA": env["GITHUB_SHA"], "GITHUB_RUN_ID": env["GITHUB_RUN_ID"],
              "FEATURES": ",".join(v for k, v in FEATURES.items() if opts[k]),
              "REBUILD": str(opts["rebuild"]).lower(), "INCLUDE_ELF": str(opts["include_elf"]).lower()}
    for key, value in checks.items():
        if info.get(key) != value:
            raise ValueError(f"{board}: inconsistent {key}")
    with tempfile.TemporaryDirectory() as tmp:
        bundle = Path(tmp, BUNDLE)
        bundle.write_bytes(files[BUNDLE])
        for name in subjects:
            path = Path(tmp, name)
            path.parent.mkdir(exist_ok=True)
            path.write_bytes(files[name])
            gh("attestation", "verify", str(path), "--repo", repo, "--bundle", str(bundle),
               "--source-digest", env["GITHUB_SHA"])
    return files, package


def main():
    env = os.environ
    opts = json.loads(env["OPTIONS"])
    repo, version, selected = env["GITHUB_REPOSITORY"], env["TAG"], env["BOARD_ID"]
    if not re.fullmatch(r"v\d+\.\d+\.\d+", version) or env["RELEASE_MODE"] not in ("Draft", "Publish"):
        raise ValueError("Invalid release inputs")
    all_boards = selected == "all"
    boards = BOARDS if all_boards else {selected: BOARDS[selected]}
    api = f"repos/{repo}"
    out = Path("assets")
    out.mkdir()
    source_hash = None
    for board in boards:
        files, package = verify(board, opts, env, repo)
        if not all_boards:
            (out / f"{board}.zip").write_bytes(package.read_bytes())
            continue
        source = files.pop(SOURCE)
        if source_hash is None:
            source_hash = digest(source)
            (out / SOURCE).write_bytes(source)
        elif digest(source) != source_hash:
            raise ValueError("Inconsistent upstream source archives")
        files["SHA256SUMS"] = manifest(files)
        with zipfile.ZipFile(out / f"{board}.zip", "w", zipfile.ZIP_DEFLATED) as z:
            for name, data in files.items():
                z.writestr(name, data)

    today = datetime.now(ZoneInfo("Asia/Taipei")).date()
    base = f"{version}-{today:%Y%m%d}" + ("" if all_boards else f"-{selected}")
    taken = set()
    for endpoint, field in [("tags", "name"), ("releases", "tag_name")]:
        taken.update(gh("api", "--paginate", f"{api}/{endpoint}?per_page=100",
                        "--jq", f".[].{field}").splitlines())
    tag = next_tag(base, taken)
    title = f"RS-Key {version} — {tag[len(version)+1:]}"
    stamp = f"{today:%Y%m%d}" + tag[len(base):]
    assets = {board: f"rs-key-{version}-{board}-{stamp}.zip" for board in boards}
    for board, filename in assets.items():
        (out / f"{board}.zip").rename(out / filename)
    if all_boards:
        source_name = f"rs-key-{version}-upstream-source-{stamp}.tar.gz"
        (out / SOURCE).rename(out / source_name)
    (out / "SHA256SUMS").write_bytes(manifest({p.name: p.read_bytes() for p in out.iterdir()}))
    url = f"https://github.com/{repo}"
    upstream = "https://github.com/RS-Key/RS-Key"
    def link(name):
        return f"[{name}]({url}/releases/download/{tag}/{name})"
    notes = [
        "Unofficial RS-Key firmware built from unmodified upstream source.", "",
        "> [!WARNING]", "> Flash only `firmware.uf2` for a normal installation on an unprovisioned board.",
        "> **Running `recovery/rsk-wipe.uf2` erases the entire flash, including credentials.**",
        "> Images are unsigned. Secure Boot devices require local signing. No hardware tests were performed.",
        "", "### Build information", "",
        f"- Upstream [{version}]({upstream}/releases/tag/{version}) · [`{env['COMMIT'][:12]}`]({upstream}/commit/{env['COMMIT']})",
        f"- Builder [`{env['GITHUB_SHA'][:12]}`]({url}/commit/{env['GITHUB_SHA']})",
        f"- Date {today} (Asia/Taipei)", "", "### Build configuration", "",
        "| Option | Status |", "|---|---|",
        *[f"| {label} | {'Enabled' if opts[key] else 'Disabled'} |" for key, label in LABELS.items()],
        "", "### Downloads", "", "| Board | Flash | Package |", "|---|---|---|"]
    for board, label in boards.items():
        name = assets[board]
        notes.append(f"| {label} | {2 if board=='xiao-rp2350-2mb' else 4} MiB | {link(name)} |")
    if all_boards:
        notes += ["", "Shared upstream source: " + link(source_name)]
    notes += ["", "### Verification", "",
              "GitHub-verified upstream tag, storage and SRAM checks, checksums and build provenance passed.",
              "Rebuild comparison passed." if opts["rebuild"] else "Rebuild comparison was disabled.",
              "", f"Check {link('SHA256SUMS')} before extraction. See the [installation guide]({url}/blob/{env['GITHUB_SHA']}/README.md)."]
    result = json.loads(gh("api", f"{api}/releases", "-f", f"tag_name={tag}", "-f",
                           f"target_commitish={env['GITHUB_SHA']}", "-f", f"name={title}",
                           "-f", "body="+"\n".join(notes), "-F", "draft=true", "-F", "prerelease=false"))
    endpoint = f"{api}/releases/{result['id']}"
    gh("release", "upload", tag, *map(str, sorted(out.iterdir())), "--repo", repo)
    current = json.loads(gh("api", endpoint))
    remote = {a["name"]: (a["state"], a["digest"]) for a in current["assets"]}
    local = {p.name: ("uploaded", "sha256:" + digest(p.read_bytes())) for p in out.iterdir()}
    if not current["draft"] or remote != local:
        raise ValueError("Release assets failed verification")
    if env["RELEASE_MODE"] == "Publish":
        current = json.loads(gh("api", "-X", "PATCH", endpoint, "-F", "draft=false", "-F", "prerelease=false"))
    print(current["html_url"])


if __name__ == "__main__":
    main()
