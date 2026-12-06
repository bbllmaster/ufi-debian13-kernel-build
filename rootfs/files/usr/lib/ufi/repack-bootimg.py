#!/usr/bin/env python3
"""重打包 UFI 的 Android boot 分区。

用法: repack-bootimg.py <boot分区> <新内核 Image.gz/vmlinuz> <新 initrd>
- 从当前 boot 分区解析 header 和 cmdline；
- 取当前 kernel 段尾部追加的 dtb（保留板型/超频/变体）；
- 用 新内核 + 原 dtb + 新 initrd + 原 cmdline 重新 mkbootimg；
- 写回 boot 分区。
"""
import os, struct, subprocess, sys, tempfile

MAGIC = b'ANDROID!'
FDT = b'\xd0\x0d\xfe\xed'
BASE = '0x80000000'
KOFF = '0x00080000'
ROFF = '0x02000000'
TOFF = '0x01e00000'
DEFAULT_CMDLINE = ('earlycon root=PARTUUID=a7ab80e8-e9d1-e8cd-f157-93f69b1d141e '
                   'console=ttyMSM0,115200 no_framebuffer=true rw')


def die(msg, code=1):
    print('repack-bootimg: ' + msg, file=sys.stderr)
    sys.exit(code)


def main():
    if len(sys.argv) != 4:
        die('usage: repack-bootimg.py <boot> <kernel> <initrd>', 2)
    boot, kernel, initrd = sys.argv[1:4]
    if not os.path.exists(boot):
        die('boot partition not found: ' + boot)
    if not os.path.exists(kernel):
        die('kernel not found: ' + kernel)
    if not os.path.exists(initrd):
        die('initrd not found: ' + initrd)

    with open(boot, 'rb') as f:
        hdr = f.read(2048)
        if hdr[:8] != MAGIC:
            die('not an Android boot image')
        ks, ka, rs, ra, ss, sa, tg, pg = struct.unpack('<8I', hdr[8:40])
        pg = pg or 2048
        cmdline = hdr[64:64 + 512].split(b'\x00')[0].decode(errors='replace') or DEFAULT_CMDLINE
        f.seek(pg)
        kblob = f.read(ks)

    j = kblob.find(FDT)
    if j <= 0:
        die('no appended dtb found in current boot image')
    dtb = kblob[j:]

    new_kernel = open(kernel, 'rb').read()
    tmpdir = tempfile.mkdtemp(prefix='repack-bootimg.')
    kd_path = os.path.join(tmpdir, 'kernel-dtb')
    out_path = os.path.join(tmpdir, 'boot.img')
    with open(kd_path, 'wb') as f:
        f.write(new_kernel)
        f.write(dtb)

    cmd = ['mkbootimg',
           '--base', BASE, '--kernel_offset', KOFF,
           '--ramdisk_offset', ROFF, '--tags_offset', TOFF,
           '--pagesize', str(pg),
           '--kernel', kd_path, '--ramdisk', initrd,
           '--cmdline', cmdline, '-o', out_path]
    print('repack-bootimg: ' + ' '.join(cmd))
    subprocess.run(cmd, check=True)

    with open(out_path, 'rb') as f:
        data = f.read()
    with open(boot, 'r+b') as f:
        f.seek(0)
        f.write(data)
    subprocess.run(['sync'])
    print('repack-bootimg: wrote %d bytes to %s (dtb %d bytes)' %
          (len(data), boot, len(dtb)))


if __name__ == '__main__':
    main()
