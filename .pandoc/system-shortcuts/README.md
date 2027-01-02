# System Shortcut Fragments

The system shortcuts, one per file — the public API surface for the built-in handlers. The image build compiles them and
fails on any diagnostic, a warning included; each book's shortcuts layer onto them.

## Stability Contract

These fragments carry the public promise the manual states:
<https://keystone.knight-owl.dev/shortcuts/#build-on-the-stable-layer>. The compile can't check it, having no earlier
release to compare with. For a change here, it means:

- New shortcuts, optional attributes and forms may be added freely.
- A template may be added or rearranged. If the shortcut takes content, the template keeps a slot.
- A value a template hands another shortcut can stop a book that limits what that shortcut takes.

Internal handlers (`ks-*`) carry no such promise — they may split, merge, or change attributes between versions. System
shortcuts absorb those changes so author markup stays stable.

## Why Not Auto-Generate from Handler Directories

These fragments are decoupled from the handler directory structure. A shortcut may compose multiple handlers (e.g.
`aligned-figure` wrapping the `figure` and `vspace` shortcuts in `ks-align`), rename attributes, or pin defaults that
the handler doesn't enforce. Auto-generation would cement a 1:1 mapping that this design exists to break.

## Defaults

When a handler has a default value for an attribute (e.g. dropcap `lines=3`), that default must be set here, not left
implicit in the handler. If a handler changes its internal default, authors who omitted the attribute would silently get
different output. Handlers may keep their own defaults for unit testing purposes, but these fragments are the
authoritative source for what authors see.

## Adding or Changing a Shortcut

1. Create `<name>.yaml` with an annotation and the shortcut mapping, or edit the shortcut's file
2. Rebuild the image, which compiles it

## File Convention

- One top-level YAML key per file, matching the filename (e.g. `align.yaml` contains the `align:` key); the compiler
  refuses anything else
- A fragment whose `class` is `ks-<name>` declares in `forms:` the forms it renders — `div`, `span`, `heading` — and the
  image build checks the handler has a hook for each; shortcuts built on it inherit them, or list fewer
- A fragment whose `class` is `ks-<name>` declares `accepts` on each entry bound to an attribute in the handler's
  `domain`: the source the domain publishes, `ks-<name>@<attr>`, or a list or rule within it; shortcuts built on it
  inherit it
- No YAML document markers (`---`)
- The comment above the mapping is the shortcut's
  [annotation](https://keystone.knight-owl.dev/shortcuts/writing-shortcuts/#annotations), which an author's editor
  shows: what the shortcut is, its forms, and each attribute with its values and default, as the compiled shortcut has
  them
- A [mix-in](https://keystone.knight-owl.dev/shortcuts/#mix-ins)'s annotation also lists `heading`, since it styles a
  heading's text. Its `forms:` lists only `div` and `span`
- An attribute that takes a font refers to `font.family`, so that a font the book adds reaches it
- A note for whoever edits the file goes inside the mapping, above the line it explains
- Interface properties and their `@attr` lines are sorted alphabetically
