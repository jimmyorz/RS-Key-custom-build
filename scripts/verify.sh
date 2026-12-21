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
# Keep the destructive RAM-only utility separate from the flash firmware checks.
printf '\nRecovery ELF (unsigned SRAM-only flash erase utility):\n' >> "$dist/build-report.txt"
picotool info -a "$dist/rsk-wipe.elf" >> "$dist/build-report.txt"
python3 - "$dist/rsk-wipe.elf" <<'PY'
import pathlib,struct,sys
data=pathlib.Path(sys.argv[1]).read_bytes()
if len(data)<52 or data[:7]!=b"\x7fELF\x01\x01\x01":
    raise SystemExit("Recovery image is not a little-endian ELF32 file")
typ,machine,version,entry,phoff,_,_,ehsize,phsize,phnum,_,_,_=struct.unpack_from("<HHIIIIIHHHHHH",data,16)
lo,hi=0x20000000,0x20080000
if typ!=2 or machine!=40 or version!=1 or ehsize!=52 or phsize!=32 or not phnum or phoff+phnum*phsize>len(data) or not lo<=(entry & ~1)<hi:
    raise SystemExit("Unexpected recovery ELF header or SRAM entry point")
loads=0
for i in range(phnum):
    kind,off,vaddr,paddr,filesz,memsz,flags,_=struct.unpack_from("<8I",data,phoff+i*phsize)
    if kind!=1 or not memsz: continue
    if filesz>memsz or off+filesz>len(data) or not (lo<=vaddr and vaddr+memsz<=hi and lo<=paddr and paddr+filesz<=hi):
        raise SystemExit("Recovery ELF has a load segment outside main SRAM")
    loads+=1
if not loads: raise SystemExit("Recovery ELF has no loadable SRAM segments")
PY
printf '\nPASS: storage layout, bootloader permissions, UF2 write bounds, debug symbols, recovery ELF SRAM load bounds.\nNo hardware test was performed.\n' >> "$dist/build-report.txt"
