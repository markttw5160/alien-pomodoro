-- 抽卡：权重、双保底、限定卡时段、十连分配、免费卡包、碎片兑换与融合。
-- 存档读写一律经 app/state，本模块只做抽卡逻辑。
local Cards = require("app.cards")
local Cfg = require("app.config")
local S = require("app.state")

local M = {}

-- 保底计数存在 app/state（pity / pity_sr / pity_ssr），这里只读配置里的保底次数。

-- 按权重抽一个稀有度。
function M.draw_rarity(weights)
  local total = 0
  for _, w in ipairs(weights) do total = total + w[2] end
  if total <= 0 then return weights[1][1] end
  local r = math.random() * total
  for _, w in ipairs(weights) do
    r = r - w[2]
    if r <= 0 then return w[1] end
  end
  return weights[#weights][1]
end

-- 卡包权重里是否会出现（或更高）某等级。
M.pack_has_rarity = function(weights, rarity)
  local rank = Cfg.RANK[rarity] or 0
  for _, w in ipairs(weights or {}) do
    if (Cfg.RANK[w[1]] or 0) >= rank then return true end
  end
  return false
end

-- 标本许愿：抽中与许愿卡同等级时，50% 直接出许愿卡（须同系列、本批未出过）。
local function wish_hits(ctx, rarity, series, batch)
  local wid = ctx.state.wish
  if not wid then return nil end
  local wc = Cards.by_id[wid]
  if not wc or wc.rarity ~= rarity or wc.series ~= series then return nil end
  if batch and batch[wid] then return nil end
  if math.random() < 0.5 then return wc end
  return nil
end

-- 日期限定卡：现在是可抽时段吗（ctx.clock:now()）
function M.limited_available(ctx, id)
  local lc = Cfg.LIMITED_BY_ID and Cfg.LIMITED_BY_ID[id]
  if not lc then return true end              -- 非限定卡，总是可抽
  local n = ctx.clock:now()
  if not n or not n.valid then return false end -- 时间不可用时不放限定卡
  if lc.kind == "weekday" then
    -- now.weekday：0 是星期日，所以周一 = 1
    return n.weekday == lc.value
  elseif lc.kind == "odd" then
    return n.day % 2 == 1
  elseif lc.kind == "hour" then
    return n.hour == lc.value
  elseif lc.kind == "md" then
    return n.month == lc.month and n.day == lc.day
  end
  return true
end

-- 这个系列现在可抽的卡（排除不在时段的限定卡）
function M.pool_cards(ctx, series)
  local all = Cards.by_series(series)
  if #all == 0 then all = Cards.list end
  local out = {}
  for _, c in ipairs(all) do
    if M.limited_available(ctx, c.id) then out[#out + 1] = c end
  end
  return out
end

-- 从候选里挑一张：优先没抽到过的，且同一批（同一次十连/本页）不重复。
-- batch 是本次已抽集合 { id = true }；极端情况（该档位卡已抽遍）才允许重抽。
local function pick_fresh(ctx, candidates, batch)
  local fresh = {}
  for _, c in ipairs(candidates) do
    if not S.owned(ctx, c.id) and not batch[c.id] then fresh[#fresh + 1] = c end
  end
  local pool = fresh
  if #pool == 0 then
    pool = {}
    for _, c in ipairs(candidates) do
      if not batch[c.id] then pool[#pool + 1] = c end
    end
  end
  if #pool == 0 then
    -- 本批已抽遍这个档位：清空 batch 允许重抽，避免永远出不来
    for k in pairs(batch) do batch[k] = nil end
    pool = candidates
  end
  if #pool == 0 then return nil end
  local c = pool[math.random(#pool)]
  batch[c.id] = true
  return c
end

-- 该卡包的最高稀有度（保底出的就是它）。
function M.top_rarity(weights)
  local top, rank = "R", 0
  for _, w in ipairs(weights or {}) do
    local r = Cfg.RANK[w[1]] or 0
    if r > rank then top, rank = w[1], r end
  end
  return top
end

-- 抽一次卡。返回 card, is_new, boosted（是否心愿加成）。
-- batch 可选：同一批抽取的已抽集合，用于保证本批不重复。
-- pack_key 用于分卡包累计保底计数。
function M.pull(ctx, pool, batch, pack_key)
  local s = S.init(ctx)
  pack_key = pack_key or "default"
  local weights = pool.weights or Cfg.FREE_WEIGHTS
  local top = M.top_rarity(weights)
  local series = pool.series
  local rarity = M.draw_rarity(weights)
  -- 保底：所有卡包统一双保底（每个包自己配置 SR / SSR 次数，抽到对应等级就清零）
  local pack = nil
  for _, p in ipairs(Cfg.PACKS) do if p.key == pack_key then pack = p break end end
  local sr_p = Cfg.pack_sr_pity(pack)
  local ssr_p = Cfg.pack_ssr_pity(pack)
  local sr_n = S.pity_sr(ctx, pack_key)
  local ssr_n = S.pity_ssr(ctx, pack_key)
  if M.pack_has_rarity(weights, "SSR") and (ssr_n + 1) >= ssr_p then
    rarity = "SSR"
  elseif (sr_n + 1) >= sr_p then
    rarity = "SR"
  end

  local candidates = {}
  for _, c in ipairs(M.pool_cards(ctx, series)) do
    if c.rarity == rarity then candidates[#candidates + 1] = c end
  end
  if #candidates == 0 then
    candidates = M.pool_cards(ctx, series)
  end

  batch = batch or {}
  local card = wish_hits(ctx, rarity, series, batch)
  local boosted = card ~= nil
  if not card then
    card = pick_fresh(ctx, candidates, batch)
  end
  if not card then return nil, false, false, 0 end
  batch[card.id] = true

  -- 保底计数（所有包同一套）：出到对应等级就清零，否则 +1
  sr_n = S.pity_sr(ctx, pack_key)
  ssr_n = S.pity_ssr(ctx, pack_key)
  S.set_pity_sr(ctx, pack_key, (Cfg.RANK[card.rarity] or 0) >= 2 and 0 or sr_n + 1)
  if M.pack_has_rarity(weights, "SSR") then
    S.set_pity_ssr(ctx, pack_key, (Cfg.RANK[card.rarity] or 0) >= 3 and 0 or ssr_n + 1)
  end

  local is_new, shards = S.add_card(ctx, card)
  -- 周任务计数：抽卡次数、新卡张数（每周一自动重置）
  local today = S.date_key(ctx)
  local wk = today - ((today + 3) % 7)
  local st = ctx.state
  if type(st.week) ~= "table" or st.week.start ~= wk then
    st.week = { start = wk, focus = 0, pull = 0, newcard = 0 }
  end
  st.week.pull = (st.week.pull or 0) + 1
  if is_new then st.week.newcard = (st.week.newcard or 0) + 1 end
  return card, is_new, boosted, shards
end

-- 十连分配：按卡包公布的权重分配十张（与单抽同一套百分比），
-- 并保留「十连必出高稀有度」——至少一张 SR 或以上。
-- 例：普通（R60 SR25 SSR12 NBR3）十张 → R6 SR3 SSR0 NBR1（或 SSR1，按余数）；
--     秘藏（R40 SR35 SSR18 NBR7）十张 → R4 SR4 SSR2 NBR0。
function M.alloc_batch(weights, n)
  local k = #weights
  local counts, rem = {}, {}
  local total = 0
  for _, w in ipairs(weights) do total = total + w[2] end
  if k == 0 or total <= 0 or n <= 0 then return counts end
  -- ① 按权重比例取整（不强制每级至少一张：那会把 3% 的 NBR 抬成每十连必出）
  local sum = 0
  for i, w in ipairs(weights) do
    local exact = n * w[2] / total
    counts[i] = math.floor(exact)
    rem[i] = exact - counts[i]
    sum = sum + counts[i]
  end
  -- ② 剩下的名额按最大余数法补：余数大的先补，平手时高等级优先
  while sum < n do
    local best = nil
    for i = 1, k do
      if best == nil or rem[i] > rem[best]
        or (rem[i] == rem[best] and (Cfg.RANK[weights[i][1]] or 0) > (Cfg.RANK[weights[best][1]] or 0))
      then best = i end
    end
    counts[best] = counts[best] + 1
    rem[best] = rem[best] - 1
    sum = sum + 1
  end
  -- ③ 越稀有越少：高等级张数不超过低等级（万一取整后倒挂，多的往低等级调）
  for i = 2, k do
    if counts[i] > counts[i - 1] then
      counts[1] = counts[1] + (counts[i] - counts[i - 1])
      counts[i] = counts[i - 1]
    end
  end
  -- ④ 十连必出高稀有度：一张 SR 以上都没有时，从最低等级借一张（低等级尚有多余时）。
  -- 借的是 SR 这一档（最低的“高稀有度”），不会把 3%/7% 的 NBR 抬成每十连必出。
  local hi, low = nil, nil
  for i, w in ipairs(weights) do
    if (Cfg.RANK[w[1]] or 0) >= 2 then hi = i break end
  end
  if hi and (counts[hi] or 0) <= 0 then
    for i = 1, k do
      if (Cfg.RANK[weights[i][1]] or 0) < 2 and (counts[i] or 0) >= 2 then low = i break end
    end
    if low then
      counts[low] = counts[low] - 1
      counts[hi] = 1
    end
  end
  return counts
end

-- 十连抽：按分配表逐级取卡，同级内部优先未拥有且不重复。
-- pack_key 用于分卡包保底计数（十连后保底清零）。
function M.pull_batch(ctx, pool, n, pack_key)
  S.init(ctx)
  pack_key = pack_key or "default"
  local weights = pool.weights or Cfg.FREE_WEIGHTS
  local series = pool.series
  local counts = M.alloc_batch(weights, n)
  local out = {}
  local batch = {}
  local pool_cards = M.pool_cards(ctx, series)
  for i, w in ipairs(weights) do
    local rarity = w[1]
    local candidates = {}
    for _, c in ipairs(pool_cards) do
      if c.rarity == rarity then candidates[#candidates + 1] = c end
    end
    for _ = 1, (counts[i] or 0) do
      if #candidates > 0 then
        local card = wish_hits(ctx, rarity, series, batch)
        local boosted = card ~= nil
        if not card then card = pick_fresh(ctx, candidates, batch) end
        if card then
          batch[card.id] = true
          local is_new, shards = S.add_card(ctx, card)
          out[#out + 1] = { card = card, is_new = is_new, shards = shards, boosted = boosted }
        end
      end
    end
  end
  -- 保底计数按本批实际出的等级重置（与单抽同一套规则）：
  -- 出到 SR 以上才清 SR 计数；出到 SSR 才清 SSR 计数。
  local pack = nil
  for _, p in ipairs(Cfg.PACKS) do if p.key == pack_key then pack = p break end end
  local top_rank = 0
  for _, it in ipairs(out) do
    local r = Cfg.RANK[it.card.rarity] or 0
    if r > top_rank then top_rank = r end
  end
  if top_rank >= 2 then S.set_pity_sr(ctx, pack_key, 0) end
  if top_rank >= 3 and pack and M.pack_has_rarity(pack.weights, "SSR") then
    S.set_pity_ssr(ctx, pack_key, 0)
  end
  return out
end

-- 发一个免费卡包（free_packs 里记次数，商店可免费抽一次）
function M.grant_pack(ctx, index)
  local s = S.init(ctx)
  if type(s.free_packs) ~= "table" then s.free_packs = {} end
  s.free_packs[index] = (s.free_packs[index] or 0) + 1
  return s.free_packs[index]
end

-- 当前某档免费卡包还剩几张
function M.free_packs(ctx, index)
  local s = S.init(ctx)
  local n = (s.free_packs or {})[index] or 0
  return n
end

-- 消耗一张免费卡包（返回是否成功）
function M.use_pack(ctx, index)
  local s = S.init(ctx)
  if type(s.free_packs) ~= "table" then return false end
  local n = s.free_packs[index] or 0
  if n <= 0 then return false end
  s.free_packs[index] = n - 1
  return true
end

-- 碎片按 5:1 全部换成金币；返回换到的金币数。
function M.exchange_coins(ctx)
  local s = S.init(ctx)
  local shards = s.shards or 0
  local n = math.floor(shards / 5)
  if n <= 0 then return 0 end
  s.shards = shards - n * 5
  s.coins = (s.coins or 0) + n
  ctx:save_state()
  return n
end

-- 当前碎片可换多少金币（按钮文案用）。
function M.exchange_coins_preview(ctx)
  return math.floor((S.init(ctx).shards or 0) / 5)
end

-- 碎片换指定卡（只能换未拥有的卡）。返回 card, is_new, 重复碎片数。
function M.exchange_card(ctx, id)
  local c = Cards.by_id[id]
  if not c then return nil, "no_card" end
  local s = S.init(ctx)
  if S.owned(ctx, id) then return nil, "owned" end
  local cost = Cfg.SHARD_COST[c.rarity] or 0
  if (s.shards or 0) < cost then return nil, "shards" end
  s.shards = (s.shards or 0) - cost
  local is_new, gain = S.add_card(ctx, c)
  ctx:save_state()
  return c, is_new, gain
end

-- 融合：3 张同一张卡 → 随机一张高一级的卡（NBR 不再融合）。
function M.fuse(ctx, id)
  local c = Cards.by_id[id]
  if not c then return nil, "no_card" end
  if c.rarity == "NBR" then return nil, "top" end
  local s = S.init(ctx)
  if (s.collection[id] or 0) < 3 then return nil, "few" end
  s.collection[id] = s.collection[id] - 3
  if s.collection[id] <= 0 then s.collection[id] = nil end
  local next_rar = Cfg.NEXT_RANK[c.rarity]
  local cands = {}
  for _, cc in ipairs(Cards.by_series(c.series)) do
    if cc.rarity == next_rar then cands[#cands + 1] = cc end
  end
  if #cands == 0 then cands = Cards.by_series(c.series) end
  if #cands == 0 then cands = Cards.list end
  local res = cands[math.random(#cands)]
  local is_new, gain = S.add_card(ctx, res)
  ctx:save_state()
  return res, is_new, gain
end

-- 可融合的卡：持有 ≥3 张且非 NBR。
-- 排序：按持有张数由多到少（攒得最多的排最前，融合时不用往下翻）；
-- 张数相同的再按稀有度低→高、编号，与原来的次序一致，结果稳定。
function M.fusible(ctx)
  local s = S.init(ctx)
  local out = {}
  for _, c in ipairs(Cards.list) do
    if c.rarity ~= "NBR" and (s.collection[c.id] or 0) >= 3 then out[#out + 1] = c end
  end
  table.sort(out, function(a, b)
    local na, nb = s.collection[a.id] or 0, s.collection[b.id] or 0
    if na ~= nb then return na > nb end
    local ra, rb = Cfg.RANK[a.rarity] or 0, Cfg.RANK[b.rarity] or 0
    if ra ~= rb then return ra < rb end
    return a.id < b.id
  end)
  return out
end

return M
