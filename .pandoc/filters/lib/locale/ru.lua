-- ru.lua — Russian

---@type Locale
return {
  months = {
    "января",
    "февраля",
    "марта",
    "апреля",
    "мая",
    "июня",
    "июля",
    "августа",
    "сентября",
    "октября",
    "ноября",
    "декабря",
  },
  -- A no-break space holds the abbreviated "year" to its number.
  date = "{day} {month} {year}\u{A0}г.",
  quotes = {
    outer = { "«", "»" },
    inner = { "„", "“" },
  },
  words = {
    contents = "Содержание",
    notes = "Примечания",
    page = "страница {pages}",
    pages = "страницы {pages}",
    part = "Часть {number}",
    aside = {
      tip = "Совет",
      warning = "Внимание",
      note = "Примечание",
      example = "Пример",
    },
  },
  -- Babel's short list for lettering, without Ё, Й, Ъ, Ы and Ь.
  letters = {
    upper = "А Б В Г Д Е Ж З И К Л М Н О П Р С Т У Ф Х Ц Ч Ш Щ Э Ю Я",
    lower = "а б в г д е ж з и к л м н о п р с т у ф х ц ч ш щ э ю я",
  },
}
