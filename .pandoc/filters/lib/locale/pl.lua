-- pl.lua — Polish

---@type Locale
return {
  months = {
    "stycznia",
    "lutego",
    "marca",
    "kwietnia",
    "maja",
    "czerwca",
    "lipca",
    "sierpnia",
    "września",
    "października",
    "listopada",
    "grudnia",
  },
  date = "{day} {month} {year}",
  quotes = {
    outer = { "„", "”" },
    inner = { "«", "»" },
  },
  words = {
    contents = "Spis treści",
    notes = "Przypisy",
    page = "strona {pages}",
    pages = "strony {pages}",
    part = "Część {number}",
    aside = {
      tip = "Wskazówka",
      warning = "Ostrzeżenie",
      note = "Uwaga",
      example = "Przykład",
    },
  },
}
