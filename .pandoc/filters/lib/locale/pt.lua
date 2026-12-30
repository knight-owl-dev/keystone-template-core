-- pt.lua — Portuguese

---@type Locale
return {
  months = {
    "janeiro",
    "fevereiro",
    "março",
    "abril",
    "maio",
    "junho",
    "julho",
    "agosto",
    "setembro",
    "outubro",
    "novembro",
    "dezembro",
  },
  date = "{day} de {month} de {year}",
  quotes = {
    outer = { "«", "»" },
    inner = { "“", "”" },
  },
  words = {
    contents = "Conteúdo",
    notes = "Notas",
    page = "página {pages}",
    pages = "páginas {pages}",
    part = "Parte {number}",
    aside = {
      tip = "Sugestão",
      warning = "Aviso",
      note = "Nota",
      example = "Exemplo",
    },
  },
  regions = {
    BR = {
      quotes = {
        outer = { "“", "”" },
        inner = { "‘", "’" },
      },
      words = {
        contents = "Sumário",
        notes = "Notas",
        page = "página {pages}",
        pages = "páginas {pages}",
        part = "Parte {number}",
        aside = {
          tip = "Dica",
          warning = "Aviso",
          note = "Nota",
          example = "Exemplo",
        },
      },
    },
  },
}
