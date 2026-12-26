# 《王冠与议会》数据架构、Schema 与数据血缘

> 现状文档，2026-10-01，以分支 `claude/lucid-cerf-1tx264` 的代码为准。
> 内核的调用接口见 [`KERNEL_INTERFACE.md`](../architecture/KERNEL_INTERFACE.md)，内部结构（状态字段、事务、一天的流程、子系统）见 [`KERNEL_INTERNALS.md`](../architecture/KERNEL_INTERNALS.md)；
> 本文写的是**现在实际怎么存、怎么流、改一处会牵动哪里**。每个结论都标出了代码位置，代码变了以代码为准。

---

## 0. 一页看懂

游戏的数据分五层：上游原料经过**构建**变成定义层，定义层在运行时和**状态层**一起被内核读取，算出**派生层**，最后呈现到界面和存档。

```mermaid
flowchart TB
  L0["L0 上游原料（不进游戏）<br/>Azgaar 地图 JSON · 美术提示词库 · Z-Image / Qwen 出图 · Tripo 模型 · 裁决"]
  L1["L1 定义层（静态，git 管理）<br/>data/*.csv 87 张 · 地图包 data/maps/{id}/ 32 张 · 数据位图 · 故事文本 · 美术资源 · 3D 世界（构建产物）"]
  ENG(["内核<br/>TickEngine · ActionSystem · WorldLedger"])
  L2["L2 状态层<br/>GameState：只存变过的部分 + 每类变化一本日志"]
  L3["L3 派生层（可随时重算）<br/>RealmEconomy 缓存 · Intel 认知 · Ledger.galaxy 星图 · 3D 地图图层"]
  L4["L4 输出<br/>卡片 · 地图 · 新闻条 · 信件 · TickReport 月报 · 存档 JSON"]
  L0 -->|"导入、烘焙、出图安装、build_pack.sh"| L1
  L1 -->|"只读"| ENG
  ENG <-->|"读写，每笔带理由"| L2
  ENG --> L3 --> L4
  L2 -->|"SaveLoad：整份写成一个 JSON"| L4
```

三条贯穿全局的规则：

1. **定义和状态分开。** 定义层只读；状态层只记录"和定义不一样的地方"。没动过的省份、庄园、世界字段在状态里根本不出现，读的时候回落到定义层。
2. **每一次改动都带理由。** 好感、领土、庄园、世界字段、账目，每次写入都有一条带 `reason` 的日志（不变量 4）。
3. **确定、整数、一次取整。** 一个种子化的随机流（`GameState.rng`）；经济只在庄园一级取整一次，省和王国都是整数相加（不变量 2、11）。

---

## 1. 五层数据

| 层 | 是什么 | 在哪 | 谁写 | 改了要做什么 |
| --- | --- | --- | --- | --- |
| L0 上游原料 | Azgaar 地图 JSON、提示词库、生成的原图、Tripo 原始模型、裁决 | `assets/maps/model_wip/<id>/*Full*.json`、`docs/references/`、`assets/3D/model_wip/`、`assets/2D/model_wip/`、`assets/maps/model_wip/`（git 忽略） | 人和外部工具 | 重新导入或重新安装 |
| L1 定义层 | 规则和内容：所有数值、表、地图包、故事文本、美术 | `data/`、`data/maps/<id>/`、`assets/`、`game_story/` | 人、导入器、安装脚本、构建脚本 | 多数只要重启游戏；3D 外观相关的要重建世界（§6） |
| L2 状态层 | 一局游戏此刻的样子 | `GameState`（`scripts/kernel/game_state.gd`）、`Character` | 只有内核（`Kernel` 经 `ActionSystem` / `TickEngine` / `WorldLedger`） | 新字段要进 `to_dict` / `from_dict` |
| L3 派生层 | 由 L1 + L2 算出来、可丢弃的结果 | `RealmEconomy` 缓存、`Intel`、`Ledger.galaxy`、`RealmBorders` 的边界线、3D 图层 | 内核和视图 | 不用管，输入变了自动重算 |
| L4 输出 | 玩家看到的和存下来的 | 界面、3D 地图、新闻条、信件、存档 JSON、`TickReport` | 界面层（只读状态） | — |

---

## 2. Schema

### 2.1 定义层：`data/*.csv`（87 张，按领域）

全部由 `DataRepository`（`scripts/kernel/data_repository.gd`）在启动时读入内存；`data/` 下有 `.gdignore`，Godot 不会把它们当翻译文件导入。**设计数值只能放在这里，不能写死在脚本里。**

| 领域 | 主要表（行数） | 主键 | 主要读者 |
| --- | --- | --- | --- |
| 平衡总表 | `balance.csv`（987） | `key` | 几乎所有系统，`data.bal("key")` |
| 宫廷人物 | `founding_council`（5）、`roles`（584）、`character_traits`（45）、`council_seats`（9）、`relationships`（58）、`templates`（599）、`concerns`（14）、`candidates`（3）、`council_phases`（2，议会从哪个月起帮多少） | `id` / `trait_code` / `seat_code` | `CharacterFactory`、`OpinionDrift`、`RelationshipGraph`、对白模板、`ConcernScanner`、`CouncilSeats`、`CouncilPhase` |
| 命令与成本 | `policy_actions_court_additions`（28）、`policy_actions_domain`（8）、`action_signatures`（34）、`order_costs`（38）、`metric_polarity`（16） | `action_code` / `metric` | `ActionRule`、`OrderCost`、`ActionSignature`（类）；`ActionSystem`、`OrderCosts`、`OrderPipeline` |
| 世界账本与认知 | `world_schema`（43）、`world_rules`（8）、`facts`（9）、`intel_facts`（9） | `path` / `fact_code` | `WorldLedger`（LLM 能改什么、改多少）、`ClaimLedger`、`Intel` |
| 事件 | `events`（34）、`event_choices`（102）、`chapter_events`（141）、`chapter_event_choices`（406）、`chapter_branches`（165）、`chapter_arcs`（20）、`arc_beats`（2）、`arc_stages`（12，每条故事线的各个阶段和进入条件）、`arc_moves`（40，哪些回答推动哪条故事线；`choices` 为空 = 每个回答）、`arc_texts`（50，编年史页上每个阶段怎么说：`part` 为 `stands` 现状或 `help` 国王能做什么，同一部分取 `order` 最小且 `requires` 成立的一行，`requires` 只能问国王已经知道的事；`figures_of` = 文中的数字取自哪个结局的条件）、`chapter_cards`（7）、`faction_escalation`（6）、`factions`（5；有 `axis` 和 `side` 的派系会自己形成，`leader` 为空，见 `COUNCIL_SYSTEM.md` "Factions that form by themselves"）、`faction_leverage`（12）、`faction_beats`（10）、`faction_demands`（6）、`revolt_commands`（2，谁起兵时带走哪些团）、`revolt_kin`（1，谁跟着叛军离开宫廷）、`revolt_ends`（7，叛乱何时算赢或算输）、`story_people`（22，剧情还需要谁：每行是一种「不再需要此人」的情形，从 `from_tick` 月起且 `done_when`（`TriggerDsl`）成立；一人可有几行，任一行成立即可；没有行的人剧情不需要，`never` = 一直需要；需要的人在战争中只会受伤，不会阵亡或被俘，国王也不能流放，见 `StoryPeople`）、`crown_proofs`（1，剧情让国王握有谁的罪证：`requires`（`TriggerDsl`）成立即有，流放时少损正统性，见 `Punishments`） | `event_id` / `choice_id` / `branch_id` | `EventSystem`、`EventEffects`、`TriggerDsl` |
| 家族的兵 | `summons_answers`（5） | 行序（第一行 `min_score` 被分数达到的即为回答） | `HouseSummons` |
| 外国的态度 | `standing_bands`（5） | 行序（从最高的 `min_standing` 往下；第一行被名望达到的即为所在档） | `ForeignCourts`、`ForeignCourts.stance_of` |
| 庄园与经济 | `manor_focus`（12）、`manor_buildings`（23）、`building_inputs`（8）、`manor_estates`（36）、`goods_economy`（71）、`goods_economy_defaults`（16）、`workshop_rates`（3） | `focus_code` / `building_code` / `good_code` | `MapManors`、`ManorEconomy`、`RealmEconomy`、`IndustrySystem`、`WorkshopSystem` |
| 治理（LEDGER） | `ledger_governance`（4）及 `ledger_*` 其余 9 张 | `flow_type` / `type_id` / `link_id` | `Governance`、`Ledger`、`LedgerResolvers` |
| 军事、信使、天气 | `army_*`（11 张）、`duel_fates`（战前决斗败者的结局与权重，`fate,weight`，按文件顺序；`commanders.csv` 的 `story_cast` 列：1 = 剧情角色，败了只受伤）、`unit_models`、`courier_kinds`、`road_speed`、`spy_difficulty`、`weather`、`weather_odds` | `arm` / `tier` / `kind` | `ArmySystem`、`SupplyLines`、`CourierSystem`、`SpySystem`、`Weather` |
| 法律 | `laws`（31）、`law_effects` | `law_code` | `LawSystem`、`CampLaws`、`LawDecrees`（状态：`law_decree`、`law_in_force`、`law_cooldown`） |
| 3D 地图外观 | `map3d_bake`（150）、`map3d_fields`（37）、`map3d_farm_zones`、`map3d_houses`（17）、`map3d_house_variants`、`map3d_trees`、`map3d_tree_crowns`、`map3d_settlements`、`map3d_animation`（情境 → 动作，见下）、`graphics_quality`（4）、`terrain_palette`（68） | `key` / `type` / `tier` | 构建脚本 `tools/map3d/` 和 `scripts/map3d/` |
| 界面外观 | `political_palette`（62）、`chart_palette`、`ui_table_palette`、`ui_bookmarks`、`ui_fonts`、`resource_icons`（104）、`manor_card_sections`、`goods_palette`、`goods_art`、`*_art.csv`、`talk_poses`（7）、`talk_pose_bands`、`talk_pose_traits` | `key` / `pose` / `trait_code` | `UiPalette`、`MapPalette`、`TalkPose`、各面板 |
| 地图包注册 | `maps.csv`（1） | `map_id` | `DataRepository.default_pack_id()`、`tools/packs.py` |

