#!/usr/bin/env python3
"""从 Android bootimg 提取 Image.gz / 追加的 dtb / initrd / cmdline。
用法: python3 extract_from_bootimg.py boot-xxx.img <outdir>
"""
import struct, sys, os, zlib, shutil, subprocess

def main(src, out):
    d = open(src, 'rb').read()
    assert d[:8] == b'ANDROID!', 'not android bootimg'
    ks, ka, rs, ra, ss, sa, ta, pg = struct.unpack('<8I', d[8:40])
    pg = pg or 2048
    cmd = d[64:64+512].split(b'\x00')[0].decode(errors='replace')
    koff = pg
    kblob = d[koff:koff+ks]
    j = kblob.find(b'\xd0\x0d\xfe\xed')   # FDT magic
    gz, dtb = (kblob[:j], kblob[j:]) if j > 0 else (kblob, b'')
    def align(x, a): return (x + a - 1)//a*a
    roff = pg + align(ks, pg)
    ramdisk = d[roff:roff+rs]
    os.makedirs(out, exist_ok=True)
    base = os.path.basename(src)
    open(os.path.join(out, base + '.Image.gz'), 'wb').write(gz)
    if dtb:
        dtb_path = os.path.join(out, base + '.dtb')
        open(dtb_path, 'wb').write(dtb)
        if shutil.which('dtc'):
            subprocess.run(['dtc', '-I', 'dtb', '-O', 'dts', '-o',
                            os.path.join(out, base + '.dts'), dtb_path],
                           check=False)
    open(os.path.join(out, base + '.initrd.img'), 'wb').write(ramdisk)
    try:
        img = zlib.decompress(gz, 16 + zlib.MAX_WBITS)
        open(os.path.join(out, base + '.Image'), 'wb').write(img)
        print(f'Image decompressed: {len(img)} bytes')
    except Exception as e:
        print('decompress failed:', e)
    print(f'kernel_size={ks} ramdisk_size={rs} dtb_size={len(dtb)} page={pg}')
    print('cmdline:', cmd)

if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else 'extracted')
