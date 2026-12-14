-- 卡片数据访问：从包内数据文件 data/cards.tsv 读取 170 张卡的元数据。
-- 栏位：id / rarity / name / series / form（形态）/ habit（习性）/ desc（简介）
-- 形态、习性与简介全部取自总表原文，不在代码里另编。
local M = { by_id = {}, list = {} }

function M.load(ctx)
  if #M.list > 0 then return end
  local text = ctx.package:read("cards.tsv") or ""
  for line in text:gmatch("[^\n]+") do
    local id, rarity, name, series, form, habit, desc =
      line:match("^(%l+%d+)\t(%u+)\t([^\t]+)\t(%l+)\t([^\t]*)\t([^\t]*)\t([^\t\r]*)")
    if id then
      local c = {
        id = id, rarity = rarity, name = name, series = series,
        form = form, habit = habit, desc = desc,
      }
      M.list[#M.list + 1] = c
      M.by_id[id] = c
    end
  end
end

function M.by_series(series)
  local out = {}
  for _, c in ipairs(M.list) do
    if c.series == series then out[#out + 1] = c end
  end
  return out
end

function M.total()
  return #M.list
end

return M
