-- 开发者模式：点设置页的小入口直接进面板（不再有口令校验）。
-- 面板里金币无限，提供解锁/重置图鉴等调试入口；退出后一切按当前现状保存。
local Game = require("app.game")
local Cards = require("app.cards")
local Kit = require("app.kit")
local Cfg = require("app.config")

local M = {}
local router
local toast = nil
local focus = 1
local key_mode = false
-- 恢复出厂二次确认：true 时弹确认框，只有点「确认」才真的清档
local pending_factory = false

local function font(ctx, px, sample) return Kit.font(ctx, px, sample) end
local function t(ctx, key, p) return ctx.i18n:t(key, p) end

-- 面板按钮：开发者专属动作
local ACTIONS = {
  { id = "unlock_all", label = "dev.unlock_all" },
  { id = "unlock_main", label = "dev.unlock_main" },
  { id = "unlock_xmas", label = "dev.unlock_xmas" },
  { id = "reset_album", label = "dev.reset_album" },
  { id = "add_coins", label = "dev.add_coins" },
  { id = "clear_pity", label = "dev.clear_pity" },
  { id = "reset_today", label = "dev.reset_today" },
  { id = "factory", label = "dev.factory" },
  { id = "exit", label = "dev.exit" },
}

local function layout(ctx)
  local L = Kit.frame(ctx)
  local gap = Cfg.S.sm
  L.title_y = L.top + 22
  L.coin = { x = L.right - 106, y = L.top, w = 102, h = 38 }

  -- 面板：左上角箭头返回（回设置，不退出），标题让到箭头右边。
  -- 箭头与右上角金币框分处两端，中间留足空白，任何屏宽下都不会压到一起。
  L.status_y = L.top + 72
  L.exit_hint = { x = L.left, y = L.top + 2, w = 44, h = 36 }
  L.panel_title_x = L.left + 56
  local n = #ACTIONS
  L.actions = {}
  local top = L.top + 104
  local bottom = L.bottom - 10
  local avail = bottom - top
  local gap2 = 8
  local bh = (avail - gap2 * (n - 1)) // n
  if bh > 54 then bh = 54 end
  if bh < 30 then bh = 30 end
  local used = bh * n + gap2 * (n - 1)
  local y = top + math.max(0, (avail - used) // 2)
  for i = 1, n do
    L.actions[i] = { x = L.left, y = y + (i - 1) * (bh + gap2), w = L.w, h = bh }
  end
  return L
end

function M.enter(ctx, r)
  router = r
  Game.init(ctx)
  Cards.load(ctx)
  key_mode = not ctx.input.pointer
  focus = 1
  toast = nil
  pending_factory = false
  -- 不再有口令校验：点开发者入口就直接进面板（开发者模式当场开启）
  Game.enter_dev(ctx)
end

-- 退出页面时收尾（已无输入框，保留钩子）
function M.leave(ctx)
end

local function run_action(ctx, id)
  if id == "unlock_all" then
    Game.dev_unlock_all(ctx)
    toast = t(ctx, "dev.done_unlock", { label = t(ctx, "dev.unlock_all") })
  elseif id == "unlock_main" then
    Game.dev_unlock_series(ctx, "main")
    toast = t(ctx, "dev.done_unlock", { label = t(ctx, "album.main") })
  elseif id == "unlock_xmas" then
    Game.dev_unlock_series(ctx, "xmas")
    toast = t(ctx, "dev.done_unlock", { label = t(ctx, "album.xmas") })
  elseif id == "reset_album" then
    Game.dev_reset_album(ctx)
    toast = t(ctx, "dev.done_reset")
  elseif id == "add_coins" then
    local s = Game.init(ctx)
    s.coins = s.coins + 1000
    ctx:save_state()
    toast = t(ctx, "dev.done_add")
  elseif id == "clear_pity" then
    Game.dev_clear_pity(ctx)
    toast = t(ctx, "dev.done_pity")
  elseif id == "reset_today" then
    Game.dev_reset_today(ctx)
    toast = t(ctx, "dev.done_today")
  elseif id == "factory" then
    -- 二次确认：这里只弹框，不清任何数据（真正执行在 do_factory_reset）
    pending_factory = true
  elseif id == "exit" then
    Game.exit_dev(ctx)
    router.go(ctx, "settings")
    return
  end
  ctx:invalidate()
end

-- 恢复出厂确认框：尺寸与两个按钮的算法与设置页买罐子确认框完全一致。
local function confirm_rects(ctx)
  local w, h = 380, 200
  local x = (ctx.screen.width - w) // 2
  local y = (ctx.screen.height - h) // 2
  local bh = 52
  local gap = 12
  local bw = (w - 32 - gap) // 2
  return { x = x, y = y, w = w, h = h },
    { x = x + 16, y = y + h - 16 - bh, w = bw, h = bh },
    { x = x + 16 + bw + gap, y = y + h - 16 - bh, w = w - 32 - bw - gap, h = bh }
end

-- 确认后才真正清档
local function do_factory_reset(ctx)
  pending_factory = false
  Game.dev_factory_reset(ctx)
  toast = t(ctx, "dev.done_factory")
  focus = 1
  ctx:invalidate()
end

function M.on_key(ctx, ev)
  if ev.key == "back" then
    if ev.phase ~= "up" then return true end
    -- 确认框开着时，返回键只关确认框，什么都不清、也不离开面板
    if pending_factory then
      pending_factory = false
      ctx:invalidate()
      return true
    end
    -- 面板按返回键：回设置页，但开发者模式保持开启（不会误退）
    router.go(ctx, "settings")
    return true
  end
  if ev.phase ~= "down" then return true end
  key_mode = true

  -- 确认框开着时，按键只在确认框里走（OK 才真清档）
  if pending_factory then
    if ev.key == "ok" then do_factory_reset(ctx) end
    return true
  end

  -- 面板
  local n = #ACTIONS
  if ev.key == "down" or ev.key == "right" then
    focus = focus % n + 1
    ctx:invalidate()
  elseif ev.key == "up" or ev.key == "left" then
    focus = (focus - 2) % n + 1
    ctx:invalidate()
  elseif ev.key == "ok" then
    run_action(ctx, ACTIONS[focus].id)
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

  -- 恢复出厂确认框开着时，先处理确认框里的两个按钮
  if pending_factory then
    local _, b_ok, b_cancel = confirm_rects(ctx)
    if Kit.hit(b_ok, ev.x, ev.y) then
      do_factory_reset(ctx)
      return true
    end
    if Kit.hit(b_cancel, ev.x, ev.y) then
      pending_factory = false
      ctx:invalidate()
      return true
    end
    return true
  end

  if toast then toast = nil ctx:invalidate() return true end
  -- 面板：左上角箭头返回（回设置，不退出开发者模式）
  if Kit.hit(L.exit_hint, ev.x, ev.y) then
    router.go(ctx, "settings")
    return true
  end
  for i, b in ipairs(L.actions) do
    if Kit.hit(b, ev.x, ev.y) then
      focus = i
      run_action(ctx, ACTIONS[i].id)
      return true
    end
  end
  return true
end

-- 面板
local function draw_panel(ctx, g, L)
  -- 标题右移，让出左上角的箭头返回按钮
  Kit.text(g, L.panel_title_x, L.title_y, t(ctx, "dev.title"),
    { font = Kit.fit(ctx, t(ctx, "dev.title"), 26, L.coin.x - 12 - L.panel_title_x) })
  Kit.coin_box(g, L.coin, "∞", font(ctx, 24, "0123456789"))
  Kit.rule(g, L.left, L.title_y + 22, L.w)

  -- 右上角箭头返回：回设置页，不退出开发者模式；只有点「关闭」才真正退出
  Kit.back_arrow(g, L.exit_hint)

  local owned = Game.owned_count(ctx)
  local total = Cards.total()
  local status = t(ctx, "dev.panel_status")
  Kit.text(g, L.left, L.status_y, status, { font = Kit.fit(ctx, status, 15, L.w - 100) })
  Kit.text(g, L.right, L.status_y,
    string.format("%d/%d", owned, total),
    { font = font(ctx, 15, "0123456789/"), align = "right", tabular = true })

  for i, a in ipairs(ACTIONS) do
    local label = t(ctx, a.label)
    local is_exit = a.id == "exit"
    Kit.button(g, L.actions[i], label, {
      font = Kit.fit(ctx, label, 20, L.actions[i].w - 20),
      filled = is_exit,
      focused = key_mode and focus == i,
    })
  end

  if toast then
    local f = font(ctx, 17)
    local w = math.min(384, ctx.screen.width - 80)
    local h = 48
    local x = (ctx.screen.width - w) // 2
    local y = L.bottom - 8
    g:rect(x, y - h, w, h, { fill = true, radius = Cfg.S.radius })
    Kit.text(g, x + w // 2, y - h // 2, toast,
      { font = Kit.fit(ctx, toast, 17, w - 20), align = "center", color = Cfg.PAPER })
  end

  -- 恢复出厂二次确认框（样式同设置页买罐子确认框）
  if pending_factory then
    local box, b_ok, b_cancel = confirm_rects(ctx)
    g:rect(box.x, box.y, box.w, box.h, { fill = true, color = Cfg.PAPER, radius = Cfg.S.radius })
    g:rect(box.x, box.y, box.w, box.h, { radius = Cfg.S.radius, line_width = Cfg.S.line_bold })
    local title = t(ctx, "dev.factory.title")
    Kit.text(g, box.x + box.w // 2, box.y + 40, title,
      { font = Kit.fit(ctx, title, 20, box.w - 32), align = "center" })
    local lines = { t(ctx, "dev.factory.body1"), t(ctx, "dev.factory.body2") }
    for i, line in ipairs(lines) do
      Kit.text(g, box.x + box.w // 2, box.y + 78 + (i - 1) * 24, line,
        { font = Kit.fit(ctx, line, 16, box.w - 36), align = "center" })
    end
    Kit.button(g, b_ok, t(ctx, "skin.confirm.ok"), {
      font = font(ctx, 19), filled = true,
    })
    Kit.button(g, b_cancel, t(ctx, "skin.confirm.cancel"), {
      font = font(ctx, 19), focused = false,
    })
  end
end

function M.draw(ctx, g)
  g:clear()
  Game.refresh_today(ctx)
  local L = layout(ctx)
  draw_panel(ctx, g, L)
  Kit.key_hints(ctx, g)
end

return M