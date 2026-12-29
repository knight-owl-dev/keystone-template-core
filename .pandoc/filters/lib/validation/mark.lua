-- validation/mark.lua — A mark the book declares
--
-- A context source: the marks pandoc.yaml declares under `marks:`.

local M = {}

--- The choice of the declared marks.
---@param context ValidationContext
---@return ChoiceOptions
function M.resolve(context)
  return { values = { table.unpack(context.marks) } }
end

--- What a rejection says: the declared marks, and where marks are declared.
---@param options ChoiceOptions
---@return Rejection
function M.describe(options)
  return {
    takes = "a declared mark",
    choices = options.values,
    remedy = "Add it to marks: in pandoc.yaml.",
    see = "https://keystone.knight-owl.dev/errors/undeclared-mark/",
  }
end

return M
