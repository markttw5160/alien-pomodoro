-- 图鉴页头统计：收集度小瓶、碎片行、同组徽章、两条系列进度条。
-- 从 album.lua 拆出（那页太大），只负责画，不改任何数据。
local Game = require("app.game")
local Kit = require("app.kit")
local Cfg = require("app.config")
local Retention = require("app.retention")

local M = {}

local function font(ctx, px, sample) return Kit.font(ctx, px, sample) end
local function t(ctx, key, p) return ctx.i18n:t(key, p) end

-- 碎片小菱形（代码画，不用素材）。
local function shard_icon(g, cx, cy, d, color)
  local h = d // 2
  g:polygon({ cx, cy - h, cx + h, cy, cx, cy + h, cx - h, cy },
    { fill = true, color = color or Cfg.INK })
end

-- 页头统计：一排小瓶表示总收集度。
function M.collection_stat(ctx, g, L, owned_n, total_n)
  local y = L.stat_y + 8
  local N = 10
  local pw, ph, pg = 7, 13, 3
  local ratio = total_n > 0 and owned_n / total_n or 0
  local filled = math.floor(ratio * N + 0.5)
  if owned_n > 0 and filled == 0 then filled = 1 end
  local x = L.left
  for i = 1, N do
    local top = y - ph // 2
    if i <= filled then
      g:rect(x + 2, top, pw - 4, 3, { fill = true })
      g:rect(x, top + 4, pw, ph - 4, { fill = true, radius = 2 })
    else
      g:rect(x + 2, top, pw - 4, 3, { line_width = 1 })
      g:rect(x, top + 4, pw, ph - 4, { radius = 2, line_width = 1 })
    end
    x = x + pw + pg
  end
  Kit.text(g, L.right, y, t(ctx, "album.count", { n = owned_n, total = total_n }),
    { font = font(ctx, 15, "0123456789/"), align = "right", tabular = true })

  -- 碎片行：放在小瓶下方单独一行，不与收集度文字挤在一起
  local iy = y + 20
  local icon_x = L.left + 7
  shard_icon(g, icon_x, iy, 13)
  Kit.text(g, icon_x + 12, iy, t(ctx, "album.shards", { n = Game.shards(ctx) }),
    { font = font(ctx, 14, "0123456789："), align = "left" })

  -- 同组收集：四个小徽章排在右侧，集齐的涂黑带白星，未齐的空心
  local groups = Retention.groups(ctx)
  local bx = L.right - 6
  local R = 9
  for i = #groups, 1, -1 do
    local grp = groups[i]
    local cx = bx - R
    if grp.reachable then
      g:circle(cx, iy, R, { fill = true })
      local pts = {}
      for k = 0, 9 do
        local a = -math.pi / 2 + k * math.pi / 5
        local rad = (k % 2 == 0) and 5 or 2
        pts[#pts + 1] = cx + math.cos(a) * rad
        pts[#pts + 1] = iy + math.sin(a) * rad
      end
      g:polygon(pts, { fill = true, color = Cfg.PAPER })
    else
      g:circle(cx, iy, R, { line_width = 1 })
      -- 未集齐：里面写已收集数（小字号），一眼能看出差多少
      g:text(cx, iy, tostring(grp.got), {
        font = font(ctx, 10, "0123456789"), align = "center", valign = "middle",
      })
    end
    bx = cx - R - 6
  end
end

-- 主图鉴 / 圣诞两条进度。
function M.series_bars(ctx, g, L)
  local series = { { "main", "album.main" }, { "xmas", "album.xmas" } }
  local half = (L.w - Cfg.S.md) // 2
  for i, s in ipairs(series) do
    local x = L.left + (i - 1) * (half + Cfg.S.md)
    local got, total = Game.series_progress(ctx, s[1])
    local rate = total > 0 and math.min(1, got / total) or 0
    local label = t(ctx, s[2])
    Kit.text(g, x, L.bar_label_y, label, { font = font(ctx, 13) })
    local cf = font(ctx, 11, "0123456789/")
    Kit.text(g, x + half, L.bar_label_y, string.format("%d/%d", got, total),
      { font = cf, align = "right", tabular = true })
    local bar_h = 7
    g:rect(x, L.bar_y + 4, half, bar_h, { radius = bar_h // 2, line_width = 1 })
    local fw = math.floor(half * rate)
    if fw > 2 then
      g:rect(x, L.bar_y + 4, fw, bar_h, { fill = true, radius = bar_h // 2 })
    end
  end
end

return M
