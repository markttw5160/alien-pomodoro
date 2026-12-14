-- 标本柜：按主题组把「已拥有」的生物排成一排小图，底下配该组固定的组合介绍。
-- 规则：一组已拥有 3 只以上就摆出来，只摆已拥有的那几只（3 到 5 只）；
-- 不足 3 只的组显示「还没凑齐」。组合介绍是 config.lua 里预先写好的句子，不自动拼。
-- 键盘：up/down/back + ok（设备只有这些），触摸也能点。
local M = {}

local Cfg = require("app.config")
local Kit = require("app.kit")
local Game = require("app.game")
local Cards = require("app.cards")

local MIN_SHOW = 3          -- 一组至少已有几只才摆进柜子

local router
local key_mode = false
local sel = 1

local function font(ctx, px) return Kit.font(ctx, px) end
local function t(ctx, key, p) return ctx.i18n:t(key, p) end

-- 所有组，附带该组已拥有的卡：{ cfg=c, owned={id...}, ready=bool }
local function groups(ctx)
  local out = {}
  for _, c in ipairs(Cfg.CABINET) do
    local owned = {}
    for _, id in ipairs(c.ids) do
      if Game.owned(ctx, id) then owned[#owned + 1] = id end
    end
    out[#out + 1] = { cfg = c, owned = owned, ready = #owned >= MIN_SHOW }
  end
  return out
end

-- 只在「已摆出」的组之间上下移动
local function ready_indexes(gs)
  local idx = {}
  for i, g in ipairs(gs) do
    if g.ready then idx[#idx + 1] = i end
  end
  return idx
end

local function layout(ctx)
  local L = Kit.frame(ctx)
  L.title_y = L.top + 20
  L.rows = {}
  local row_h, gap = 132, 10
  for i = 1, #Cfg.CABINET do
    L.rows[i] = {
      x = L.left, y = L.top + 78 + (i - 1) * (row_h + gap), w = L.w, h = row_h,
    }
  end
  L.back = { x = L.right - 48, y = L.title_y - 14, w = 48, h = 40 }
  return L
end

function M.enter(ctx, r, param)
  router = r
  key_mode = not ctx.input.pointer
  sel = 1
end

function M.on_key(ctx, ev)
  if ev.key == "back" then
    if ev.phase ~= "up" then return true end
    router.go(ctx, "album")
    return true
  end
  if ev.phase ~= "down" then return true end
  key_mode = true
  local idx = ready_indexes(groups(ctx))
  if #idx == 0 then return true end
  if ev.key == "down" then
    sel = sel % #idx + 1
    ctx:invalidate()
  elseif ev.key == "up" then
    sel = (sel - 2) % #idx + 1
    ctx:invalidate()
  elseif ev.key == "ok" then
    router.go(ctx, "album")
  end
  return true
end

function M.input(ctx, ev)
  if ev.type == "key" then return M.on_key(ctx, ev) end
  -- 触摸与主页一致：按下就执行（墨水屏一帧约 0.7s，等抬手会显得没反应）。
  -- 只在 down 阶段执行一次，随后抬手的 up 阶段在这里被吃掉，不会重复触发。
  if ev.phase ~= "down" then return true end
  key_mode = false
  local L = layout(ctx)
  if Kit.hit(L.back, ev.x, ev.y) then
    router.go(ctx, "album")
    return true
  end
  local gs = groups(ctx)
  local n = 0
  for i, r in ipairs(L.rows) do
    if gs[i] and gs[i].ready and Kit.hit(r, ev.x, ev.y) then
      n = n + 1
      sel = n
      ctx:invalidate()
      return true
    end
  end
  return true
end

function M.draw(ctx, g)
  g:clear()
  -- 一页最多四组 × 五张小图，共二十张卡图；卡图单张解码约 115 KB，
  -- 宿主的解码缓存只有 512 KB，全画会反复解码。先延长预算，
  -- 并且每组最多只画前 5 张，不会同时压在缓存上。
  if ctx.budget then ctx.budget:extend() end
  Game.refresh_today(ctx)
  local L = layout(ctx)
  local gs = groups(ctx)

  -- 标题 + 双线分隔 + 返回
  Kit.text(g, L.left, L.title_y, t(ctx, "cab.title"), { font = font(ctx, 28) })
  Kit.rule(g, L.left, L.title_y + 24, L.w)
  Kit.back_arrow(g, L.back)
  local total_ready = #ready_indexes(gs)
  if total_ready == 0 then
    Kit.text(g, L.cx, L.top + 180, t(ctx, "cab.empty"), { font = font(ctx, 18), align = "center" })
    return
  end

  local small_w, small_h = 62, 68
  local shown = 0
  for i, gr in ipairs(gs) do
    local r = L.rows[i]
    if r then
      local c = gr.cfg
      if gr.ready then
        shown = shown + 1
        local focused = key_mode and shown == sel
        Kit.specimen_box(g, r, { focused = focused })

        -- 组名 + 已有/总数
        local gf = font(ctx, 14)
        Kit.text(g, r.x + 8, r.y + 14, t(ctx, "group." .. c.id), { font = gf })
        local cnt = string.format("%d/%d", #gr.owned, #c.ids)
        Kit.text(g, r.x + r.w - 8, r.y + 14, cnt,
          { font = font(ctx, 13, "0123456789/"), align = "right", tabular = true })

        -- 一排已拥有的小图（一组最多五张：同时画的图不能超过解码缓存的容量）
        local n = math.min(#gr.owned, 5)
        local total_w = n * small_w + (n - 1) * 8
        local x0 = r.x + (r.w - total_w) // 2
        for j = 1, n do
          local id = gr.owned[j]
          local sx = x0 + (j - 1) * (small_w + 8)
          local sy = r.y + 22
          g:rect(sx, sy, small_w, small_h, { radius = Cfg.S.radius, line_width = 1 })
          local img = Kit.image(ctx, id)
          if img then
            local sc = math.min((small_w - 6) / img.width, (small_h - 18) / img.height, 1)
            local dw, dh = math.floor(img.width * sc), math.floor(img.height * sc)
            g:image(img, sx + (small_w - dw) // 2, sy + 4 + (small_h - 18 - dh) // 2,
              { w = dw, h = dh })
          end
          local card = Cards.by_id[id]
          if card then
            Kit.text(g, sx + small_w // 2, sy + small_h - 7, card.name,
              { font = Kit.fit(ctx, card.name, 11, small_w - 6), align = "center" })
          end
        end

        -- 组合介绍（固定句子，不自动拼；放在卡片名字下方，不压图不压名字）
        local cap = t(ctx, c.key)
        Kit.text(g, r.x + r.w // 2, r.y + r.h - 13, cap,
          { font = Kit.fit(ctx, cap, 13, r.w - 20), align = "center" })
      else
        -- 不足 3 只：灰框 + 「还没凑齐」
        g:rect(r.x, r.y, r.w, r.h, { radius = Cfg.S.radius, line_width = 1 })
        local gf = font(ctx, 14)
        Kit.text(g, r.x + 8, r.y + r.h // 2 - 9, t(ctx, "group." .. c.id), { font = gf })
        local cnt = string.format("%d/%d", #gr.owned, #c.ids)
        Kit.text(g, r.x + r.w - 8, r.y + r.h // 2 - 9, cnt,
          { font = font(ctx, 13, "0123456789/"), align = "right", tabular = true })
        Kit.text(g, r.x + r.w // 2, r.y + r.h // 2 + 10, t(ctx, "cab.not_ready"),
          { font = font(ctx, 13), align = "center" })
      end
    end
  end

  Kit.text(g, L.cx, Kit.bottom(ctx) - 6,
    t(ctx, key_mode and "cab.hint.keys" or "cab.hint.touch"),
    { font = font(ctx, 12), align = "center" })
end

return M
