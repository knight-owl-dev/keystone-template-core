-- Transforms ::: figure divs and standalone images into styled figures
-- with explicit sizing control. The div handler moves width from Pandoc
-- image attribute syntax to a clean div attribute; the Figure handler
-- intercepts standalone images to prevent LaTeX float placement. Every format
-- judges an image's own width against the figure's domain and drops one it
-- refuses.
-- See README.md for usage. No macros.tex needed — the caption package
-- lives in base-style.tex (global). Alignment is handled by composing
-- the align handler via shortcuts (e.g. aligned-figure).

local kast = ks_require("ast")
local collections = ks_require("collections")
local contracts = ks_require("handlers.contracts")
local length = ks_require("css-length")
local validation = ks_require("validation")

---@class FoundImage  a figure's image and where it stands
---@field image kast.Image
---@field figure kast.Figure|nil  the Figure holding it, if any
---@field list kast.Block[]|kast.Inline[]  what holds the Figure, else the image
---@field at integer              its place there

--- The first image in block content: a paragraph's, a Figure's, or one in a
--- nested div, as a template inside the figure leaves it.
---@param blocks kast.Block[]  a list of blocks
---@return FoundImage|nil
local function find_image(blocks)
  for i, block in ipairs(blocks) do
    local found
    if block.t == "Para" or block.t == "Plain" then
      ---@cast block kast.Para|kast.Plain
      for at, inline in ipairs(block.content) do
        if inline.t == "Image" then
          ---@cast inline kast.Image
          return { image = inline, list = block.content, at = at }
        end
      end
    elseif block.t == "Figure" then
      ---@cast block kast.Figure
      local held = find_image(block.content)
      found = held and { image = held.image, figure = block, list = blocks, at = i }
    elseif block.t == "Div" then
      ---@cast block kast.Div
      found = find_image(block.content)
    end
    if found then
      return found
    end
  end
  return nil
end

--- Sets `line` where the image stands: for its Figure, whose caption `line`
--- sets, or in the image's own paragraph, which keeps the rest of its text.
---@param found FoundImage
---@param line kast.Inline[]
local function set_in_place(found, line)
  if found.figure then
    found.list[found.at] = kast.Plain(line)
    return
  end
  table.remove(found.list, found.at)
  for i, inline in ipairs(line) do
    table.insert(found.list, found.at + i - 1, inline)
  end
end

--- A width as LaTeX reads it.
---@param w string  a width the figure takes
---@return string
local function width_to_latex(w)
  local latex = length.latex_width(w)
  if latex then
    return latex
  end
  contracts.outside("figure", "width", w)
  error("unreachable")
end

--- The label references to the figure resolve to, its `id`; nil with none, or
--- with one that can't be a PDF label, which it warns of.
---@param id string  "" for none
---@param report Report
---@return string|nil
local function label_of(id, report)
  if id == "" then
    return nil
  end
  local _, bad = kast.latex.check_label(id)
  if not bad then
    return id
  end
  report.warn({
    problem = "figure: id '" .. id .. "' can't be a PDF label",
    because = "A PDF label takes only ASCII letters, digits, hyphens, colons, dots and underscores.",
    effect = "References to the figure won't resolve.",
    offenders = bad,
    see = "https://keystone.knight-owl.dev/writing/figures/#cross-references",
  })
  return nil
end

-- Each caption width an author may name, and whether the caption spans the
-- full text width; with none named, it takes the image's.
local CAPTION_WIDTHS = { full = true }

--- Whether a caption at `caption_width` spans the full text width.
---@param caption_width string|nil  the `caption-width=` value
---@return boolean
local function spans(caption_width)
  return caption_width ~= nil and contracts.rendering(CAPTION_WIDTHS, caption_width, "figure", "caption-width")
end

-- What each attribute takes.
local DOMAIN = {
  ["caption-width"] = collections.sorted_keys(CAPTION_WIDTHS),
  width = { ["css-length"] = { percent = true } },
}

-- The width the domain declares, as a validator: an image's own width, a
-- native field no entry takes, is judged by it here. The compile parsed every
-- domain at image build, so this one parses.
local WIDTH = { validation.resolve(validation.parse(DOMAIN.width) or error("unreachable")) }

