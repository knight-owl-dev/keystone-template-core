<!-- cspell:ignore licen LICENCE RELOC -->

# Font Extraction

The image ships a slim font tree: the files the registry names, and the license each travels under. Whole font packages
would be many times the size — most of what they carry is pdfLaTeX-era dead weight nothing here renders with — so the
throwaway `fonts` stage assembles the tree, and only that tree reaches the image.

| File                       | What it does                                              |
| -------------------------- | --------------------------------------------------------- |
| `extract-fonts.sh`         | copies the registry's font files out of the TeX Live tree |
| `extract-font-licenses.sh` | puts each family's license beside its fonts               |
| `licenses.copy.txt`        | says where each license comes from and where it lands     |
| `vendored/`                | holds the fonts and licenses TeX Live doesn't have        |
| `vendored.txt`             | names each of its files, its package and its checksum     |

A font license attaches its terms to the binaries, and the binaries are what the image redistributes, so the terms
travel with them. `NOTICE.md` names the families and their terms; that is attribution. TeX Live's own `LICENSE.TL`
describes how the distribution is licensed and points at per-package terms.

These rows have a second reader:
[`.pandoc/filters/lib/fonts/registry.lua`](../../.pandoc/filters/lib/fonts/registry.lua) names the same files in each
entry's `main.license`, because an EPUB carries a whole font file and its terms travel with it
(<https://keystone.knight-owl.dev/errors/missing-font-license/>). A destination changed here has to change in the entry
that names it; the build refuses one the registry declares and no row staged.

## Adding a Font Family

1. Add the TeX Live package to [`packages/tlmgr/fonts.packages`](../packages/tlmgr/fonts.packages). With none to add,
   [carry the font](#carrying-a-font-tex-live-doesnt-have) instead.
2. Find its files, below, and point the `path` of its
   [`.pandoc/filters/lib/fonts/registry.lua`](../../.pandoc/filters/lib/fonts/registry.lua) entry at
   `/opt/keystone/fonts/<subtree>`.
3. Find its license, below, and add a row per license file to `licenses.copy.txt`, then name the same files in the
   registry entry's `main.license`.
4. Record the family in your project's `NOTICE.md`.

The default text and math fonts are installed by the `base` stage instead; their declaration is
[`packages/tlmgr/base-fonts.packages`](../packages/tlmgr/base-fonts.packages).

## Carrying a Font TeX Live Doesn't Have

A font can be missing from TeX Live, or dropped by a snapshot while published books rely on its registry key. It is
carried here, in `vendored/`, unmodified. That folder is laid out as TeX Live's own `texmf-dist`, and the `fonts` stage
copies it over that tree, so both scripts find a carried font as they find any other.

1. Read the license in the [font file itself](#locating-a-license): the repository redistributes the files too, so their
   terms have to allow it.
2. Copy the font and its license under `vendored/`: a dropped one from the last image that has it, to the same paths;
   any other from its project's release, to paths of the same shape.
3. Add a row per file to `vendored.txt`, with the checksum of its bytes, and a comment saying where they come from.
4. For a dropped font, take its package out of `fonts.packages`, unless another of its fonts is still used. For a new
   one, follow [Adding a Font Family](#adding-a-font-family) from step 2.

For example, TeX Live dropped two flower fonts from `imfellenglish`, and never had Noto Sans Symbols 2. All three have
rows in `vendored.txt`, under a comment naming the revision or release they come from.

## Inspecting a Candidate Package

The package is installed nowhere yet, so the work happens in a scratch container off `base`:
[Inspecting a TeX Live package](https://keystone.knight-owl.dev/engine/runtime-image/#inspecting-a-tex-live-package).
The sections below read what it then holds.

## Finding a Package's Files

```shell
find /opt/texlive/texdir/texmf-dist/fonts \( -name '*.otf' -o -name '*.ttf' \) \
  | grep -i <family>
```

The path after `…/texmf-dist/fonts/` is the subtree, e.g. `opentype/public/myfont/`, and the registry `path` is
`/opt/keystone/fonts/` plus that subtree. Note the filenames of the regular, bold, italic and bold-italic variants, and
of any small caps in files of their own; most families are `.otf`, some — DejaVu among them — `.ttf`.

## Locating a License

`tlmgr info --list <package>` prints the package's files grouped by type. The license is among its doc files, under
whatever name upstream chose: `LICENSE`, `LICENCE.txt`, `OFL.txt`, `COPYING`, `GPL.txt`, `LICENSE_OFL.txt`,
`GUST-FONT-LICENSE.TXT` — case included: `lm` spells it `.TXT`, `lm-math` `.txt`. Most sit under `doc/fonts/<package>/`,
though `sourcecodepro` files its under `doc/latex/`.

Do not take it from `tlmgr info`'s `cat-license`, which reports the CTAN package's license rather than the font's:
`dejavu` comes back `lppl1.3` where the fonts are under the Bitstream Vera License.

Then read what the font file says about itself, which a package can get wrong:

```shell
tr -d '\000' < <file> | grep -a -i -C 4 licen
```

Where the two disagree, the font's own terms are the ones to ship. The `COPYING` packaged with the IM Fell flowers was
another font's OFL, while the fonts ask for a credit and may not be sold.

Some packages need a judgment call:

- **A family whose terms span files.** `libertine` is dual-licensed: `LICENCE.txt` summarizes both halves, and `GPL.txt`
  is the only full text the package carries. Declare every file it has.
- **A package that ships no license file for the font.** `fourier` has only its `README`, which states the package's
  LPPL. The font holds the full OFL in its own notice, so that text is carried in `vendored/`, as a row in
  `vendored.txt`. A font that states its terms nowhere cannot ship: with nothing to copy there is nothing to
  redistribute under.

## Writing a Row

A row names both ends, the source with the listing's `RELOC/doc/` prefix dropped: `RELOC/doc/fonts/dejavu/LICENSE` is
declared `fonts/dejavu/LICENSE  truetype/public/dejavu/LICENSE`.

The destination has to sit in a directory the registry stages fonts into, which is what puts the terms beside the
binaries they cover; the build refuses any other path. Its name is the image's own, so a snapshot that renames a file
upstream changes the row's left side and nothing that ships. One name is not ours to choose: libertine's `LICENCE.txt`
points at its `GPL.txt`, the only file here that another one names.

## When a Row Stops Matching

`extract-font-licenses.sh` refuses the build and names what to fix — a license the package does not carry, say, or a
staged family whose terms the registry names nowhere. Its own header lists what it holds.

Advancing `TL_SNAPSHOT` is what usually makes a row stale: upstream renames a license file or moves it, and the row
still names the old path. Locate the file again in the new snapshot and update the row.

A license reported absent can also mean the package arrived ahead of its own install, as a dependency of the base
closure — `--with-doc` adds nothing to a package already present, so such a family belongs in `base-fonts.packages`.

Nothing catches a license whose text changed under a name that did not. The copy follows the snapshot; what the family
is recorded as carrying does not. A snapshot bump is when to re-read the terms, not only the filenames.