`map3d_animation.csv` 决定 3D 地图上的小人在每种情境下播哪个动作：每行是一个情境（`Map3DSituations` 里列出的代码，如 `marching`、`stance_hold`、`volley_loose`）、适用的兵种（`all` 或 `army_art` 的一个 piece）、动作（片段名，或 `army_art` duel 列里的一类片段，如 `HIT`、`DEATH`）、优先级（同时成立时高者胜）和混合时间。代码只算出情境，`Map3DAnimator.pick` 查表；`test_map3d_animation_table.gd` 检查表和解析器、模型两边对得上。

`data/battle/tactics.csv` 是八个战术（兵种、进攻或坚守、攻防千分比、骑兵要不要对方侧面无人），`tactic_matchups.csv` 是一个战术的攻击对另一个战术值多少；读它们的是 `BattleTactics`。`data/screens/map3d/tactic_places.csv` 是每个战术里十二个兵各站在哪、朝向哪：地图（`Map3DBlock`）和按钮上的小图（`TacticPicture`）读同一张表。

`talk_poses.csv` 是会谈纸笺旁那个人的七种姿态（`TalkPose`，#760）：每种姿态的退路（`falls_back_to`，缺图时退到哪一种，最终都退到 `listening`）和它让人物挪动的几个像素（鞠躬下沉、倾身向前）。`talk_pose_bands.csv` 按这一拍里内核实际施加的好感变化分档选姿态（第一条成立的行胜出，没有成立的行就是 `listening`）；`talk_pose_traits.csv` 让特质改换姿态（暴躁的人在别人不悦时发怒）。事件和章节选项表的 `pose` 列是作者为这一选项写定的呈报人姿态，空着就按好感变化选；内核原样带回（`EventSystem.apply_choice` 的 `pose`）。什么时候写，见 `game_story/RANDOM_EVENTS.md` 的 "Event anatomy"。姿态从状态推出，从不存档。

`data/` holds design values and the labels of data rows. Player text looked up by key (screen words, refusals, the words of events and reasons) is not here: it is in `locale/<lang>.po`, by the rule in `docs/design/I18N.md`.

### 2.2 定义层：地图包 `data/maps/<id>/`（以 `beria` 为例）

由 `tools/map_import/import_azgaar.gd` 从 Azgaar JSON 生成（庄园表由 `tools/bake_manors.gd` 生成；四张手工维护的绑定表除外），坐标就是 JSON 自己的像素坐标（beria 是 2560×929，1 像素约 1 公里）。

```mermaid
erDiagram
  KINGDOMS ||--o{ PROVINCES : "kingdom_code"
  PROVINCES ||--o{ BURGS : "province_code"
  PROVINCES ||--o{ MANORS : "province_code"
  CELLS ||--|| MANORS : "cell_id"
  CELLS }o--o{ VERTICES : "vertex_ids"
  BURGS ||--o| MANORS : "burg_code（有城镇的庄园）"
  BURGS ||--o{ PRODUCTION : "burg_code"
  MARKETS ||--o{ MARKET_GOODS : "market_id"
  BURGS ||--o{ DEALS : "seller / buyer"
  KINGDOMS ||--o{ REGIMENTS : "kingdom_code"
  PROVINCES ||--o{ PROVINCE_BORDERS : "province_code"
  REALM_BINDINGS }o--|| KINGDOMS : "slot → kingdom_code"
  HOUSE_BINDINGS }o--o{ PROVINCES : "family → province_codes"
```

| 域 | 表（行数） | 说明 |
| --- | --- | --- |
| 根目录（手工） | `map_info`（5）、`realm_bindings`（8）、`house_bindings`（7）、`landless_realms`（1）、`command_bindings`（1）、`realm_name_styles`（8，各国地名的风格）、`place_names`（4,710，由 `tools/map_import/name_places.py` 按风格生成的地名）、`place_name_overrides`（手写的名字，最后生效）、可选 `arms_bindings` | 开局没有土地、导出里也没有的王国写在 `landless_realms`（叛军 `rebel_realm`）；把故事里的 `{player_realm}` 等槽位绑到具体王国；把宫廷家族绑到省份；`command_bindings` 说故事里的一片军区（`western`）是哪几个省。**导入器从不写它们** |
| `geography/` | `cells`（4,833）、`vertices`（9,892）、`biomes`（13）、`coasts`、`rivers`（180）、`routes`（557）、`markers` | 地形本身。格子就是地面，没有渲染图 |
| `political/` | `kingdoms`（7）、`provinces`（203）、`burgs`（684）、`manors`（3,500）、`borders`、`province_borders`（212）、`diplomacy` | 开局的政治格局。**开局**归属，之后的变化在状态层 |
| `economy/` | `provinces`（人口）、`burgs`、`goods`（71）、`production`（5,061）、`markets`（27）、`market_goods`（1,917）、`deals`（10,815）、`kingdoms` | 人口、城镇产出、市场、贸易流 |
| `military/` | `kingdoms`、`regiments`（82）、`unit_types`、`raid_hosts`（3，手工维护） | 开局兵力；`raid_hosts` 是入侵的两波大军（`camp_day`：各团离开驻地、到集结地扎营的那天；`appear_day`、`role`，以及 `stays_if_flag`：出发那天若该故事旗已立，这支大军永远留在集结地，`ForeignCourts.keeps_home`） |
| `society/` | `cultures`、`religions`、`zones` | 文化、宗教、区域 |

