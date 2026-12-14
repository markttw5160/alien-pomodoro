-- 图鉴页骨架兜底：整页绘制中途出错时用它保证「不留白屏」。
-- 只画与卡片数据无关的固定部分（返回箭头、标题、顶部两个入口、筛选条、搜索框），
-- 每一块都单独 pcall，任何一块失败都不影响其余部分。
local Kit = require("app.kit")
local Cfg = require("app.config")

local M = {}

local FILTERS = { "all", "R", "SR", "SSR", "NBR", "xmas", "wish", "unowned" }

function M.draw(ctx, g)
  local function t(key) return ctx.i18n:t(key) end
  local L = Kit.frame(ctx)

  pcall(function()
    Kit.back_arrow(g, { x = L.left, y = L.top + 2, w = 44, h = 44 })
  end)

  pcall(function()
    local title = t("album.title")
    Kit.text(g, L.left + 52, L.top + 26, title,
      { font = Kit.fit(ctx, title, 30, math.max(80, L.w - 220)) })
    Kit.rule(g, L.left, L.top + 50, L.w)
  end)

  pcall(function()
    local bw = 96
    Kit.pill(g, { x = L.right - bw * 2 - 8, y = L.top + 2, w = bw, h = 44 },
      t("cab.entry"), false, { font = Kit.fit(ctx, t("cab.entry"), 17, bw - 10), radius = Cfg.S.radius })
    Kit.pill(g, { x = L.right - bw, y = L.top + 2, w = bw, h = 44 },
      t("ach.entry"), false, { font = Kit.fit(ctx, t("ach.entry"), 17, bw - 10), radius = Cfg.S.radius })
  end)

  pcall(function()
    local gap2 = 6
    local fw = (L.w - gap2 * (#FILTERS - 1)) // #FILTERS
    local y = L.top + 58
    local x = L.left
    for _, fid in ipairs(FILTERS) do
      local label = t("album.filter." .. fid)
      local f = Kit.fit(ctx, label, 18, fw - 8)
      Kit.pill(g, { x = x, y = y, w = fw, h = 44 }, label, fid == "all",
        { font = f, radius = Cfg.S.radius })
      x = x + fw + gap2
    end
    local sy = y + 52
    g:rect(L.left, sy, L.w, 38, { radius = Cfg.S.radius, line_width = Cfg.S.line })
    local ph = t("album.search_ph")
    Kit.text(g, L.left + 40, sy + 19, ph,
      { font = Kit.fit(ctx, ph, 17, L.w - 96) })
  end)
end

return M
