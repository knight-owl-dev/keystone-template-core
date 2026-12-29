-- fr.lua — French

---@type Locale
return {
  months = {
    "janvier",
    "février",
    "mars",
    "avril",
    "mai",
    "juin",
    "juillet",
    "août",
    "septembre",
    "octobre",
    "novembre",
    "décembre",
  },
  date = "{day} {month} {year}",
  days = { [1] = "1er" },
  -- A no-break space parts each guillemet from the text.
  quotes = {
    outer = { "«\u{A0}", "\u{A0}»" },
    inner = { "“", "”" },
  },
  words = {
    contents = "Table des matières",
    notes = "Notes",
    page = "page {pages}",
    pages = "pages {pages}",
    part = "{number} partie",
    aside = {
      tip = "Astuce",
      warning = "Avertissement",
      note = "Note",
      example = "Exemple",
    },
  },
  -- As far as babel writes them out.
  part_numbers = {
    "Première",
    "Deuxième",
    "Troisième",
    "Quatrième",
    "Cinquième",
    "Sixième",
    "Septième",
    "Huitième",
    "Neuvième",
    "Dixième",
    "Onzième",
    "Douzième",
    "Treizième",
    "Quatorzième",
    "Quinzième",
    "Seizième",
    "Dix-septième",
    "Dix-huitième",
    "Dix-neuvième",
    "Vingtième",
  },
}
