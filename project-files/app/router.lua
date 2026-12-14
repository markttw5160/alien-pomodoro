-- 路由：同一时刻只有一个屏幕收输入、画画面。每屏实现 enter / input / draw。
local Kit = require("app.kit")
local Cards = require("app.cards")
local Game = require("app.game")
local Boot = require("app.boot")

local M = {}
local screens = {
  home = require("app.home"),
  store = require("app.store"),
  result = require("app.result"),
  album = require("app.album"),
  detail = require("app.detail"),
  cabinet = require("app.cabinet"),
  shard = require("app.shard"),
  settings = require("app.settings"),
  feedback = require("app.feedback"),
  dev = require("app.dev"),
  intro = require("app.intro"),
}
local current
-- 开场加载中：先画「正在加载…」，数据就绪后再进主页。
local loading = false
-- 导航代次：每次切页 +1。触摸在 down 时就执行，同一次点按的 up 阶段
-- 会落到新页面上；记录按下时的代次，up 时代次变了就直接丢弃，
-- 避免“按下进商店、抬手又跳下一层”的双跳。
local nav_seq = 0
local touch_seq = nil

function M.go(ctx, name, param)
  if current and current.leave then current.leave(ctx) end
  current = screens[name]
  nav_seq = nav_seq + 1
  current.enter(ctx, M, param)
  ctx:invalidate()
end

-- on_load 只做极轻的初始化：先打开字体、登记加载计划。
-- 真正的读卡表和装存档放到首帧预约一下（<b>ctx:after</b>），
-- 这样“正在加载中”这一帧先上屏，数据准备好后才画主页。
-- 是否该给这一位看首次使用说明：只在真正的新安装（还没卡、没桌宠、没专注过）
-- 并且没看过时显示；已经用过的人不会因为更新被多插一页。
local function want_intro(ctx)
  local s = ctx.state
  if s.intro_seen == true then return false end
  local fresh = next(s.collection or {}) == nil and s.pet == nil and (s.total_focus or 0) == 0
  if fresh then return true end
  -- 老用户：直接标成看过，不再打扰
  s.intro_seen = true
  ctx:save_state()
  return false
end

function M.load(ctx)
  Boot.begin(ctx)
  current = screens.home
  loading = not Boot.finished()
  if loading then
    ctx:after(20, function(c)
      Boot.finish(c)
      loading = false
      -- 首次使用先过一页说明，之后直接进主页
      M.go(c, want_intro(c) and "intro" or "home")
      c:invalidate()
    end)
  else
    M.go(ctx, want_intro(ctx) and "intro" or "home")
  end
end

function M.is_loading()
  return loading
end

function M.input(ctx, ev)
  -- 加载中不接受任何操作：避免半准备好就进页面
  if loading then return true end
  -- 返回键在屏幕层处理：屏幕里看 up，往上退一层；最外层返回 false 交给宿主。
  if ev.type == "pointer" then
    if ev.phase == "down" then
      touch_seq = nav_seq
    elseif touch_seq and touch_seq ~= nav_seq then
      -- 按下后已经切过页：这次抬起的 up 丢掉，不交给新页面
      touch_seq = nil
      return true
    end
  end
  local handled = current.input(ctx, ev) == true
  if ev.type == "pointer" and ev.phase == "up" then touch_seq = nil end
  return handled
end

function M.draw(ctx, g)
  if loading then
    Boot.draw(ctx, g)
    return
  end
  current.draw(ctx, g)
  Kit.key_hints(ctx, g)
  Kit.watermark(ctx, g)
end

-- 交给当前页面推进动画（存在时）。
function M.tick(ctx, dt_ms)
  if loading then return end
  if current and current.tick then current.tick(ctx, dt_ms) end
end

-- 当前页面是否需要持续刷新（主页动画等）。
function M.needs_tick(ctx)
  if loading then return true end
  if current and current.needs_tick then return current.needs_tick(ctx) end
  return false
end

-- 当前页是否需要「每秒重绘」：只有真的每秒变化内容的页才返回 true。
-- 没声明这个方法的页一律当作不需要（比如商店、图鉴、设置）。
function M.needs_second(ctx)
  if loading then return false end
  if current and current.needs_second then return current.needs_second(ctx) == true end
  return false
end

function M.leave(ctx)
  if current and current.leave then current.leave(ctx) end
end

return M