--- The image's own width, kept when the figure takes it; one it refuses is
--- reported and dropped, and the figure renders at its natural width.
---@param image kast.Image
---@param report Report
---@return string|nil
local function image_width(image, report)
  local width = image.attributes["width"]
  local rejection = width and validation.judge(WIDTH, width)
  if not rejection then
    return width
  end
  report.warn({
    problem = "figure: image width '" .. width .. "' isn't one the figure takes",
    because = "It takes " .. rejection.takes .. ".",
    effect = "The figure renders at its natural width.",
    see = "https://keystone.knight-owl.dev/writing/figures/#sizing-and-captions",
  })
  image.attributes["width"] = nil
  return nil
end

--- The width a figure takes: the div's, which its shortcut judged, else the
--- image's own.
---@param el kast.Div  a figure Div
---@param image kast.Image  the Image in it
---@param report Report
---@return string|nil
local function width_of(el, image, report)
  local width = el.attributes["width"]
  if width then
    if validation.judge(WIDTH, width) then
      contracts.outside("figure", "width", width)
    end
    return width
  end
  return image_width(image, report)
end

--- What every format reads: the image, its width, the identifier and the
--- caption width; nil with no image. The identifier is the div's, else its
--- Figure's: Pandoc moves an image's `{#id}` onto the Figure it makes.
---@param el kast.Div  a figure Div
---@param report Report
---@return FoundImage|nil found
---@return string|nil width
---@return string|nil id            "" for none
---@return string|nil caption_width
local function read(el, report)
  local found = find_image(el.content)
  if not found then
    return nil
  end
  local id = el.identifier or ""
  if id == "" and found.figure then
    id = found.figure.identifier or ""
  end
  return found, width_of(el, found.image, report), id, el.attributes["caption-width"]
end

--- The caption a figure sets: its Figure's, else its image's description.
--- Pandoc copies a figure's caption into its image, and citeproc reads the
--- Figure's first, so under a notes style only that copy holds a citation's
--- full first note.
---@param found FoundImage
---@return kast.Inline[]
local function caption_of(found)
  local figure = found.figure
  local long = figure and figure.caption and figure.caption.long
  if long and #long > 0 then
    return kast.blocks_to_inlines(long)
  end
  return found.image.caption
end

--- Whether a PDF sets the div in a minipage: it takes a width, and its caption
--- keeps to it.
---@param el kast.Div  a figure Div
---@return boolean
local function boxes(el)
  local found = find_image(el.content)
  if not found or spans(el.attributes["caption-width"]) then
    return false
  end
  local width = el.attributes["width"] or found.image.attributes["width"]
  return width ~= nil and validation.judge(WIDTH, width) == nil
end

--- The image, its caption and its label. No space stands between them: a style
--- around the figure would draw on it.
---@param found FoundImage
---@param latex_width string|nil  the image's width in LaTeX; nil for its natural one
---@param id string  "" for none
---@param report Report
---@return kast.Inline[]
local function line_of(found, latex_width, id, report)
  local opts = latex_width and { kast.latex.keyval("width", latex_width) } or {}
  local caption = kast.latex.caption("figure", caption_of(found))

  local src = kast.latex.escape_path(found.image.src)
  local graphic = kast.latex.command_inline("includegraphics", { opts = opts, args = { src } })
  local line = kast.List({ graphic })

  line:extend(caption)

  local label = label_of(id, report)
  if label then
    line:insert(kast.latex.command_inline("label", { args = { label } }))
  end
  return line
end

