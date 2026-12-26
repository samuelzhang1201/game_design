# Chinese glossary

The Chinese word for each term of the game. It serves `locale/zh.po` and the prose under
`game_story/zh/`, so that a term reads the same on a card, in a letter and in a story scene.
A new line takes its terms from here; a term that is missing is added here in the same
change; a changed term is changed here and in every line that uses it. The key rules,
placeholders and checks are in `docs/design/I18N.md`.

## Voice

- Restrained and of the period: a court of about 1450, told in plain modern Chinese. No
  office or software words (审计, 行政, 满意度, 代理商, 数据, 系统) where a character speaks or
  a player reads about the realm, and no imperial Chinese ones (玉玺, 朕, 行省).
- Say what the line says on its screen, not each English word. A button is a verb phrase
  (召集其兵员), a card's label is a noun (家财), a reason is a short clause (其兵员被拖欠军饷).
- Avoid piled-up 的 and needless 被. The king is 你 to the narrator and 陛下 to a minister.
- **Names stay in Latin letters**: people, houses, towns, provinces, realms, cultures and
  regiments (I18N.md §11, question 3). In prose a space stands between a name and Chinese
  text (Malvern 勋爵); around a placeholder there is none (`{house}家族`).
- **A title in a person's name is Chinese** and follows the name (Edgar Harrow 勋爵), except
  使节, 行会会长, 赤足者 and 战争首领, which stand before it (使节 Petra Kolev). "of" turns
  round: Harrow 的 Brandt 爵士, {raider_realm}的战争首领 Osric. The names of the court and
  the roster are worded one by one (`data.role.*`, `data.councillor.*`).
- **Figures.** `{gold} 金`, never 金币; a space around the figure; `{n} 个月`, `{n} 天`,
  `{n} 个军团`. A date is 第 {year} 年{Season}第 {day} 日.
- **Punctuation** is full width (，。：；（）), the pause in a list is 、, a quotation is “”.
  A dash is — with spaces in a label and —— without them in prose.

## Crown, council and people

