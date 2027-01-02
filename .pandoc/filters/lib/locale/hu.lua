-- hu.lua — Hungarian

---@type Locale
return {
  months = {
    "január",
    "február",
    "március",
    "április",
    "május",
    "június",
    "július",
    "augusztus",
    "szeptember",
    "október",
    "november",
    "december",
  },
  date = "{year}. {month} {day}.",
  quotes = {
    outer = { "„", "”" },
    inner = { "»", "«" },
  },
  words = {
    contents = "Tartalomjegyzék",
    notes = "Jegyzetek",
    page = "{pages}. oldal",
    pages = "{pages}. oldal",
    part = "{number}. rész",
    aside = {
      tip = "Tipp",
      warning = "Figyelem",
      note = "Megjegyzés",
      example = "Példa",
    },
  },
}