配套的数据位图在 `assets/maps/<id>/`：`world_province_index.png`、`world_cell_index.png`（点击命中测试，导入器生成）以及 `world_relief.png`、`world_biome_weights_*.png`、`world_sea_distance.png`（烘焙生成）。它们是**数据**，必须无损导入，测试会拦。

### 2.3 状态层：`GameState`

核心原则是 **overlay**：只存"和地图包不一样"的部分，并且每类变化配一本日志。

下表"存档形状"一列是 `to_dict` 写出的形状，不是内存里必须用的结构。内存里可以用类型化的类、索引或别的结构（`Character` 已经是类），只要 `to_dict` / `from_dict` 能逐位往返。热路径上的数据尤其不该为了贴近存档而留在嵌套字典里。

| 字段 | 存档形状 | 含义 | 写入者 | 存档 |
| --- | --- | --- | --- | --- |
| `tick` / `day` | int | 月份（1 月 = 30 天）/ 月内第几天 | `TickEngine` | 是 |
| `rng` | `Rng` | 唯一的种子化随机流 | 内核 | 是 |
| `metrics` | metric → float | 王室三池（`treasury` / `strategic` / `grain`=民用）、领主三池（`lord_gold` / `lord_strategic` / `lord_civil`）、税率、关税、正统、动乱、军队素质、教会、民心等。全部键由 `default_metrics` 一处定义 | `TickEngine._apply`（每笔带理由）、`ActionSystem`；六个池只经 `Purses` | 是 |
| `purse_month` | 池 → {`lines`: [{`metric`, `delta`, `reason`}], `ordered`: 同形，只在有值时写入} | 六个池自本月初以来的进出，每个原因一行；`ordered` 是国王自己的命令和答复所动的。月末交给 `TickReport.purses` 并清空；旧存档没有此键，第一个月不全 | `Purses` | 是 |
| `characters` / `council` | id → `Character` / seat → id | 人物：属性、技能、意识形态、特质、好感 + `opinion_log`、`attribute_log`、`flags` | `CharacterFactory`、`OpinionDrift`、动作 | 是 |
| `relationships`、`knowledge`、`source_trust`、`claims`、`agent_memory` | 数组 / 字典 | 人际关系、谁知道什么事实、对消息来源的信任、待核实的说法、每个人记得听过什么 | `RelationshipGraph`、`KnowledgeBase`、`ClaimLedger`、`AgentMemory` | 是 |
| `province_owner` + `territory_log` | province → kingdom（只存易主的） | 领土变化，经 `MapOwnership.set_owner`（必须带理由） | 征服、事件 | 是 |
| `world` + `world_log` | path → value（只存变过的） | 世界账本：LLM 和事件能改的字段，受 `world_schema.csv` 限幅 | `WorldLedger.apply` | 是 |
| `manor_owner`、`manor_province`、`manor_buildings`、`manor_works`、`manor_focus` + `manor_log` | cell id（字符串）→ … | 庄园易主、跨境并入、已建建筑、在建工程、选定产业 | `MapManors`、庄园命令 | 是 |
| `province_road` | province → 建成的 tick（只存有路的省） | 国王出钱修的路：王室在该省的庄园多交税；省易主时路留在原省。旧存档没有此键，读作空 | `ProvinceRoads.build` | 是 |
| `houses` | family → {`purse`, `unpaid`, `memory`, `enemy_days`, `log`, 召集后的 `summons: {sent_day, regiments, answer, answered_day, shield_gold, countered, sent_early}`}（整金；`log` 条目 `{tick, kind, delta, reason}`，kind 为 `memory`、`dues`、`pay`（付给自家兵员的军饷）、`loan`、`aid`、`plot`（外国暗中付给它的金币，无人知晓）或 `plot_found`（已被间谍总管查出）；`summons` 在第一次召集之前不写入；`answer` 在信使未到时为空；`sent_early` 在本次召集的提前遣返 +5 记过之后为真） | 本国除王室外每个家族的钱袋、欠缴、对王室的记忆（规则见 `ECONOMY_SYSTEM.md` §4），以及最近一次召集与回答（§5.3，`HouseSummons`）。王室家族没有记录。LLM 不能改。旧存档缺此字段时由 `HouseContract.ensure` 补种 | `HouseContract`、`HouseSummons`（`HouseBook`） | 是 |
| `aids_asked` | 字符串数组：本朝已向各家族征收过援助的惯例事由（`knight`、`ransom`、`marriage`，各一次；`other` 记在 `aids_outside`） | 防止惯例援助重复征收（规则见 `ECONOMY_SYSTEM.md` §6.2）。LLM 不能改。旧存档缺此字段时为空 | `HouseContract.ask_aid` | 是 |
| `aids_outside` | 整数数组，由早到晚：王室征收惯例外援助（`other`）的月份（tick） | 一年只能征一次，三年内再征则各家族记仇加倍（`HouseContract.aid_refusal`、`aid_price`） | `HouseContract.ask_aid` | 是 |
| `factions` | faction_id → {`leader`（谁领头：该派系的行写明的人，否则是发起它的人；较早的存档缺此键时为空，由行决定）, `stage`, `stage_tick`, `told`, `heard`: {stage，或结局的 branch_id → tick}, `over_tick`, `members`: {character_id → {`commitment` 0..100, `hidden`, `joined_tick`}}, `left`: [character_id]（按剧情离开、不再被吸收的人；较早的存档缺此键时为空）, `log`: [{`tick`, `kind`, `who`, `delta`, `reason`, `hidden`}]}（`hidden` 只在这一行说的是国王看不见的成员时才有，为 true）（`over_tick` 未发生时为 −1） | 宫廷派系：成员、决心、势力与阶段（规则见 `COUNCIL_SYSTEM.md` "Factions"）。LLM 不能改。旧存档缺此字段时为空，已答过 C0-20 的存档没有派系 | `FactionSystem` | 是 |
| `revolt` | 一条记录；没有过叛乱时存档里没有这个键 | 起兵的派系（`Revolt`）：`faction`、叛军的王国 `realm`、起兵那天 `day`、起兵的家族 `houses`、集结的城 `seat`（第一个家族的主城）、军队 `host`；结束后另有 `ended_day`、`verdict`（`won` / `lost` / `terms`）、`reason`（消息）。叛军的土地和团不在这里：看 `province_owner` 和 `foes` | `Revolts` |
| `arcs` | arc_id → {`months_held`: {outcome → 连续成立的月数}, `outcome`, `tick`, `reason`, `told`, `stage`, `moves`: [{`tick`, `event_id`, `choice_id`, `stage`, `reason`}]}（各键只在有值时写入；`outcome` 一经写入不再改变，`tick` 是写入的月份，`reason` 是一条消息，`told` 是它的收场场景（`arc_beats.csv`）送上议会的月份；`stage` 是国王所知的阶段，未开场时不写；`moves` 从旧到新，记国王的哪个回答推动了它，或没有回答时为什么换了阶段） | 本章三条故事线各自走到哪里、因何而动、如何收场（规则见 `PROLOGUE_ACTS.md` §1a、§5.2，条件在 `chapter_arcs.csv`、`arc_stages.csv`、`arc_moves.csv`）。国王没有被告知的事不写入。场景里发生过的事仍是 `event_state` 的标记，这里不重复保存；本章是否结束由 `ChapterArcs.over` 现算，不保存；章终一幕（`arc_beats.csv` 的 `all` 行）是否已经开场，从 `event_state` 的 `once` 和 `scheduled` 读出，也不另存。LLM 不能改。旧存档缺此字段时三条线都未收场，下一个月末按标记补上；缺 `stage` 时阶段同样补上，此前的 `moves` 不补 | `ChapterArcs` | 是 |
| `realms` | kingdom → {`standing`, `band`, `host_day`, `gifts`, `tribute`, `tribute_row`, `log`}（`tribute` 为 `{gold, months_left}`，没有时不写入；`tribute_row` 为 `{paid, last_tick}`：连续足额纳贡的月数与最后一次的 tick，纳贡期满后仍保留，直到某月未足额缴纳；`standing` −100..100；`band` 是 `standing_bands.csv` 的一档，或条约关系（Ally、Vassal、Suzerain），条约不随名望变；`host_day` 为该国大军最近越境的绝对日，没有为 −1；`log` 条目 `{tick, delta, reason}`） | 本国以外每个王国对王室的名望与所显示的态度（规则见 `ECONOMY_SYSTEM.md` §7）。本国没有记录。LLM 不能改。旧存档缺此字段时由 `ForeignCourts.ensure` 按地图包的态度补种 | `ForeignCourts`（`ForeignRealm`） | 是 |
| `loans` + `loan_next_id` | 按 id 排列的数组：{`to`（贷方：家族名、`guilds` 或外国王国代码）, `from_tick`, `due_tick`, `status`（`open`，违约后为 `broken`）, `id`, `sum`, `repay`, `security`（`{kind: "manor", cell}` 或 `{kind: "tariff", burg}`；代码 `tariff` 指城镇的岁入，即其整月税收，含关税）, `warned`, `left`}（整金；`left` 为违约后城镇岁入仍要偿还的余额）；`loan_next_id` 是下一笔贷款的 id | 王室未还清的借款（规则见 `ECONOMY_SYSTEM.md` §6.1）。LLM 不能改。旧存档缺此字段时为空：王室不欠债；旧存档的 `lender` 与 `defaulted` 读作 `to` 与 `status` | `CrownLoans` | 是 |
| `idle_buildings` | cell → [building] | 本月缺原料停工的建筑，每月整体重写 | `IndustrySystem.settle_month` | 是 |
| `workshop_rate`、`closed_routes` | — | 军工坊开工率、被关闭的贸易路线 | 命令 | 是 |
| `factor_stock` | pool（`strategic`、`civil`）→ 整金 | 王室卖给经纪、他尚未转手的货值；他的出价随之下降（规则见 `GAME_RULES.md` "Economy"）。没有存货的一类不写入。LLM 不能改。旧存档缺此字段时为空：出价是全价 | `GoodsFactor`（`GOODS_SELL` 增加，每月末减少） | 是 |
| `governors`、`skims`、`caught`、`records` | — | 谁管哪条流、贪了多少（真相）、被审计抓到的记录、永久档案 | `Governance`、`LEDGER_AUDIT` | 是 |
| `regiments` | code → {位置（整米）、目的地、命令、士气、伤员、补给（整单位）、`carry_days`（携带天数命令）、训练；`house`（所属家族，王室的为 `MapManors.crown`）、`free_days`（本年剩余免费服役天数）、受召期间的 `service: {from_day, warned}`（元帅写过它免费日将尽的信之后 `warned` 为真）、回乡行军中的 `going_home`、回乡路被敌军截断时的 `cut_off`（截断那天，到家、国王的命令送到或归王室时清掉）、王室招募的 `crown_raised`；`ArmyPay` 的 `pay_days: {crown_home, crown_field, house_home, house_field}`（本月按日计、月末清掉）、王室欠饷 `owed`（整金）与连续欠饷月数 `owed_months`；无人进攻而结束的战斗放走的撤退部队带 `let_go`（它离开的那一方的部队，分开或行军结束时清掉；敌军 `foes` 的记录同样；溃逃、撤离或因平局退走的部队另带 `let_go_until`，那一天之前不进入任何战斗，过后与 `let_go` 一起清掉）；骑兵冲锋过后带 `charge: {ready_day}`，到那一天才能再冲锋；奉命进攻的部队带 `follow_foe`（所追敌军的代码，`ArmyAttack`；追上、失去踪迹、敌军覆灭或归营、或接到别的命令时清掉）；`arrival_told: {order_id, before, x_m, y_m}` 是上一次报过的抵达（哪道命令、被谁挡住、在哪里），同样的抵达不再报} | 玩家的部队；归属规则见 `ECONOMY_SYSTEM.md` §5.1、§5.4 | `ArmySystem`、信使送达的命令、`ArmyPay`（军饷天数与欠饷）、`HouseLevies`（归属与服役；旧存档缺 `house` 时由 `HouseLevies.ensure` 补上，在外或有行军命令的家族部队当天算作受召） | 是 |
| `battles` | 数组，每场战斗一条 {`id`、双方 `att` / `def`（各一方：`units`，以及有值才写的 `order`（`{kind, reason}`，王令另带 `order_id`、`day`）、`commander`、`nominee`、`nominee_seq`、`formation`、`inspire_cooldown`、`inspire_until`、`brought`（带来过的部队，胜负按它数））、`cells`（部队 → {`line` 0 前排 / 1 后排, `file` −1/0/1}）、`cells_version`（1）、`formed_day`（部队 → 站进格子的日子）、`joined_day`（两军阵线合拢的日子）、`tactics`（部队 → `tactics.csv` 的一个战术，选定后不再改；炮兵没有）、`hint`（`{by, unit, tactic, sure}`：王室指挥官对敌方一支部队战术的猜测，每场只抽一次）、`broken`（部队 → 溃散的日子）与回合…；有部队撤退、又无人进攻（或进攻方够不着也无法再靠近）的那天起记 `quiet_since`（日），过 `battle_quiet_end_days` 天战斗结束} | 进行中的战斗（规则见 `GAME_RULES.md` 的 Battles；`data/battle/balance.csv` 的 `battle_cell_m`、`battle_break_morale`、`battle_max_rounds`、`battle_quiet_end_days`） | `BattleSystem` | 是 |
| `king_state.battle_untold` | battle id → 事件数组（按天；国王不在场的日子带 `unseen`） | 一场战斗自上一封战报以来发生、还没有写进信里的事；写进下一封信或战斗消失后清除 | `BattleLetters.route` | 是 |
| `forage_stripped`、`grievance`、`conduct_marks` | 省 → ‰ / 王国 → 点数 / 键 → 月份 | 被就地征粮刮薄的省、劫掠积下的怨恨（目前只显示）、每月一次的标记；部队另有 `forage`、`forage_days`、`deserted`、`desert_rem` | `ArmyConduct` | 是 |
| `town_stock` | burg → `TownStock`（crown、lord、house，整补给单位） | 各己方城镇自己的战略物资库存；`metrics.strategic` / `lord_strategic` 是 crown / lord 两项之和折成的金 | `TownStores`（月末存入、`reconcile`）、`SupplyLines`（每日扣减） | 是 |
| `town_walls` | burg → `TownWall`（`begun`、`days`，有值才写 `done`、`built`） | 只有王室花钱筑墙的城镇：何时下令、要多少天、已干多少天、哪天建成（没建成为 0）；其余城镇的城防由地图包决定。城镇易手后这一条仍在。旧存档缺此字段时为空表 | `TownWalls`（`TOWN_WALL` 命令、每天的工程） | 是 |
| `supply_lines` | regiment code → {town, rate, state, 月计数…} | 每支部队至多一条补给线（ordered / riding / flowing / cut） | `SupplyLines`、补给命令送达 | 是 |
| `couriers` / `next_courier_id` | `Courier` 的数组 | 路上的信使（编号越大命令越新） | `CourierSystem`、`CourierArrivals` | 是 |
| `missives` / `next_missive_id` | `Missive` 的数组（见 `KERNEL_INTERNALS.md` §4） | 收到的信：回执、月报、密探报告、审计；一封信可带 `actions`（它提供的命令 `{action_code, params, label}`，屏幕按当时的状态校验后画成按钮）；元帅的信（补给、逃亡、劫掠）带 `about`（`<事件>@<城镇、省或军团>`），补给信的命令按读信时的状态现算；还没核对的约定那一页带 `bond`（`{branches, due_tick}`），内容按当时的状态读出（`MissiveBoard.facts_of`） | `MissiveLog`、`ArmyLetters` | 是 |
| `debate` | 一条记录或 `{}` | 两位大臣正在争的事（`CouncilDebate`）：赞成者、反对者、命令及其名称、分歧的轴、从哪天起；国王裁决或满一个月后清空 | `CouncilDebates` | 是 |
| `inquiry` | 一条记录或 `{}` | 密探总管正在查的那个人（`Inquiry`）：`who`、来信的日子 `due_day`；写信那天才掷骰，信写完即清空。旧存档没有此键，读作没有在查 | `Inquiries` | 是 |
| `month_report` | 一条记录或 `{}`（`TickReport`） | 上一个结算月的月报：六个池的进出、各项变化、议会要说的事和提议（`concerns`、`suggestions`）、兑现或食言的承诺、当月开出的事件。月末整体替换；读档后议会照旧。旧存档没有此键，下个月末之前没有月报 | `Kernel`（月末） | 是 |
| `council_phase_kept` | 字符串 | 国王要议会一直停在哪个阶段（`council_phases.csv` 的 `phase`，如 `guided`）；空串表示随月份走。旧存档没有此键，读作空串；表里没有的代码也当空串 | `keep_council_phase` | 是 |
| `heard_ids` / `heard_all` | 人物 id 数组 / bool | 本月哪些大臣的事已经听过，或整个议会已经开过；月末清空 | `mark_matters_heard` | 是 |
| `wealth_tiers` | province → 0/1/2 | 各省贫富三档，每月结算后定格 | `Intel.settle_wealth_tiers` | 是 |
| `event_state`、`pending_event`、`cooldowns`、`promises`、`recent_outcomes` | — | 事件调度、冷却、承诺（`promises`：[{`to`, `from_tick`, `due_tick`, `status`（`open`、`kept` 或 `broken`）, `order`}]，前四个键与 `loans` 相同；旧存档的 `character_id`、`made_tick`、`tick_due`、`promise_code` 照读）。`event_state` 是 `EventState`（见 `KERNEL_INTERNALS.md` §4）；它的 `reckoning`（`EventState.Reckoning`：`tick` 与四个 `figures`）是盟约清算那个月月初的数字，结局按它判；旧存档没有这个键，按当天的数字判 | `EventSystem`、`ActionSystem` | 是 |

