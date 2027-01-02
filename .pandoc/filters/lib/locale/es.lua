-- es.lua — Spanish

---@type Locale
return {
  months = {
    "enero",
    "febrero",
    "marzo",
    "abril",
    "mayo",
    "junio",
    "julio",
    "agosto",
    "septiembre",
    "octubre",
    "noviembre",
    "diciembre",
  },
  date = "{day} de {month} de {year}",
  quotes = {
    outer = { "«", "»" },
    inner = { "“", "”" },
  },
  words = {
    contents = "Índice",
    notes = "Notas",
    page = "página {pages}",
    pages = "páginas {pages}",
    part = "Parte {number}",
    aside = {
      tip = "Consejo",
      warning = "Advertencia",
      note = "Nota",
      example = "Ejemplo",
    },
  },
  regions = {
    CL = {
      quotes = {
        outer = { "“", "”" },
        inner = { "‘", "’" },
      },
    },
    MX = {
      quotes = {
        outer = { "“", "”" },
        inner = { "‘", "’" },
      },
    },
  },
}
