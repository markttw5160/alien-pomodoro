-- 入口：把生命周期回调交给 router；on_tick 用来推进主页动画与到点结算。
local Router = require("app.router")
local Timer = require("app.timer")

local ticking = false
local clock_armed = false

-- 前置声明：arm_clock 的到点回调里要调 sync_tick，两者互相引用。
local sync_tick

-- 静止时也要让顶栏时钟走动：排一个到下一分钟整点的单向唤醒，
-- 到点刷一帧后重新排（每分钟一次），不占用淡屏动画帧。
local function arm_clock(ctx)
  if clock_armed then return end
  local now = ctx.clock and ctx.clock:now()
  if not (now and now.valid) then return end
  local left = 60 - ((now.local_sec or 0) % 60) + 1
  clock_armed = true
  ctx:after(left * 1000, function(c)
    clock_armed = false
    sync_tick(c)
    c:invalidate()
    arm_clock(c)
  end)
end

function sync_tick(ctx)
  local active = Timer.phase(ctx) ~= "idle"
  -- 主页动画也需要 tick（气泡/桌宠浮动）：只要任何页面需要就开启。
  -- 墨水屏帧间隔约 0.7s：400ms 采样太密只会多耗电、多抢占整屏刷新。
  -- 气泡 3–5 秒一个循环、桌宠 2–3 秒一个周期，1000ms 采样依然连贯，
  -- 同时点按钮时屏幕被动画帧占用的次数减半，反馈来得更快。
  local anim = Router.needs_tick and Router.needs_tick(ctx) or false
  local period = 0
  if active or anim then period = 1000 end
  if period > 0 then
    if not ticking or ticking ~= period then
      ticking = period
      ctx:set_tick(period)
    end
  else
    if ticking then
      ticking = false
      ctx:set_tick(0)
    end
    -- 完全静止时只靠到点唤醒让时钟走字
    arm_clock(ctx)
  end
end

function on_load(ctx)
  -- 抽卡用随机：按设备时间做一次种。
  local now = ctx.clock and ctx.clock:now()
  if now and now.epoch_sec then math.randomseed(now.epoch_sec) end
  Router.load(ctx)
  sync_tick(ctx)
end

function on_draw(ctx, g)
  ctx.budget:extend()
  Router.draw(ctx, g)
end

function on_input(ctx, ev)
  local handled = Router.input(ctx, ev)
  sync_tick(ctx)
  return handled
end

-- 每秒醒来：到点结算、推进各页面自己的动画。
-- 只有「真的每秒变化」的页面才整屏重绘：主页有倒计时，结果页有逐张开牌。
-- 商店、图鉴、设置这些静态页面计时中也不重绘——否则墨水屏每秒全屏刷一次，
-- 看起来就是不停闪屏。页面自己声明 needs_second() 返回 true 才重画。
function on_tick(ctx, dt_ms)
  local settled = Timer.settle_if_due(ctx)
  local ticker = Router.tick
  if ticker then ticker(ctx, dt_ms) end
  sync_tick(ctx)
  if settled or (Timer.phase(ctx) ~= "idle" and Router.needs_second(ctx)) then
    ctx:invalidate()
  end
end

function on_leave(ctx)
  clock_armed = false
  ticking = false
  Router.leave(ctx)
end