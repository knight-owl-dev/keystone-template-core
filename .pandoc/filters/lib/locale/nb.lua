-- nb.lua — Norwegian Bokmål

---@type Locale
return {
  months = {
    "januar",
    "februar",
    "mars",
    "april",
    "mai",
    "juni",
    "juli",
    "august",
    "september",
    "oktober",
    "november",
    "desember",
  },
  date = "{day}. {month} {year}",
  quotes = {
    outer = { "«", "»" },
    inner = { "‘", "’" },
  },
  words = {
    contents = "Innhold",
    notes = "Noter",
    page = "side {pages}",
    pages = "side {pages}",
    part = "Del {number}",
    aside = {
      tip = "Tips",
      warning = "Advarsel",
      note = "Merk",
      example = "Eksempel",
    },
  },
}
