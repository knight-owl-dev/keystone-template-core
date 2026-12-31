-- sv.lua — Swedish

---@type Locale
return {
  months = {
    "januari",
    "februari",
    "mars",
    "april",
    "maj",
    "juni",
    "juli",
    "augusti",
    "september",
    "oktober",
    "november",
    "december",
  },
  date = "{day} {month} {year}",
  quotes = {
    outer = { "”", "”" },
    inner = { "’", "’" },
  },
  words = {
    contents = "Innehåll",
    notes = "Noter",
    page = "sida {pages}",
    pages = "sidorna {pages}",
    part = "Del {number}",
    aside = {
      tip = "Tips",
      warning = "Varning",
      note = "Notera",
      example = "Exempel",
    },
  },
}
