-- fi.lua — Finnish

---@type Locale
return {
  months = {
    "tammikuuta",
    "helmikuuta",
    "maaliskuuta",
    "huhtikuuta",
    "toukokuuta",
    "kesäkuuta",
    "heinäkuuta",
    "elokuuta",
    "syyskuuta",
    "lokakuuta",
    "marraskuuta",
    "joulukuuta",
  },
  date = "{day}. {month} {year}",
  quotes = {
    outer = { "”", "”" },
    inner = { "’", "’" },
  },
  words = {
    contents = "Sisällys",
    notes = "Loppuviitteet",
    page = "sivu {pages}",
    pages = "sivut {pages}",
    part = "Osa {number}",
    aside = {
      tip = "Vihje",
      warning = "Varoitus",
      note = "Huomautus",
      example = "Esimerkki",
    },
  },
}
