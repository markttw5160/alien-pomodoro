-- 番茄钟计时：只在 ctx.state 存「结束时刻」和阶段，剩余每次重算。
-- 阶段：idle / focus / short / long。paused 存暂停时的剩余秒数。
local Game = require("app.game")

local M = {}

function M.phase(ctx)
  return ctx.state.phase or "idle"
end

-- 剩余秒数；没在计时返回 nil。
function M.remaining(ctx)
  local s = ctx.state
  if s.paused then return s.paused end
  if not s.end_sec then return nil end
  local now = Game.now_sec(ctx)
  if not now then return nil end
  return math.max(0, s.end_sec - now)
end

-- 当前阶段的总秒数（用于画表盘比例）。
function M.total_sec(ctx)
  local s = ctx.state
  local st = s.settings
  if not st then return 25 * 60 end
  if s.phase == "focus" then return st.focus * 60 end
  if s.phase == "short" then return st.short * 60 end
  if s.phase == "long" then return st.long * 60 end
  return st.focus * 60
end

local function start_phase(ctx, phase, seconds)
  local s = ctx.state
  s.phase = phase
  s.paused = nil
  if seconds <= 0 then
    s.end_sec = nil
  else
    s.end_sec = Game.now_sec(ctx) + seconds
  end
  ctx:save_state()
end

function M.start(ctx, phase)
  local s = ctx.state
  local st = s.settings
  if phase == "focus" then
    start_phase(ctx, "focus", st.focus * 60)
  elseif phase == "short" then
    start_phase(ctx, "short", st.short * 60)
  elseif phase == "long" then
    start_phase(ctx, "long", st.long * 60)
  end
  return true
end

function M.paused(ctx)
  return ctx.state.paused ~= nil
end

function M.pause(ctx)
  local s = ctx.state
  if s.phase == "idle" then return false end
  if s.end_sec == nil and s.paused == nil then return false end
  s.paused = M.remaining(ctx)
  s.end_sec = nil
  ctx:save_state()
  return true
end

function M.resume(ctx)
  local s = ctx.state
  local left = s.paused
  if not left then return false end
  s.end_sec = Game.now_sec(ctx) + left
  s.paused = nil
  ctx:save_state()
  return true
end

-- 下一个该做的休息：到间隔就长休息，否则短休息。
function M.next_break_phase(ctx)
  local s = ctx.state
  local every = s.settings.every or 4
  local cycle = s.cycle or 0
  if every > 0 and cycle > 0 and cycle % every == 0 then return "long" end
  return "short"
end

-- 直接开始一次休息（自动选短或长）。
function M.start_break(ctx)
  return M.start(ctx, M.next_break_phase(ctx))
end

-- 点主按钮：idle 开始专注，计时中切换暂停/继续。
function M.toggle(ctx)
  local phase = M.phase(ctx)
  if phase == "idle" then return M.start(ctx, "focus") end
  if M.paused(ctx) then return M.resume(ctx) end
  return M.pause(ctx)
end

-- 专注到点结算：+奖励、推进循环、进短或长休息。返回金币与是否长休息。
function M.complete_focus(ctx)
  local s = ctx.state
  local gain, bonus = Game.reward_focus(ctx, s.settings.focus)
  s.cycle = (s.cycle or 0) + 1
  local every = s.settings.every
  local is_long = every and every > 0 and (s.cycle % every == 0)
  ctx:save_state()
  if is_long then M.start(ctx, "long") else M.start(ctx, "short") end
  return gain, is_long, bonus
end

-- 休息结束：回 idle，等用户点开始。
function M.finish(ctx)
  local s = ctx.state
  s.phase = "idle"
  s.end_sec = nil
  s.paused = nil
  ctx:save_state()
end

-- 主动中断专注：不结算奖励，连击清零。
function M.abort(ctx)
  local s = ctx.state
  if s.phase == "focus" then Game.break_streak(ctx) end
  s.phase = "idle"
  s.end_sec = nil
  s.paused = nil
  ctx:save_state()
end

-- 跳过当前休息。
function M.skip_break(ctx)
  if M.phase(ctx) ~= "short" and M.phase(ctx) ~= "long" then return false end
  M.finish(ctx)
  return true
end

-- 到点了就结算：专注补奖励，休息回 idle。返回 "focus" / "break" / nil。
function M.settle_if_due(ctx)
  local left = M.remaining(ctx)
  if left == nil or left > 0 then return nil end
  local phase = M.phase(ctx)
  if phase == "focus" then
    M.complete_focus(ctx)
    return "focus"
  elseif phase == "short" or phase == "long" then
    M.finish(ctx)
    return "break"
  end
  return nil
end

return M