### 2.4 存档

`SaveLoad.save_game` 把 `GameState.to_dict()` 整个写成**一个 JSON 文件**（不变量 7），`SAVE_VERSION` 写在 `game_state.gd`（见 `KERNEL_INTERNALS.md` §3.2）。所有浮点数经 `_encode_values` 编码成 `"f" + 16 位十六进制`（float64 的原始位），保证读回来逐位相同、确定性不依赖 JSON 的浮点精度。部队位置用整数米，也是同一个理由。旧存档缺字段时，`from_dict` 回落到默认值（例如 `day` 读成 1，`wealth_tiers` 由 `Intel.ensure_wealth_tiers` 补算）。不变量 7 只规定这个落盘格式，不规定内存表示（见 §2.3）。

---

## 3. 数据血缘

### 3.1 构建期：原料怎么变成游戏能读的定义

```mermaid
flowchart TD
  AZ["Azgaar *Full*.json"] -->|tools/map_import/import_azgaar.gd| PT["地图包 CSV<br/>data/maps/{id}/"]
  AZ -->|import_azgaar.gd| IDX["world_province_index.png<br/>world_state_index / biome_index .png"]
  PT --> BK["烘焙：bake_relief.gd（最后跑）<br/>bake_biome_weights / sea_distance / manors"]
  BK --> WP["world_relief / biome_weights / sea_distance / cell_index .png<br/>political/manors.csv"]
  WP & PT & M3["data/map3d_*.csv"] -->|"tools/map3d/build_pack.sh<br/>export_manor_land → bake_world.py → bake_trees.py → build_world.gd → bake_layers.gd"| W["assets/3D/terrain/{id}/<br/>Terrain3D + 房屋 + 树 + 河/路/桥网格 + manifest.json"]
  LIB["art_prompt_library.md"] -->|generate.py --build-csv| PR["prompts.csv"]
  PR & STY["STYLE_CORE*.txt + canvas.json"] -->|generate.py / 美术锁定工作流| OUT["assets/imagegen/out/ 原图"]
  OUT -->|install_map_art.py| A2["assets/2D/..."]
  A2 --> TAB["resource_icons.csv 等表的 texture 列"]
  REF["参考图"] --> TR["Tripo"] -->|"Blender + cc_art_check 插件"| A3["assets/3D/buildings、units"]
  A3 --> MH["map3d_houses.csv / army_art.csv 的尺寸、步幅"]
  MH --> W
```

