-- 业务门面：状态存档（app/state）、抽卡（app/gacha）、桌宠成长（app/petgrow）
-- 各自独立成模块，这里合并回原来的 Game 接口，调用方不用改；下面是开发者工具。
local Cards = require("app.cards")
local State = require("app.state")
local Gacha = require("app.gacha")
local Petgrow = require("app.petgrow")

local M = {}
local function merge(src)
  for k, v in pairs(src) do M[k] = v end
end
merge(State)
merge(Gacha)
merge(Petgrow)

-- 皮肤相关：显式转发到 petgrow。
-- 合并已能带上这些函数，但曾经因为门面上取不到 buy_skin（nil）而闪退，
-- 这里再显式挂一遍，保证 Game.skin / skin_owned / buy_skin / set_skin 一定存在。
M.skin = Petgrow.skin
M.skin_owned = Petgrow.skin_owned
M.buy_skin = Petgrow.buy_skin
M.set_skin = Petgrow.set_skin

-- 开发者模式：开着时金币显示无限、抽卡不扣钱。
function M.dev(ctx)
  return ctx.state.dev == true
end

function M.enter_dev(ctx)
  local s = M.init(ctx)
  if not s.dev then
    -- 进入时记下真实金币，退出时恢复
    s.dev_coins = s.coins
    s.dev = true
  end
  ctx:save_state()
end

function M.exit_dev(ctx)
  local s = M.init(ctx)
  if s.dev then
    -- 退出开发者模式：金币按当前现状保留（开发中花掉的不退）
    s.dev = false
    s.dev_coins = s.coins
  end
  ctx:save_state()
end

-- 开发：解锁全部图鉴
function M.dev_unlock_all(ctx)
  local s = M.init(ctx)
  for _, c in ipairs(Cards.list) do
    if not s.collection[c.id] then
      s.collection[c.id] = 1
      s.order[#s.order + 1] = c.id
    end
  end
  s.dev_unlocked_all = true
  ctx:save_state()
end

-- 开发：清空保底计数
function M.dev_clear_pity(ctx)
  local s = M.init(ctx)
  s.pity = {}
  s.pity_sr = {}
  s.pity_ssr = {}
  ctx:save_state()
end

-- 开发：重置今日进度（专注数、今日金币、连击）
function M.dev_reset_today(ctx)
  local s = M.init(ctx)
  s.today = { date = M.date_key(ctx), focus = 0 }
  s.streak = 0
  s.total_focus = 0
  ctx:save_state()
end

-- 开发：恢复出厂（除了开发者开关本身，其余全部清空重来）
function M.dev_factory_reset(ctx)
  local s = M.init(ctx)
  local keep_dev = s.dev
  s.coins = 0
  s.settings = State.defaults()
  s.collection = {}
  s.order = {}
  s.pity = {}
  s.pity_sr = {}
  s.pity_ssr = {}
  s.shards = 0
  s.bonus_claimed = {}
  s.wish = nil
  s.pet = nil
  s.streak = 0
  s.total_focus = 0
  s.cycle = 0
  s.phase = "idle"
  s.end_sec = nil
  s.paused = nil
  s.mode = "focus"
  s.today = { date = M.date_key(ctx), focus = 0 }
  s.dev_unlocked_all = false
  s.dev = keep_dev
  -- 恢复出厂：皮肤回到新装默认（番茄钟），并清掉“亲手选过”标记
  M.reset_skin(s)
  ctx:save_state()
end

-- 开发：清空图鉴（保留桌宠指向的卡，否则主页没图可画）
function M.dev_reset_album(ctx)
  local s = M.init(ctx)
  s.collection = {}
  s.order = {}
  s.bonus_claimed = {}
  s.dev_unlocked_all = false
  if s.wish and not s.collection[s.wish] then s.wish = nil end
  ctx:save_state()
end

-- 开发：一键抽完某个系列（按图鉴顺序全拿）
function M.dev_unlock_series(ctx, series)
  local s = M.init(ctx)
  for _, c in ipairs(Cards.by_series(series)) do
    if not s.collection[c.id] then
      s.collection[c.id] = 1
      s.order[#s.order + 1] = c.id
    end
  end
  ctx:save_state()
end

return M
