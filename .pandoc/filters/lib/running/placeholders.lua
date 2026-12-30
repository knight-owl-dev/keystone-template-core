-- running/placeholders.lua — Closed enum of running-content placeholders
--
-- Authors compose running header and footer content using `{name}` token
-- syntax inside `header-text` / `footer-text` (and their parity-suffixed
-- siblings). Each placeholder name in this registry maps to one of two
-- substitution strategies:
--
--   kind = "static"   — substituted at filter time from the named
--                       metadata key. The replacement is that
--                       value as one line (kast.meta.line), its inline
--                       formatting kept: an italicized title stays italic
--                       in the header. Resolves once at build time; does not
--                       update per page.
--
--   kind = "dynamic"  — emitted as a package-agnostic LaTeX shim macro
--                       (`\keystone*mark`), `macro` its name and `args` its
--                       arguments, if any. The active layout include
--                       is responsible for `\providecommand`ing each
--                       shim to whatever primitive its layout package
--                       exposes; this registry does not know or care
--                       which. The shim expands at LaTeX render time,
--                       so `{page}` and `{chapter}` update as the
--                       document paginates.
--
-- This module returns the registry table directly — no helper
-- functions, no filesystem discovery. Consumers look up entries with
-- `registry[name]` (one hash hit; `entry == nil` is the unknown-name
-- branch). The closed-enum shape is intentional: extending the built-in
-- set is a one-line edit here.
--
-- Keep in sync: when adding or removing a placeholder, also update:
--   • pandoc.yaml                                (author-facing token grammar docs)
--   • .pandoc/includes/page-layout-fancyhdr.tex  (dynamic shims)
--   • .pandoc/includes/page-layout-scrlayer.tex  (dynamic shims)

local kast = ks_require("ast")

--- A placeholder for a title's mark, set as a copy of the heading's:
--- \keystonecopy, running-line.tex.
---@param name string    the command reading the mark
---@param spec table|nil  as `kast.latex.command` takes
---@return table entry
local function title(name, spec)
  local mark = kast.latex.command(name, spec)
  return { kind = "dynamic", macro = "keystonecopy", args = { mark } }
end

local registry = {
  -- Static placeholders — substituted from metadata at filter time.
  title = { kind = "static", meta_key = "title" },
  author = { kind = "static", meta_key = "author" },
  date = { kind = "static", meta_key = "date" },

  -- Dynamic placeholders — emit a package-agnostic shim macro that
  -- the layout include resolves to package-appropriate primitives.
  page = { kind = "dynamic", macro = "keystonepagemark" },
  chapter = title("keystonechaptermark"),
  -- The mark divs/part/macros.tex declares. No layout package keeps one, so no
  -- include has a shim for it.
  part = title("keystonereadmark", { args = { "last", "keystonepart" } }),
  section = title("keystonesectionmark"),
}

return registry