要点：

- 改了参与烘焙的表（`map3d_bake.csv`、`map3d_fields.csv`、`map3d_houses.csv`），要重跑 `build_pack.sh`。
- **地面上的田地图案是构建期按庄园的开局默认产业烘焙的**（`export_manor_land.gd` 写出 `ManorFocus.default_focus`）。玩家后来改产业，经济会变，地面不会变。

### 3.2 运行期：一天和一个月

时钟由 `GameRoot._process` 驱动，经 the kernel's `advance_day` command；第 30 天结束就是月结算。

**每一天**（`TickEngine.advance_day`），按这个顺序：

1. `ManorBuildings.advance_works`：工程推进，完工的进 `manor_buildings`。
2. `ArmyMarch.march_day`：部队行军，到达目的地自动驻防。
3. `CourierArrivals.ride_day`：信使在部队行军之后走，当天送到的命令从次日起执行。
4. `SupplyLines.day_step`：城镇给驻扎的部队补满携带量；补给线的状态、截断、送达与运费。
5. `ArmyStores.eat_day`：部队吃掉一天的补给；`hunger_day`：存粮不足 5 天则每天掉士气；`SupplyLines.warn_day`：低粮、断粮、城镇库存告急的警告。
6. `RealmEconomy.step_day`：把本月的经济计算分摊到当天的省份桶里；`HouseMen.step_day`：数各家族的省份被敌军占据而无王军的天数；`ArmyPay.step_day`：每支活着的部队和舰队记一天军饷，按谁付、在家还是在外（舰队在海上算在外）（`ECONOMY_SYSTEM.md` §5.5）。当天的补给消息合成**一封**快报（`MissiveWriter.supply_dispatch`）。

