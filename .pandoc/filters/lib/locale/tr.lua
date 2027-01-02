-- tr.lua — Turkish

---@type Locale
return {
  -- Else small caps drop the dot of an i, and an fi ligature can hide it.
  fontspec_language = "Turkish",
  months = {
    "Ocak",
    "Şubat",
    "Mart",
    "Nisan",
    "Mayıs",
    "Haziran",
    "Temmuz",
    "Ağustos",
    "Eylül",
    "Ekim",
    "Kasım",
    "Aralık",
  },
  date = "{day} {month} {year}",
  quotes = {
    outer = { "“", "”" },
    inner = { "‘", "’" },
  },
  words = {
    contents = "İçindekiler",
    notes = "Notlar",
    page = "sayfa {pages}",
    pages = "sayfa {pages}",
    part = "Kısım {number}",
    aside = {
      tip = "İpucu",
      warning = "Uyarı",
      note = "Not",
      example = "Örnek",
    },
  },
}
