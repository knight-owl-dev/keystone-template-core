-- de.lua — German

---@type Locale
return {
  months = {
    "Januar",
    "Februar",
    "März",
    "April",
    "Mai",
    "Juni",
    "Juli",
    "August",
    "September",
    "Oktober",
    "November",
    "Dezember",
  },
  date = "{day}. {month} {year}",
  quotes = {
    outer = { "„", "“" },
    inner = { "‚", "‘" },
  },
  words = {
    contents = "Inhaltsverzeichnis",
    notes = "Anmerkungen",
    page = "Seite {pages}",
    pages = "Seiten {pages}",
    part = "Teil {number}",
    aside = {
      tip = "Tipp",
      warning = "Warnung",
      note = "Hinweis",
      example = "Beispiel",
    },
  },
  regions = {
    AT = {
      months = {
        "Jänner",
        "Februar",
        "März",
        "April",
        "Mai",
        "Juni",
        "Juli",
        "August",
        "September",
        "Oktober",
        "November",
        "Dezember",
      },
    },
    CH = {
      quotes = {
        outer = { "«", "»" },
        inner = { "‹", "›" },
      },
    },
  },
}
