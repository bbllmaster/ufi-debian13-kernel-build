# OpenStick v1 base / firmware mirror

Byte-identical mirror of the flashing assets from
[`OpenStick/OpenStick` release v1](https://github.com/OpenStick/OpenStick/releases/tag/v1),
published here so downstream flashing scripts keep working if the upstream
repository or its Release disappears.

## Where the assets live

The binaries are **not** committed to git (they are ~91 MB in total). They are
attached to the GitHub Release **`vendor-openstick-v1`** of this repository:

- Release page: <https://github.com/bbllmaster/ufi-debian13-kernel-build/releases/tag/vendor-openstick-v1>
- Download URL pattern:
  `https://github.com/bbllmaster/ufi-debian13-kernel-build/releases/download/vendor-openstick-v1/<file>`

| File | Size | Purpose |
|---|---|---|
| `base.zip` | 4,491,141 B | stock-Android base package (GPT / lk2nd / aboot / boot chain) |
| `base-generic.zip` | 6,323,148 B | generic base package |
| `firmware-sp970.zip` | 27,622,744 B | SP970 firmware partitions |
| `firmware-ufi001c.zip` | 29,370,846 B | UFI-001C firmware partitions |
| `firmware-uz801.zip` | 27,404,275 B | UZ801 firmware partitions |
| `SHA256SUMS.txt` | — | sha256 of every file above (also in this directory) |
| `PROVENANCE.txt` | — | source URL, fetch date, size and sha256 per file |

The optional upstream assets `debian.zip` (359 MB) and
`handsomemod-ufi001b.zip` (56.9 MB) are intentionally **not** mirrored.

## Verifying a download

```sh
# get the checksum list
curl -fLO https://github.com/bbllmaster/ufi-debian13-kernel-build/releases/download/vendor-openstick-v1/SHA256SUMS.txt

# download the files you need, then verify
sha256sum -c SHA256SUMS.txt
```

Expected values (same file as `SHA256SUMS.txt`):

```
967f9ea19740ec514aa18e9348c01afb24fde59f75cc8af1d18b00f261805034  base.zip
b609b91c94b07d7cde4141a578df5c1440fbe75140f0c645c7124356774e2418  base-generic.zip
e9d67d874279ab4c35ee7675d6133f9a1d2e68bfc56c17424dba2fb05f46a9bd  firmware-sp970.zip
bb300d6f29a43982d14633254c7de3c810490c5b7f6a206a20c47922ac1802dc  firmware-ufi001c.zip
50c2c72b31b002f10d87976e3f870e221215202a3d6ed558f05bd57f9eb54a36  firmware-uz801.zip
```

These hashes were computed on the bytes downloaded from upstream, then the same
bytes were uploaded here and downloaded back and re-hashed; all three sets agree.

## Optional installable firmware packages

`firmware-sp970.zip`, `firmware-ufi001c.zip` and a locally generated
`firmware-ufi001b.zip` can be repackaged into mutually exclusive Debian
packages for on-demand installation. The ufi001b zip is not mirrored in the
Release; its checksum is in `SHA256SUMS.local.txt`. See
[FIRMWARE-DEBS.md](FIRMWARE-DEBS.md) and `tools/build-firmware-debs.sh`.

## Provenance

See `PROVENANCE.txt` inside the Release for the per-file source URL, fetch
timestamp and size. Files were mirrored verbatim — no re-archiving, renaming or
recompression — so existing downstream paths and filenames stay valid.
