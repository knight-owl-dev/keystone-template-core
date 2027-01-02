-- cs.lua — Czech

---@type Locale
return {
  months = {
    "ledna",
    "února",
    "března",
    "dubna",
    "května",
    "června",
    "července",
    "srpna",
    "září",
    "října",
    "listopadu",
    "prosince",
  },
  date = "{day}. {month} {year}",
  quotes = {
    outer = { "„", "“" },
    inner = { "‚", "‘" },
  },
  words = {
    contents = "Obsah",
    notes = "Poznámky",
    page = "strana {pages}",
    pages = "strany {pages}",
    part = "Část {number}",
    aside = {
      tip = "Tip",
      warning = "Varování",
      note = "Poznámka",
      example = "Příklad",
    },
  },
}