--- PDF: the image as `\includegraphics` with a `\captionof` caption and a
--- `\label`, in place of Pandoc's float so it stays where the author put it,
--- among whatever else the div holds; nil with no image.
---@param el kast.Div  a figure Div
---@param report Report
---@return kast.Block[]|nil  a list of blocks
local function div_latex(el, report)
  local found, width, id, caption_width = read(el, report)
  if not found then
    return nil
  end

  -- When width is set and the caption doesn't span the text width, constrain the
  -- caption to image width via minipage: the minipage gets the explicit
  -- width and the image fills it with \linewidth.
  local latex_width = width and width_to_latex(width)
  local minipage = latex_width and not spans(caption_width) and latex_width or nil

  el.attributes["caption-width"] = nil
  -- Its \label below carries it.
  el.identifier = ""

  set_in_place(found, line_of(found, minipage and kast.latex.command("linewidth") or latex_width, id or "", report))

  -- Wrap the body in the fixed-width minipage decided above.
  local blocks = el.content
  if minipage then
    blocks = kast.latex.env("minipage", blocks, { args = { minipage } })
  end

  -- Confined as a whole: the caption's notes are set past `\captionof` and the
  -- minipage, whose own notes would set them under the figure.
  return { kast.latex.confined(blocks) }
end

--- EPUB/HTML: the div classed `figure` (and `caption-full`), its width on the
--- image, or on the div where the caption wraps to it; nil with no image.
---@param el kast.Div  a figure Div
---@param report Report
---@return kast.Div|nil  the Div
local function div_html(el, report)
  local found, width, _, caption_width = read(el, report)
  if not found then
    return nil
  end
  local image = found.image

  if width then
    if spans(caption_width) then
      -- Unconstrained caption: width on the image, container is full-width
      image.attributes["width"] = width
    else
      -- Constrained caption: width on the container (like the minipage),
      -- image fills it. The image's percentage resolves against the inner
      -- <figure>, so it reaches the image only if style.css sizes that too.
      el.attributes["style"] = kast.css.style({ { "width", width } })
      image.attributes["width"] = "100%"
    end
  end

  local classes = { "figure" }
  if spans(caption_width) then
    classes[#classes + 1] = "caption-full"
  end

  el.classes = classes
  el.attributes["width"] = nil
  el.attributes["caption-width"] = nil

  return el
end

--- Whether the image in `content` loses its own width, which the figure
--- refuses.
---@param content kast.Block[]  a list of blocks
---@param report Report
---@return boolean
local function drops_width(content, report)
  local found = find_image(content)
  if not found or found.image.attributes["width"] == nil then
    return false
  end
  return image_width(found.image, report) == nil
end

--- DOCX/ODT: the div left to Pandoc's native figure handling, but for an
--- image's own width the figure refuses.
---@param el kast.Div  a figure Div
---@param report Report
---@return kast.Div|nil  the Div, its image's width dropped; nil when it keeps it
local function div_default(el, report)
  if el.attributes["width"] == nil and drops_width(el.content, report) then
    return el
  end
  return nil
end

--- A standalone figure everywhere but PDF: left to Pandoc's native figure
--- handling, but for an image's own width the figure refuses.
---@param fig kast.Figure
---@param report Report
---@return kast.Figure|nil  the Figure, its image's width dropped; nil when it keeps it
local function figure_default(fig, report)
  if drops_width(fig.content, report) then
    return fig
  end
  return nil
end

--- PDF, a standalone image: the Figure's content with a `\captionof` caption
--- and a `\label`, in place of Pandoc's float so it stays where the author put it.
---@param fig kast.Figure
---@param report Report
---@return kast.Block[]  a list of blocks
local function figure_latex(fig, report)
  drops_width(fig.content, report)
  local long = fig.caption and fig.caption.long and kast.blocks_to_inlines(fig.caption.long) or {}
  local caption = kast.latex.caption("figure", long)

  local blocks = kast.Blocks({})
  blocks:extend(fig.content)
  if #caption > 0 then
    blocks:insert(kast.Plain(caption))
  end
  local label = label_of(fig.identifier or "", report)
  if label then
    blocks:insert(kast.latex.command_block("label", { args = { label } }))
  end

  return { kast.latex.confined(blocks) }
end

---@type Handler
return {
  stage = "render",
  div = {
    latex = div_latex,
    html = div_html,
    epub = div_html,
    docx = div_default,
    odt = div_default,
  },
  global = {
    Figure = {
      latex = figure_latex,
      default = figure_default,
    },
  },
  domain = DOMAIN,
  traits = {
    encloses = {
      forms = { "div" },
      when = boxes,
    },
  },
}