| English | Chinese | Use |
|---|---|---|
| the crown | 王室 | the institution; 王冠 only for the object |
| the realm | 王国 | a foreign realm on its own page: 邦国; "foreign realm" in a sentence: 外国 |
| house | 家族 | always `{house}家族`, not 家 |
| council / council seat | 议会 / 议会席位 | the room is 议事厅 |
| court / courtier | 宫廷 / 廷臣 | a court of law: 法庭 |
| Chancellor | 首相 | |
| Steward (of the crown) | 总管 | a manor's steward is 管家 |
| Marshal | 元帅 | |
| Spymaster / spy | 密探总管 / 密探 | |
| Chaplain | 宫廷神父 | |
| Admiral | 海军上将 | |
| Chief Justice | 首席法官 | |
| Court Physician | 御医 | |
| Master of Works | 营造大臣 | |
| Warden of the Louthton | 守护者 | |
| Duke / Lord | 公爵 / 勋爵 | a lord who holds land: 领主 |
| reeve | 庄头 | a workshop's: 管事 |
| the chancery | 文书院 | its clerk: 书记官; the clerk who speaks at court: 宫廷书记 |
| the royal guard / its captain | 禁卫军 / 禁卫队长 | the guard that keeps order in the streets: 卫队 |
| the deed of resignation | 让位书 | to resign the crown: 让位, never 禅让 or 逊位 |
| Warchief (Osric's title) | 战争首领 | |
| King / Queen / Princess | 国王 / 王后 / 公主 | a queen who rules: 女王 |
| Emperor | 皇帝 | |
| Ser / Dame (a knight's) | 爵士 / 女爵士 | |
| Lady (before a name) | 女士 | the head of a house or a lord's wife: 夫人 |
| Captain | 队长 | |
| Master (a bard's) | 大师 | |
| Father (a priest) | 神父 | |
| Cassian the Barefoot | 赤足者 Cassian | |
| envoy / herald | 使节 / 传令官 | not 使者 |
| courier | 信使 | |
| preacher | 布道者 | |
| guild / charter | 行会 / 特许状 | |
| guildmaster | 行会会长 | |
| society (what a guild without a charter is) | 会社 | |
| knight / the knighting | 骑士 / 受封骑士 | |
| Brotherhood of the Sheaf | 麦束兄弟会 | |
| your brother (Duke Tomas) | 你的兄长 | he is the elder: 异母兄长 for "half-brother", never 弟弟; to Princess Nora he is 伯父, never 叔叔 |
| great seal | 国玺 | "under the great seal": 加盖国玺 |
| safe conduct | 护行文书 | the document; the promise is 平安往来 |

## Skills and measures

| English | Chinese | Use |
|---|---|---|
| Admin, Diplomacy, Intrigue, Martial, Steward (skills) | 政务、外交、谋略、军事、管理 | admin capacity: 政务能力 |
| legitimacy | 正统性 | |
| contentment | 民心 | not 满意度 |
| unrest | 动荡 | |
| opinion | 好感 | a person's or the church's |
| regard | 态度 | a house's, toward the crown |
| standing | 邦交 / 声望 | a foreign realm's / a family's |
| stance | 立场 / 姿态 | a realm's or a minister's / a regiment's in battle |
| prestige, influence | 威望、影响力 | |
| boldness | 胆识 | bold men: 勇武之士 |

## Money and the feudal contract

| English | Chinese | Use |
|---|---|---|
| gold | 金 | after a figure; the thing itself: 金子; the good dug from a mine: 金矿 |
| the crown's treasury | 国库 | its gold: 国库金; a town's treasury: 金库 |
| purse | 私库 / 家财 | the player's own / another house's |
| dues | 税, 欠税 | what a house pays up to the crown; unpaid dues: 欠税 |
| tax / tariff / toll | 税收 / 关税 / 过路税 | a toll is never 过路费 or 关税 |
| tribute | 贡金 | the verb is 纳贡; it is paid by the month, so not 岁贡 |
| aid | 协助金 | the feudal aid a king asks of his houses, not 援助 |
| shield money | 代役金 | paid in place of men |
| summons | 召集, 召集令 | of a house's regiments |
| free days | 无偿役期 | the days a house's men serve without pay |
| loan / security | 借款 / 抵押 | the crown's credit: 王室借贷 |
| revenue (of a town) | 岁入 | |
| factor | 经纪 | |
| a flow (of the ledger), its books | 账目 | |
| audit | 查账 | not 审计 |
| LEDGER, ledger | 账簿 | |
| CHRONICLE | 编年史 | the tab of the chapter's stories; the title screen uses the word for the reign itself |
| civil goods / strategic goods | 民用物资 / 战略物资 | |

## Land and places

| English | Chinese | Use |
|---|---|---|
| province / manor / town | 省份 / 庄园 / 城镇 | town kinds: 都城、城市、要塞、镇、村 |
| Province / County, Shire / Earldom / Barony / March / Landgraviate / Lordship (in a province's title) | 省 / 郡 / 伯爵领 / 男爵领 / 边境伯领 / 方伯领 / 领地 | after the name with no space: Treton省 |
| Kingdom of / Empire of / Khanate of (in a realm's title) | 王国 / 帝国 / 汗国 | after the name: Kelvarn王国 |
| Flood / Spotted Fever / Yellow Dropsy / Eruption / Avalanche / Landslip / Sea Flood / Raid / Outlaws / Rebels / Preaching (in a hazard zone's name) | 洪水 / 斑疹热 / 黄肿病 / 火山喷发 / 雪崩 / 塌方 / 海水倒灌 / 劫掠 / 匪帮 / 叛民 / 传教 | after the name with no space: Virange洪水 |
| capital | 都城 | not 首都 |
| seat | 治所 | of a province or a house; a chair at the council is 席位 |
| estate | 产业 | what a manor lives on |
| the march | 边疆 | the border land; the border road: 边境大道 |
| castle / citadel / walls | 城堡 / 堡垒 / 城墙 | |
| keep | 主堡 | |
| market | 市场 | the open square: 集市 |
| market town / market cross | 集镇 / 集市十字碑 | market day: 集日 |
| the Guildhall | 行会大厅 | |
| granary / stores | 粮仓 / 储备 | what a regiment carries: 存粮 |
| War Room | 军议厅 | |
| terrain / ground | 地形 / 地势 | ground: where a regiment stands |
| height | 高度 | |
| road / trail / trade route | 道路 / 小径 / 商路 | a named road in prose: 大道 |
| the hungry gap / lean year | 青黄不接 / 荒年 | |

## War

| English | Chinese | Use |
|---|---|---|
| regiment | 军团 | counted 个军团, never 团 |
| unit | 部队 | a regiment, detachment or fleet alike; counted 支 |
| host | 大军 | an enemy's on the map: 敌军 |
| archers, axemen, cavalry | 弓兵、斧兵、骑兵 | |
| infantry, heavy infantry, militia | 步兵、重步兵、民兵 | |
| artillery / fleet | 火炮 / 舰队 | ships: 舰船; a bombard: 射石炮 |
| levy | 征召, 征召兵 | |
| recruit / reinforce | 募兵 / 补员 | paid assembly: 集结 |
| garrison | 守军 | the state "in garrison": 驻防 |
| commander | 统领 | |
| scout | 斥候 | |
| morale / readiness / training | 士气 / 战备 / 训练 | |
| supplies / supply line / supply point | 补给 / 补给线 / 补给点 | |
| warrant (battlefield) | 军令 | a supply warrant: 凭令 |
| raid, raiders | 劫掠, 劫掠者 | |
| articles of war | 军中条令 | one article: 条 |
| Havoc | 纵兵劫掠 | the plunder law: 掠夺 |
| foraging | 就地征粮 | |
| desertion | 逃亡 | a deserter: 逃兵 |
| siege | 围城 | |
| prisoner / the holding side | 战俘 / 看管方 | captives in prose: 俘虏 |
| ransom / quarter | 赎金 / 饶降 | to ransom: 赎回 |
| duel / champion | 单挑 / 勇士 | the order's name: 阵前单挑; to call a man out: 叫阵 |
| wounded | 伤员 | a count within a loss: 负伤 |

## Laws

A law is 法律; the order that sets one is a decree, 法令, and to issue it is 颁布. A law's
value is worded for its law, not as a bare word:

| Law | Its values |
|---|---|
| Grain policy 粮食政策 | 任由市场、配给、开仓放粮 |
| Church policy 教会政策 | 捐赠、什一税 |
| Desertion penalty 逃兵刑罚 | 宽大、罚款、绞刑 |
| Quarter 饶降 | 饶恕、不饶 |
| Ransom 赎金 | 索取赎金、处死 |
| Arsenal decree 军械法令 | 射石炮 |
| Patronage 赞助 | 学者、宫廷 |
| Tolerance 宽容 | 颁布敕令 |
| any law | 开、关、无、允许、禁止、拒绝、保护 |
