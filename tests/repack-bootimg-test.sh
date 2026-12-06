#!/usr/bin/env bash
# 回归测试：repack-bootimg 必须用新内核、保留原 dtb、保留原 cmdline。
# 不需要硬件，用 mkbootimg + 假内核/假 dtb 模拟。
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
export HERE
command -v mkbootimg >/dev/null 2>&1 || { echo "skip: mkbootimg not installed"; exit 0; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
python3 - "$TMP" "$HERE/initrd.img" <<'PY'
import sys, struct, subprocess, os
tmp, initrd = sys.argv[1], sys.argv[2]
here = os.environ['HERE']
dtb = b'\xd0\x0d\xfe\xed' + b'FAKE-DTB' * 20
open(tmp + '/oldk', 'wb').write(b'\x1f\x8b\x08\x00' + b'OLDGZ' * 100 + dtb)
new = b'\x1f\x8b\x08\x00' + b'NEWGZ' * 200
open(tmp + '/newk', 'wb').write(new)
subprocess.run(['mkbootimg', '--base', '0x80000000', '--kernel_offset', '0x00080000',
                '--ramdisk_offset', '0x02000000', '--tags_offset', '0x01e00000',
                '--pagesize', '2048', '--kernel', tmp + '/oldk', '--ramdisk', initrd,
                '--cmdline', 'test cmdline', '-o', tmp + '/boot.img'], check=True)
subprocess.run([sys.executable, here + '/rootfs/files/usr/lib/ufi/repack-bootimg.py',
                tmp + '/boot.img', tmp + '/newk', initrd], check=True)
d = open(tmp + '/boot.img', 'rb').read()
ks, ka, rs, ra, ss, sa, tg, pg = struct.unpack('<8I', d[8:40])
pg = pg or 2048
cmd = d[64:64 + 512].split(b'\x00')[0].decode()
kb = d[pg:pg + ks]
assert cmd == 'test cmdline', 'cmdline changed: %r' % cmd
assert kb.endswith(dtb), 'original dtb not preserved'
assert kb[:-len(dtb)] == new, 'new kernel not used'
print('ok - cmdline preserved')
print('ok - new kernel packed')
print('ok - original dtb preserved')
PY
