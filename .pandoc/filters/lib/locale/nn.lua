-- nn.lua — Norwegian Nynorsk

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
    contents = "Innhald",
    notes = "Notar",
    page = "side {pages}",
    pages = "side {pages}",
    part = "Del {number}",
    aside = {
      tip = "Tips",
      warning = "Åtvaring",
      note = "Merk",
      example = "Eksempel",
    },
  },
}
