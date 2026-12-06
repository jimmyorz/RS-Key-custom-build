#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
set -euo pipefail
dist=$1; start=$2; end=$3
elf="$dist/firmware.elf"; uf2="$dist/firmware.uf2"
picotool info -a "$elf" > "$dist/build-report.txt"
picotool info -a "$uf2" >> "$dist/build-report.txt"
arm-none-eabi-nm "$elf" > "$dist/symbols.tmp"
python3 - "$dist" "$start" "$end" <<'PY'
import json,pathlib,re,struct,sys
p=pathlib.Path(sys.argv[1])
start,end=(int(x,16) for x in sys.argv[2:])
def offset(n): return n-0x10000000 if n>=0x10000000 else n
syms={}
for line in (p/"symbols.tmp").read_text().splitlines():
    a=line.split()
    if len(a)==3 and a[2] in ("__kvmain_start","__kvcnt_end"):
        syms[a[2]]=offset(int(a[0],16))
if syms!={"__kvmain_start":start,"__kvcnt_end":end}: raise SystemExit(f"Unexpected storage layout: {syms}")
report=(p/"build-report.txt").read_text()
for i,permission in [(0,"NSBOOT(rw)"),(1,"NSBOOT(-)")]:
    lines=re.findall(r"^ +partition "+str(i)+r" .*$",report,re.M)
    if len(lines)!=2 or any(permission not in x for x in lines): raise SystemExit(f"Partition {i} permission mismatch: {lines}")
    for line in lines:
        m=re.search(r"([0-9a-fA-F]{8})->([0-9a-fA-F]{8})",line)
        if not m: raise SystemExit("Missing partition bounds")
        bounds=tuple(offset(int(x,16)) for x in m.groups())
        if bounds!=((0,start) if i==0 else (start,end)): raise SystemExit(f"Partition {i} bounds mismatch: {bounds}")
data=(p/"firmware.uf2").read_bytes()
if not data or len(data)%512: raise SystemExit("Malformed UF2")
seen=set()
for pos in range(0,len(data),512):
    b=data[pos:pos+512]
    m0,m1,flags,addr,size,num,total,family=struct.unpack_from("<8I",b)
    if (m0,m1,struct.unpack_from("<I",b,508)[0])!=(0x0A324655,0x9E5D5157,0x0AB16F30): raise SystemExit("UF2 magic mismatch")
    if not 0<size<=476 or total!=len(data)//512 or num>=total or num in seen: raise SystemExit("UF2 block mismatch")
    seen.add(num)
    if flags&1 or not (0x10000000<=addr and addr+size<=0x10000000+start): raise SystemExit(f"UF2 writes outside firmware: {addr:#x}")
(p/"partition-table.json").write_text(json.dumps({"address_basis":"flash offsets","firmware":{"start":0,"end_exclusive":start,"bootloader":"rw"},"store":{"start":start,"end_exclusive":end,"bootloader":"denied"},"verified_against":"ELF symbols and picotool ELF/UF2 inspection"},indent=2)+"\n")
(p/"symbols.tmp").unlink()
PY
grep -aq led_block "$elf"
for name in core1_stats keygen_bench latency_bench stack_residue; do
  if grep -aq "$name" "$elf"; then echo "Unexpected debug symbol: $name" >&2; exit 1; fi
done
printf '\nPASS: storage layout, bootloader permissions, UF2 write bounds, debug symbols.\nNo hardware test was performed.\n' >> "$dist/build-report.txt"