**月末**（`TickEngine.advance`），先结算刚结束的月，再翻月：

```mermaid
flowchart TD
  A["_settle_economy<br/>庄园账目 → 两个钱袋、各家族钱袋<br/>俸禄、宫廷口粮、秋收、建筑收益"] --> B["IndustrySystem.settle_month<br/>加工建筑买原料，买不起就停工"]
  B --> C["WorkshopSystem.settle_month<br/>领主民用物资 → 战略物资"]
  C --> D["MarketSystem.settle_month<br/>贸易关税进国库"]
  D --> E["Intel.settle_wealth_tiers<br/>定格各省贫富档"]
  E --> F["TownStores.reconcile + MissiveLog：管家月报、欠缴信"]
  F --> G["ArmySystem.settle_month<br/>ArmyPay.settle_month 按天数发饷，每个付款方每月只取整一次：王室先付自己的（含舰队），再付免费天数已满的家族部队，不够的记欠饷；家族从钱袋付<br/>伤员归队、士气向存粮天数决定的目标漂移、训练"]
  G --> F2["HouseLevies.settle_owners<br/>发饷之后：非王室固定的部队归其征召省份当前的控制者（王室或本国家族）"]
  F2 --> H["SupplyLines.settle_month<br/>元帅月报、克扣入账、月计数清零"]
  H --> I["tick += 1，day = 1<br/>新月第一天：工程、信使、行军、吃饭"]
  I --> J["_drift：正统等指标回归<br/>RelationshipGraph.drift<br/>ClaimLedger.resolve_due<br/>过期承诺 → 好感 -、记仇"]
  J --> K["ConcernScanner.scan → 大臣建议<br/>EventSystem.roll → 本月事件"]
  K --> R["TickReport 月报"]
```

顺序本身就是规则：例如关税放在工坊之后，是为了"本月收入全部入账之后才开始花"；士气的月度漂移读的是当月最后一天吃完后的存粮天数；每日的补给消耗与饥饿惩罚在 `advance_day` 里发生。

### 3.3 一个庄园的一个月：经济血缘

经济的唯一取整点是 `ManorEconomy.line_of`（一个庄园一个月的账）。往上全是整数加法。

```mermaid
flowchart LR
  subgraph IN["输入"]
    P1["provinces.csv 人口<br/>（可被 world 账本改写）"] -->|"MapManors.people_table<br/>按面积 × 地价分配，最大余数法"| PPL["庄园人口（整数）"]
    CELL["cells.csv 地形、biome"] -->|"manor_focus.csv default_on"| FOC["产业（或 state.manor_focus）"]
    PROD["production.csv（城镇产出）"]
    GE["goods_economy.csv 价格、增长"]
    BLD["state.manor_buildings + manor_buildings.csv 加成"]
    RATE["state.metrics.tax_rate / tariff_rate"]
    BAL["balance.csv manor_tax_per_1000、tax_rate_base、yield_per_1000…"]
  end
  PPL & FOC & PROD & GE & BLD & RATE & BAL --> LINE["ManorEconomy.line_of<br/>{people, tax, tariff, strategic, civil, units, fed}<br/>★ 唯一取整"]
  LINE --> PROV["RealmEconomy 省份合计<br/>（缓存，键 = province_key）"]
  PROV --> PURSE["RealmEconomy.purses<br/>税按庄园持有家族：王室家族 → 领主钱袋（全额）<br/>其他家族 → 家族钱袋，再向王室缴贡（200‰，减去扣留）<br/>物资按省份控制：受控省份 → 领主，其他省份的 200‰ → 王室"]
  PURSE --> HOUSES["state.houses：purse / unpaid"]
  PURSE --> MET["metrics：lord_* / treasury / strategic / grain"]
  MET --> DOWN["城镇库存 → 补给线 → 存粮天数 → 士气 → 战备<br/>建筑、买地、命令费用"]
  MET --> UI2["顶栏钱袋、庄园卡、LEDGER 星图"]
```

税的公式（`manor_economy.gd` 的注释）：

```text
tax = round(people / 1000 × manor_tax_per_1000 × tax_rate / tax_rate_base × (1 + Σ tax_bonus))
```

省份缓存的键（`RealmEconomy.province_key`）由月份、税率、关税、该省城乡人口，以及省内每个庄园的易主 / 建筑 / 产业 / 停工状态拼成。**任何一项变了，只有这个省重算**，其他省直接读缓存。

### 3.4 命令血缘：玩家的一句话怎么变成状态

```mermaid
flowchart LR
  T["玩家打字或点按钮"] --> L{"打字？"}
  L -- 是 --> M["一次模型调用<br/>返回 {narrative, impacts}"]
  L -- 点建议 --> AR
  M -->|"校验：只认 action_code<br/>world 改动限 world_schema 的 path 和 llm_cap"| AR["ActionRequest"]
  AR --> V["ActionSystem.validate"]
  V -->|通过| X["ActionSystem.execute<br/>效果 + order_costs.csv 成本"]
  V -->|拒绝| REJ["写进拒绝列表"]
  M --> WL["WorldLedger.apply<br/>限幅、只限玩家的王国、带理由"]
  X & WL --> ST["GameState + 各本日志"]
  ST --> OUT2["屏幕：先印叙述，再印实际生效的账目行"]
```

`OrderPipeline.apply_order` 是这条链的唯一入口。因为界面最后印的是"实际生效的账目"，模型叙述里夸大的部分一眼就能看出来（不变量 8）。

### 3.5 认知血缘：真相和"你以为的真相"

状态层存的是**真相**。玩家看到的是经过 `Intel` 过滤后的**认知**：

- 自己控制的省份和自己的部队：精确数字（`full`）；
- 王国内其他省份：只有文字档（"数千人"、富 / 中 / 穷，`general`）；
- 国外：只有归属、外交态度、贫富（`basic`）；
- 某地最新的一份密探报告会覆盖文字档，显示估计区间并注明来源和日期；
- DEV MODE 直接看真相。

LEDGER 星图（`Ledger.galaxy`）同样只画认知：官员报给你的数字、审计查出来的数字，两者不一致时画成两股线。

---

## 4. 变更影响示例

每个例子按"改了什么 → 怎么传导 → 最后看到什么 → 要不要额外操作"来写。

### 例 1：把税率从 5 调到 6（运行时状态）

- **改了什么**：`metrics.tax_rate` 5 → 6（命令 `LAW_SET` 颁布法律 `tax_rate`；`metrics.tax_rate` 是颁布值的镜像，颁布即更新，各省的在行值随信使到达而更新）。
- **怎么传导**：
  - `tax_rate` 是每个省缓存键的一部分，所以**全部省份**的缓存失效，按天分摊重算。
  - 每个庄园的税 × 6/5。一个 1,500 人、无建筑的庄园：1.5 × 2 × 5/5 = 3 金 → 1.5 × 2 × 6/5 = 3.6，取整 4 金。
  - 月末王室家族所持庄园的税全额进 `lord_gold`，其他家族的税进各自的钱袋，其中 200‰（减去扣留）作为贡赋进 `treasury`；`tax_income` 记下进入前后两个王室钱袋的税之和。
- **最后看到**：顶栏两个钱袋的月增量变大；庄园卡的税额变化；LEDGER 上缴税流的卡片数字变化。
- **额外操作**：无。

### 例 2：跨境买下一个庄园（运行时状态，牵动最广）

