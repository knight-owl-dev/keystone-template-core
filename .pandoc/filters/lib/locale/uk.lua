-- uk.lua — Ukrainian

---@type Locale
return {
  months = {
    "січня",
    "лютого",
    "березня",
    "квітня",
    "травня",
    "червня",
    "липня",
    "серпня",
    "вересня",
    "жовтня",
    "листопада",
    "грудня",
  },
  -- A no-break space holds the abbreviated "year" to its number.
  date = "{day} {month} {year}\u{A0}р.",
  quotes = {
    outer = { "«", "»" },
    inner = { "„", "“" },
  },
  words = {
    contents = "Зміст",
    notes = "Примітки",
    page = "сторінка {pages}",
    pages = "сторінки {pages}",
    part = "Частина {number}",
    aside = {
      tip = "Порада",
      warning = "Увага",
      note = "Примітка",
      example = "Приклад",
    },
  },
  -- Babel's short list for lettering, without Ґ, Ї, Й, Щ and Ь.
  letters = {
    upper = "А Б В Г Д Е Є Ж З И І К Л М Н О П Р С Т У Ф Х Ц Ч Ш Ю Я",
    lower = "а б в г д е є ж з и і к л м н о п р с т у ф х ц ч ш ю я",
  },
}
