# TeX Live

What installs the image's TeX Live. `install-texlive.sh` runs in the Dockerfile's `base` stage: it verifies the
install-tl bootstrapper against `texlive-pubkey.asc`, TUG's signing key vendored here, and installs from the snapshot
`TL_SNAPSHOT` pins. The packages follow, from the declarations in `../packages/tlmgr/`. Each script's header owns its
details.

Moving the snapshot and refreshing the key:
[Moving the pins](https://keystone.knight-owl.dev/engine/runtime-image/#moving-the-pins).