- **改了什么**：`MANOR_BUY` 买下一个只和本国接壤的外国庄园。状态里写入：`manor_owner`（新主人）、`manor_province`（并入接壤省份中税收最高的那个）、`manor_log`（带理由）。钱从**国库**付。
- **怎么传导**：
  1. `MapManors.province_of` 现在把这个格子算进本国省份。
  2. `RealmBorders.province_loops` 按边的奇偶把格子并进省界，于是**国界、省界缝线、王国色带都重画**。
  3. 原省份和新省份的 `manors_of_province` 都变了，两省的缓存键都变，两省重算。人口按面积 × 地价重新分配，省内人口总和仍然精确。
  4. 如果这让某个家族在该省持有的庄园最多，`MapManors.controller_of` 会翻转，**受控省份集合**随之变化，于是"领主钱袋全额 / 王室抽成 200‰"的划分也变。
  5. 受控省份在 `Intel` 里升为 `full`：这个省的卡片从文字档变成精确数字。
  6. 下个月 `Intel.settle_wealth_tiers` 重算贫富档；LEDGER 里庄园折叠到新的省份星上。
- **最后看到**：地图边界线移动、庄园换颜色、两个钱袋的月收入变化、省卡变得精确。
- **额外操作**：无。领土就是状态（不变量 6），不需要新美术。

### 例 3：玩家把一个庄园的产业从谷物改成铁矿（运行时状态）

- **改了什么**：`MANOR_FOCUS` 写入 `manor_focus[cell] = {focus, since}`。
- **怎么传导**：新产业按 `manor_focus.csv` 的 `transition_ticks` 逐月爬升；产出从民用池转到战略池（`goods_economy.csv` 决定归哪个池）。月末产出按辖区归属存进各城镇的库存（`TownStores.deposit_month`，`town_stock`）；部队只从**玩家指定的补给点**（补给线）或所在的己方城镇取粮，补给线每天按速率从该城镇扣库存。所以战略物资变多只在**补给点所在城镇原本不够供**时起作用：那时部队每天拿到的补给变多 → 存粮天数 → 士气和行军拖累 → 战备（红条）上升 → 行军速度和战斗胜算上升；库存本来就够，多出来的只是存着。民用池变少 → 军工坊可转化的原料变少；民用池见底时宫廷口粮按规则核销。
- **最后看到**：庄园卡产出、地图上该庄园的产出徽章、LEDGER 的物资流。
- **不会变的**：地面的田地图案。它是构建期按开局默认产业烘焙的。

### 例 4：撤换补给线的主管（运行时状态，治理链）

- **改了什么**：`GOVERNOR_SET` 把补给线交给一个行政技能低、品行贪婪的大臣，写入 `governors`；被跳过的人和新主管的好感各记一笔（带理由）。
- **怎么传导**：
  - `Governance.factors` 按新主管的技能（对比 `ledger_governance.csv` 的 `skill_mid`）和好感算出效率上限；
  - `Governance.skim_of` 给贪婪者一个**固定**比例的克扣（不随机），每月记进 `skims[人][flow]`，但上报给你的数字照旧是全额；
  - 实际送达部队的补给变少 → 补给档 → 士气 → 战备依次下降。
- **最后看到**：LEDGER 上主管报的数字看起来正常，部队的黄条却在掉。`LEDGER_AUDIT` 会把真相写成一封审计信（"N（他报的是 M）"），抓到的人记进 `caught` 和永久档案 `records`，LEDGER 上的线分成两股。
- **额外操作**：无。

### 例 5：改 `balance.csv` 的一个数（定义层，纯数值）

- **改了什么**：`army_supply_gold_permille` 100 → 150（补给每月的花费系数）。
- **怎么传导**：一个补给单位的金价 × 1.5 → 战略指标（库存折金）、向房屋买粮的价格、元帅月报里的金额同步变化；补给线的运费按 `supply_cart_milligold_per_unit_km` 另算，不受影响。
- **额外操作**：重启游戏即可，不用重建世界。相关的 GUT 测试如果写死了期望值，要更新。

### 例 6：改房屋表 `data/screens/map3d/map3d_houses.csv`（定义层，3D 外观）

- **改了什么**：把 `cottage_a` 的 `height_m` 改了，或者换了一个新的 GLB。
- **怎么传导**：
  - 测试 `test_map3d_houses_meshes.gd` 断言网格高度和表里一致（±0.6 m）、占地填满、没有超过 1 m 的洞——对不上就失败；
  - 房屋表参与 3D 世界的烘焙，改了要重跑 `build_pack.sh`；
  - 美术插件的 `specs.json` 里存着这张表的副本（面数上限、占地），过期了会按旧规格检查。
- **额外操作**：`tools/map3d/build_pack.sh`；`python3 tools/art_kit/extract_specs.py` 和 `python3 tools/art_kit/build_kit.py`；跑测试。

### 例 7：改 2D 风格文字 `assets/imagegen/STYLE_CORE.txt`（美术定义）

- **改了什么**：风格核心里改了一个词。
- **怎么传导**：只影响**以后**生成的图：`generate.py` 拼提示词时读它；美术锁定工作流里的①框是它的拷贝。已经装进游戏的图不会变。
- **风险**：新旧图风格不一致。人物、事件、庄园、图标四类共用这一份风格，一改全都受影响。
- **额外操作**：`python3 tools/art_kit/build_kit.py` 重建工具包（本地版和 Cloud 版），通知美术换新工作流；手册的「工作流规格」页要同步；必要时重出旧图。

### 例 8：LLM 在对话里把某省农村人口 +3%（世界账本）

- **改了什么**：模型返回一条世界改动 `economy.provinces.<code>.rural_population`。`WorldLedger.apply` 检查：路径在 `world_schema.csv` 里、幅度不超过 `llm_cap`、只限玩家的王国、带理由。通过后写进 `world` 和 `world_log`。
- **怎么传导**：`RealmEconomy` 读人口时经 `_figure` 先看 `world` 覆盖值，所以这个省的缓存键变了 → 庄园人口重新分配 → 税、产出变化 → 钱袋。
- **最后看到**：屏幕在叙述后面印出这条实际生效的账目行；省卡人口变化。
- **额外操作**：无。如果模型想改的路径不在表里，或者超出上限，会被拒绝并列出来。

### 例 9：一个省被征服（运行时状态，领土）

- **改了什么**：`MapOwnership.set_owner`（必须带理由）写入 `province_owner` 和 `territory_log`。
- **怎么传导**：王国轮廓 = 它持有的各省省界合并，所以边界重画、王国名字的位置重算、地面重新着色；`MapEconomy` 按**当前**归属把产出从一个王国的账上挪到另一个；`MarketSystem` 的贸易路线按当前归属重新建立索引；命中测试读省份索引位图再查当前主人，所以点击立刻正确。
- **额外操作**：无。不需要新美术，也不需要重建世界。

### 例 10：Azgaar 重新导出地图、王国改了名（地图包）

- **改了什么**：重新跑 `import_azgaar.gd`。
- **怎么传导**：故事文本只写 `{player_realm}` 这类槽位，`DataRepository.fill_realms()` 在加载时替换成绑定王国的名字。所以只需要更新 `realm_bindings.csv`（必要时 `house_bindings.csv`）。测试的夹具也从地图包推导王国、首都、道路，不写死名字。
- **风险**：存档的状态层按 `province_code` / `cell_id` 记录。如果重新导出后编号变了，旧存档里的易主记录会对到别的格子上。重新导出后旧存档应视为不兼容。
- **额外操作**：按 `tools/map_import/NEW_MAP.md` 的顺序重跑各个烘焙（`bake_relief.gd` 最后跑），再 `build_pack.sh`；跑 `tools/map_import/arms_report.gd` 看纹章够不够用。

