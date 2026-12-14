-- 桌宠成长（三阶）、罐子皮肤、专注完成奖励。
local Cards = require("app.cards")
local Cfg = require("app.config")
local S = require("app.state")

local M = {}

-- 一次专注应得金币：每满 25 分钟 1 枚（25→1、50→2、15→0 但至少 1）。
-- 专注计时是核心，短于 25 分钟的一局也给 1 枚，不至于白忙。
function M.focus_coins(focus_min)
  local per = Cfg.COIN_MINUTES
  local n = math.floor((focus_min or 0) / per)
  if n < 1 then n = 1 end
  return n
end

-- 专注完成奖励：金币数按专注分钟数算（每满 25 分钟 1 枚），倍率作为额外加成。
function M.reward_focus(ctx, focus_min)
  local s = S.refresh_today(ctx)
  s.streak = (s.streak or 0) + 1
  local rate = s.settings and (s.settings.rate or 1) or 1
  if rate < 1 then rate = 1 end
  local base = M.focus_coins(focus_min)
  local gain = math.floor(base * rate + 0.5)
  s.coins = s.coins + gain
  s.total_focus = (s.total_focus or 0) + 1
  s.today.focus = s.today.focus + 1
  s.last_focus_key = S.date_key(ctx)   -- 写“今天练过”，想你了的暗一点据此判定
  -- 连续打卡点亮今天 + 周任务专注计数（data 模块只管存，不依赖它避免循环引用）
  if type(s.focus_days) ~= "table" then s.focus_days = {} end
  -- 只记最近 180 天：这个表一天一条，不封顶会把存档撞过 16 KB 上限（闪退）。
  -- 与 S.prune 同一个口径，保证写入端和读取端一致。
  if s.last_focus_key then s.focus_days[s.last_focus_key] = true end
  -- 时钟不可用时 date_key 为 nil：此时只记金币与次数，不算周任务，
  -- 不能拿 nil 去做减法（那样整局结算直接报错）。
  if s.last_focus_key then
    local wk = s.last_focus_key - ((s.last_focus_key + 3) % 7)
    if type(s.week) ~= "table" or s.week.start ~= wk then
      s.week = { start = wk, focus = 0, pull = 0, newcard = 0 }
    end
    s.week.focus = (s.week.focus or 0) + 1
  end
  M.grow_pet(ctx)
  return gain
end

-- 中断专注：连击清零，不入账。
function M.break_streak(ctx)
  ctx.state.streak = 0
end

-- 设置桌宠：任何已拥有的卡都能换。新宠各自记成长（旧宠的成长保留）。
-- 注意：每只宠的喂食次数存在 pet_grow[id] 里，所以换回来就是原来的阶。
function M.set_pet(ctx, id)
  if not S.owned(ctx, id) then return false end
  local s = S.init(ctx)
  s.pet = id
  ctx:save_state()
  return true
end

function M.pet(ctx)
  return ctx.state.pet or nil
end

-- 桌宠成长：三阶（幼体 / 成体 / 完全体），每完成一次 25 分钟专注算喂 1 次，
-- 喂满 10 次升一阶。只正向累积：断了不掉阶、不惩罚。每只宠各自记成长。
function M.pet_feed(ctx, id)
  local s = S.init(ctx)
  id = id or s.pet
  if not id then return 0 end
  local n = (s.pet_grow[id] or 0) + 1
  s.pet_grow[id] = n
  return n
end

-- 当前宠的累计喂食次数
function M.pet_fed(ctx, id)
  local s = S.init(ctx)
  id = id or s.pet
  if not id then return 0 end
  return s.pet_grow[id] or 0
end

-- 成长阶段 1/2/3：每阶 10 次，满 20 次到完全体后不再升（但次数继续累加）
function M.pet_stage(ctx, id)
  local n = M.pet_fed(ctx, id)
  local st = 1 + n // Cfg.PET_FEED_PER_STAGE
  if st > 3 then st = 3 end
  return st
end

-- 兼容旧接口：桌宠成长等级 = 阶段（1..3）
function M.pet_level(ctx)
  return M.pet_stage(ctx)
end

-- 每完成一次专注：喂当前桌宠一次（只增不减）
function M.grow_pet(ctx)
  M.pet_feed(ctx, M.pet(ctx))
  return M.pet_stage(ctx)
end

-- 距离今天最后一次专注过去了几天（0 = 今天专注过）。只用于把画面调“淡一点”，不惩罚。
function M.pet_idle_days(ctx)
  local s = S.init(ctx)
  local today = S.date_key(ctx)
  local last = s.last_focus_key or s.pet_since_key or today
  local d = (today or 0) - (last or 0)
  if d < 0 then d = 0 end          -- 时间往回调不当作闲置
  if d > 1 then d = 1 end          -- 只区分“今天练过”与“隔了一天”
  return d
end

-- 当前罐子皮肤 id（默认玻璃罐）。
function M.skin(ctx)
  local s = S.init(ctx)
  local id = s.skin
  if type(id) ~= "string" or not Cfg.SKIN_BY_ID[id] then return Cfg.DEFAULT_SKIN end
  return id
end

-- 已买下的皮肤列表（玻璃罐与番茄钟永远免费拥有）。
function M.skin_owned(ctx, id)
  if id == Cfg.DEFAULT_SKIN or id == "glass" or id == "tomato" then return true end
  local s = S.init(ctx)
  if type(s.skins) ~= "table" then return false end
  return s.skins[id] == true
end

-- 买皮肤：金币够则扣费并记入已购买。返回 true 或 nil, err。
function M.buy_skin(ctx, id)
  local def = Cfg.SKIN_BY_ID[id]
  if not def then return nil, "no_skin" end
  if M.skin_owned(ctx, id) then return nil, "owned" end
  local s = S.init(ctx)
  if (s.coins or 0) < def.price then return nil, "coins" end
  s.coins = s.coins - def.price
  if type(s.skins) ~= "table" then s.skins = {} end
  s.skins[id] = true
  s.skin = id
  ctx:save_state()
  return true
end

-- 切换皮肤：只能切到已拥有的。
function M.set_skin(ctx, id)
  if not Cfg.SKIN_BY_ID[id] then return false end
  if not M.skin_owned(ctx, id) then return false end
  local s = S.init(ctx)
  s.skin = id
  ctx:save_state()
  return true
end

return M
