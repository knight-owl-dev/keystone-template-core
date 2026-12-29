-- en.lua — English

-- Day first, as English outside the United States and Canada writes a date.
local DAY_FIRST = { date = "{day} {month} {year}" }

---@type Locale
return {
  months = {
    "January",
    "February",
    "March",
    "April",
    "May",
    "June",
    "July",
    "August",
    "September",
    "October",
    "November",
    "December",
  },
  date = "{month} {day}, {year}",
  quotes = {
    outer = { "“", "”" },
    inner = { "‘", "’" },
  },
  words = {
    contents = "Table of Contents",
    notes = "Notes",
    page = "page {pages}",
    pages = "pages {pages}",
    part = "Part {number}",
    aside = {
      tip = "Tip",
      warning = "Warning",
      note = "Note",
      example = "Example",
    },
  },
  regions = {
    AU = DAY_FIRST,
    GB = DAY_FIRST,
    IE = DAY_FIRST,
    IN = DAY_FIRST,
    NZ = DAY_FIRST,
    ZA = DAY_FIRST,
  },
}