### 影响速查表

| 改动 ↓ / 影响 → | 经济 | 军事 | 认知（Intel） | 地图边界 | 3D 外观 | 需要重建世界 | 需要重建美术工具包 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 税率 / 关税 | ✓ | 间接 | | | | | |
| 买卖庄园、并入 | ✓ | 间接 | ✓ | ✓ | 庄园颜色 | | |
| 庄园产业 | ✓ | ✓ | | | 徽章 | | |
| 建筑 | ✓ | 间接 | | | 卡片槽位 | | |
| 主管任免 | ✓ | ✓ | LEDGER | | | | |
| 征服 / 割让 | ✓ | ✓ | ✓ | ✓ | 着色 | | |
| `balance.csv` 数值 | 视键而定 | 视键而定 | | | 视键而定（`map3d_*`） | 少数 `map3d_*` 键 | |
| `map3d_bake` / `fields` / `farm_zones` / `trees` / `houses` | | | | | ✓ | ✓ | 房屋表 ✓ |
| 兵种骨架、GLB | | 外观 | | | ✓ | | ✓ |
| `STYLE_CORE*` / `canvas.json` | | | | | 以后的图 | | ✓ |
| 地图包重新导出 | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | 房屋、兵种不变 |

---

## 5. 改数据时的检查清单

| 你改了 | 还要做 |
| --- | --- |
| `data/*.csv` 的数值或新行 | 重启游戏；`./run_tests.sh`。新加的列要在 `DataRepository` 里读；城镇、省、王国、兵种的列由 `Burg`、`Province`、`Kingdom`、`Arm` 和 `ArmRule` 读，货物、集市存货、城镇产出、地貌、地标、开局灾区、文化、宗教的列由 `GoodKind`、`MarketGood`、`TownOutput`、`Biome`、`MapMarker`、`HazardZone`、`Culture`、`Religion` 读，人物、任命、席位、特质的列由 `AuthoredPerson`、`Commission`、`CouncilSeat` 和 `CharacterTrait` 读，法律的列由 `LawRule` 和 `LawEffect` 读，建筑（连同它吃的货物）、主产、庄园等级的列由 `BuildingRule`、`FocusRule`、`ManorEstate` 读，发展轴的列由 `DevelopmentTier` 和 `TierEffect` 读，货物价值与工坊档位的列由 `GoodWorth`、`WorkshopRate` 读，派系各表的列由 `FactionRule`、`FactionStage`、`FactionLeverage`、`FactionDemand`、`FactionBeat` 读，LEDGER 各表的列由 `LedgerType`、`LedgerLinkType`、`LedgerOrder`、`LedgerLens`、`LedgerCluster`、`LedgerLoop`、`LedgerStaticNode`、`LedgerStaticLink`、`GovernedFlow` 读，开局关系、大臣台词、关切线的列由 `AuthoredTie`、`TemplateLine`、`ConcernRule` 读，开局事实、地点与区域的列由 `AuthoredFact`、`Location`、`Region` 读，对话姿态、外交姿态、召集答复的列由 `PoseRule`、`PoseBand`、`PoseTrait`、`StandingBand`、`SummonsAnswer` 读，事件与章节各表的列由 `StoryEvent`、`EventChoice`、`BranchRule`、`ArcEnding`、`ArcBeat`、`TitleCard` 读，天气、灾害、信使、情报、任务、围城、敌军方略、俘虏与谈判各表的列由 `WeatherKind`、`HazardKind`、`MarkHazard`、`CourierKind`、`IntelFact`、`TaskKind`、`TownWorks`、`MilitiaRule`、`AiDoctrine`、`PrisonerTerm`、`ParleyClause`、`DuelFate` 读，军队与战情室各表的列由 `HeightTier`、`MoraleBand`、`TrainingGrade`、`CarryLoad`、`FightFactor`、`MenuOrder`、`PieceFormation`、`MarkKind`、`StrokeKind`、`WorksGood`、`DrillKind`、`KitPiece`、`FolioSection` 读，战斗各表与来犯各军的列由 `RoundTier`、`StanceRule`、`BattleOrderRule`、`BattleTaskKind`、`TacticRule`、`BlockPlace`、`BattleEventRule`、`BattleChoice`、`FormationRule`、`RaidHost` 读，人物模型各表的列由 `FigureArt`、`ArmGait` 读，3D 地图各表的列由 `SettlementDot`、`HouseApron`、`FireRoom`、`GroundKind`、`SwardLevel`、`HouseKind`、`FigureClip`、`TreeSpecies` 读，庄园、地图包、贸易、世界账本、身份与界面各表的列由 `ManorPlace`、`MapPack`、`TradeDeal`、`WorldField`、`WorldRule`、`SoldierQuality`、`ManorCardSection`、`FactCardSection`、`ResourceName`、`FontRole`、`EntranceStep`、`GraphicsTier` 读（`KERNEL_INTERNALS.md` §2） |
| `GameState` 加字段 | 加进 `to_dict` / `from_dict`（浮点要过 `_encode_values`），给旧存档一个默认值；需要时提高 `SAVE_VERSION` |
| 一种新的状态变化 | 写一本带 `reason` 的日志（`Array[Change.Entry]`，见 `ChangeLog`），或复用现有的（`manor_log`、`territory_log`、`world_log`、`opinion_log`） |
| 参与 `RealmEconomy.province_key` 的东西 | 新的经济输入必须进缓存键，否则缓存不会失效。`economy_check_full` 设为 1 可以每月全量核对缓存 |
| `map3d_*.csv`、地图包位图 | `tools/map3d/build_pack.sh`；改位图烘焙参数时最后跑 `bake_relief.gd` |
| 烘焙几何的脚本（列在 `Map3DLayerBake.FORMAT` 的注释里） | 会改变烘焙顶点时提高 `FORMAT`、重跑 `bake_layers.gd` |
| `STYLE_CORE*`、`NEGATIVE*`、`canvas.json`、`generate.py` 预设 | `python3 tools/art_kit/build_kit.py`，同步手册的「工作流规格」页 |
| `data/screens/map3d/map3d_houses.csv`、兵种 GLB 的骨架 | `python3 tools/art_kit/extract_specs.py`，再 `build_kit.py` |
| 地图包 | 按 `tools/map_import/NEW_MAP.md` 的顺序；只改 `realm_bindings.csv` 就能换名字；旧存档视为不兼容 |
| `data/words/words.csv` 列出的作者文字（如 `templates.csv` 的 `text`） | `python3 tools/words/data_words.py`：把这些格子写进 `locale/en.po`（其他语言在各自 `.po` 里翻译，I18N.md §4「Data」）；`test_words` 检查两边一致 |
| 让 LLM 能改一个新字段 | 在 `world_schema.csv` 加一行（类型、范围、`llm_cap`），不要在代码里开口子 |

---

## 6. 代码位置

内核各子系统的文件和职责见 [`KERNEL_INTERNALS.md`](../architecture/KERNEL_INTERNALS.md) §7；军事人员账本（cohort、roster、事务）见同一文档 §4–§5。构建管线：`tools/map_import/import_azgaar.gd`、`tools/bake_*.gd`、`tools/map3d/build_pack.sh`、`assets/imagegen/generate.py`、`assets/imagegen/install_map_art.py`、`tools/art_kit/`。
