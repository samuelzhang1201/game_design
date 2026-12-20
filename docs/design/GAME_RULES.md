# Game Rules

How the game plays as built: the rules a player meets, at design level. Council mechanics are in `COUNCIL_SYSTEM.md`, manors and purses in `MANOR_SYSTEM.md`, the prologue in `CHAPTER_0.md`, the data in `DATA_ARCHITECTURE.md`. Every tuning value lives in `data/` (each folder's `balance.csv` and its tables); this document names the rule, never the number.

## Time

- The clock runs in days; a month is 30 days and settles at its end (economy, morale, recovery, development, hazards). Twelve months a year.
- The clock runs continuously at a chosen speed; Space pauses. A pause holds the day where it stands (the marching columns, the couriers, the light) and play goes on from there; a change of speed moves nothing either. There is no End Turn, and giving an order never starts the clock.
- A day ends in a fixed order: works, marches, couriers, the enemy's thinking, scouting, the day's movement in tactical steps, battles, sieges, raids, camps and sight, supply and meals, hunger and conduct, the economy, reports — then, on the 30th, the month's settlement.
- An encounter can halt the day: the player acknowledges the contact before that battle's round is fought, then play resumes exactly where it stopped.

## The king and his orders

- The player is the king of the realm and the lord of ONE province (the house holding most of a province's manors controls it). The king has a position on the map and can travel or follow an army.
- An order to a regiment within the king's command radius is received at once. Beyond it, a **courier** rides the fastest route (roads, trails, rivers; around scarps; across water at sea pace) and the order takes effect only when he reaches the column. Weather and terrain set his pace; he charges a fee. A newer order supersedes an older one still riding; several orders to one unit issued the same day ride together for one fee.
- The arrival day shown for an order is one number: the ride plus the march.
- **Whose regiments**: a regiment belongs to the house that controls the province it was raised from; the militia, the fleets, the royal household and train, and what the crown recruited are the king's. A house's regiments take his orders only once summoned and come, and go home when sent, or when their pay is three months behind (`ECONOMY_SYSTEM.md` §5, §8). The king may ride with any regiment of his realm.

## Weather

Each province has weather in spells, by season and terrain. It slows couriers and marches. It is deterministic from the campaign seed.

## Laws

- Laws (economic, political and military) are decreed by the crown and carried by couriers: one to each province, or for a camp law to each camp and field unit. A place follows the newest decree that has REACHED it; until then it follows the old value. The decreed value is what the realm shows; the value in force is what each place obeys.
- A decree costs gold and any listed costs, plus a fee per courier, and starts a cooldown. Re-sending to places that were missed costs only the fees.
- A law's effects are table rows: one-off payments when a province's value changes (shared by population), monthly effects per unit or per army, or flags other systems read (e.g. `plunder`, `quarter`, `ransom`, `desertion_penalty`).
- An event can impose a law at once everywhere, without couriers.

## Regiments and the march

- The army is split at the start into units. One unit holds each held town's seat (its works and garrison morale); others camp round it (free supply). A unit that arrives somewhere settles automatically into a camp slot on dry ground.
- A unit carries morale, supplies (days in hand), hidden training, and a roster of people: fit, wounded, captured, dead, released. Strength comes from equipment scaled by the fit crew; the drawn piece shows nine, six or three figures by strength.
- **Pace** is the slowest arm's pace × readiness (supplies, morale, training) × carried load × weather × ground (roads are faster; height tiers slow). A march may carry waypoints. Slopes too steep and water are gone round on the shortest path.
- **Camps**: a unit idle in the field builds a camp over days; a camp defends better and cuts loss on incoming supply. Leaving a camp takes one full packing day; a packing column can still be attacked.
- **Clearance**: no two land units overlap. A column meeting a friendly unit goes round it or waits; two columns blocking each other for two days, one gives way. A column meeting an enemy, or blocked at its destination, halts and faces it.
- **Stances**: each regiment has a battle stance (default steady), changed by order and courier.
- **Armies** are named selection groups of regiments — bookkeeping only; each regiment keeps its own march, supply and battle.
- **Area tasks**: units can be sent to search, raid, destroy or besiege inside a circle; a preview shows cost and couriers before issuing. Arrival is never evidence the area was searched.
- **Recruitment**: raised in a held province from rural or urban people, assembled at a town over time, paid once; reinforcement fills spare gear first. Officers are real named nobles; one person commands one unit. The crown recruits in its own provinces, and in a house's only while that house's regard is 0 or better; what it recruits is its own. Pay is counted by the day and paid at the month's end (`ECONOMY_SYSTEM.md` §5.5).

## Supply, hunger and conduct

- Supplies are eaten a day at a time. A unit's home garrison tops up from its town, then the capital, then the crown's stock in the nearest towns; supply lines run along roads and lose a share to distance, hazards and enemy action. The war workshop turns goods into army stores.
- A hungry column slows. On **enemy land**, the `plunder` law permits foraging; without it a unit forages anyway when supplies, morale or training fall below a line (desperate). Foraging strips the province's food for months, causes incidents, grievance and a Raided hazard; `no_havoc`, `protect_church`, `protect_women` soften it.
- On **home land**, low morale, training and supplies, and pay two months behind (`ECONOMY_SYSTEM.md` §8), together cause **desertion**, scaled by the `desertion_penalty` law.

## Battles

- A battle starts when a crown land unit and a foreign land unit with fit men come into contact. Withdrawing or routed units stay contactable until they are actually apart, except that a battle in which a unit withdraws and nobody attacks ends once it has stood `battle_quiet_end_days` so: its withdrawing units are let go and keep their march, drawn into no new battle until they are apart from the units they left or their march ends. A unit in a battle whose step would carry its rows into another piece takes half the step, and half again down to `battle_held_step_min_m`, so a withdrawal creeps on along its road; under that it is held where it stands. Battles that touch merge into one field; nearby friendly units can join as reinforcements, beside a unit still holding the line — never beside one leaving the field, whose rows are not a front. A siege holds its units at their posts: neither the besiegers stationed at the town nor its garrison, on the seat or in the camp, is drawn into a battle nearby.
- **Field battles open with a stand-off**: the two sides form lines across open ground and face each other before fighting; the fight happens in the ground between the lines.
- Each unit stands as one fixed block of figures. A daily round compares each side's strength: equipment, identity (nobles fight better), training, morale, discipline, supply, terrain and height (higher ground helps, capped), arm-against-arm matchups, and the chosen action. Losses are whole people, apportioned fairly.
- **Orders in battle** (each paid, delivered locally or by courier): attack, hold, flank, charge, pursue (optionally bounded by distance or provinces), retreat, or a unit task against a named target.
- **Cavalry charge** earns its shock only after a real run-up to contact; a new charge needs a real disengagement and a day to regroup.
- **Ranged fire**: bows arc over their own lines; cannon fire flat and are blocked by friends. Shooters fire only at targets in reach, in their forward cone and in their own sight; a shooter not attacking returns fire on attackers. In close contact, shooters defend.
- **Archers against archers** fight at range: an attacking ranged unit steps forward only until it is in bow range and never closes to melee on its own. On the map, an arrow that hits sticks in the man it struck and stays with him, even as he falls; he (a gunner and the king too) answers with his hit reaction; men lost to arrows fall struck, and the rear rank steps up into their places.
- **The duel before the battle** (`BATTLE_PARLEY.md` §5.2; the envoys and the king's rite are not built). Once per field battle, when each side has a formed unit and at least `parley_min_fit_men` fit men, and neither is withdrawing, routed or a town's militia, the parley is offered on the stand-off's own day (it adds no day). A side may send a fit noble who commands a unit of it in the battle; the king never rides. The enemy's commander calls a duel when his boldness and temper reach `duel_call_spirit` and his best man's odds reach `duel_call_odds_permille`; a host that has just parleyed does not call or accept again for `parley_cooldown_days`.
  - **Who answers.** The king, when he is within `king_command_radius_m` of any crown unit in the battle: the clock stops and the parley window asks him to name a champion, pass, or refuse a call. Otherwise the crown's commander answers by his traits with no stop, and the result reaches the king in the battle's report (a letter when he is away). A save made while the window waits loads to the same question.
  - **The fight.** One draw from the kernel's stream decides the winner by the odds (500 per mille, +25 per point of martial skill, +2 per point of boldness and of health over the foe, held between 100 and 900), a second the loser's fate from `duel_fates.csv`: unhorsed (no harm), wounded, captured (by the ordinary prisoner rules; killed instead where the victor refuses quarter) or killed (his house mourns as for any noble death). A story character (`story_cast`) is only ever wounded. The winner's side gains `duel_win_morale`, the loser's loses as much, and the two champions' prestige moves by `duel_win_prestige`.
  - **Prices.** Refusing a call costs the side `duel_refuse_morale`; the king's refusal also costs legitimacy (`duel_refuse_legitimacy` plus one per Chivalry tier) and the opinion of bold councillors (`duel_refuse_bold_opinion`). A man sent with odds under `duel_sent_to_lose_permille` while a better one could ride holds it against the king (`duel_sent_to_lose_opinion`); a vain or bold man chosen over others is proud of it and thinks better of the king (`duel_chosen_proud_opinion`); a wrathful man passed over when the enemy calls, whether the king sends another or refuses, holds that against him (`duel_passed_over_opinion`). If the king's man dies, each of his kin in the realm takes his house's grief and `duel_killed_chosen_opinion` besides. Every change carries its reason, and the window shows each price before the choice: under each answer, what it charges, and under each man, his house's grief if he falls; the kernel computes each price with the rule that charges it.
  - **On the map.** The camera frames both lines (`map3d_parley_camera_m`); the window stands in the lower third and the field stays in view. The two champions, each with a crest and the surcoat and horse cloth in his realm's colour, ride out as the horn sounds, salute, make one to three passes and meet their fate (a fall, a man thrown from the saddle, a captive led away at a walk, a man riding off wounded); the winner's foot line raises its weapons and the crown's line cheers or groans. The show runs at most `map3d_duel_show_s` real seconds and "To battle" ends it. The kernel has decided before it begins; skipping or reloading changes nothing.
- **Battlefield events**: authored decisions can arise during a battle (reserves, abandoned food, wounded withdrawal), offered to the king if present or decided by the unit's commander if not.
- **Reports**: a battle the king watches is reported at once; a distant one is reported only when its courier reaches the king.

## Prisoners and ransom

- Defeated men can be captured. Captives eat from their holder's stores. Prisoners can be released, ransomed or exchanged by agreement between realms, carried by riders; a ransom moves real gold from the captive's realm, part to the captor unit and the rest to its crown. Released civilians may carry a promise not to fight.
- Noble casualties move their families' opinions.

## The enemy

- The raider realm's hosts assemble, advance on a day, and choose targets among the kinds their doctrine allows (`target_kinds` in `data/battle/ai_doctrines.csv`): a defended town (deploy and besiege), an empty town (its militia rises to defend it), or an undefended manor (raid). After a capture a host holds the town. The enemy's thinking is deterministic (no dice), driven by doctrines.
- **The invasion comes in two waves** (the pack's `raid_hosts.csv`). The **foray** sets out on day 105, in the first summer, and its men stand in the realm on day 112: horse only, against undefended manors and never a town, and it turns for home 30 days after it crossed at the latest (the doctrine's `leave_after_days`), sooner when it is beaten, short of food or finds nothing worth taking. The **main host** and its reserve cross in month 20, with every arm, and may take towns. The reserve stays at its assembly point for good when, on its day, the river road was closed (its row's `stays_if_flag`, `c0_smuggling_cut`) or the crown has paid its realm tribute in full for the last three months (`tribute_keeps_reserve_months`); the main host always comes. Each wave is told by its own border rumour a week ahead, with a ghost where the host gathers.
- **The war's beats**: a town lost, and the foray's end once it has left the crown's land (turned back, gone home loaded, or gone home with little). A due war beat opens in the same council, after the month's own matter is answered.
- **Sieges**: a town's garrison is the units on its seat and in its camp. A besieged garrison never leaves by itself; the king may order it to march out, and it then meets the besiegers in the field. A siege blockades the town, cuts its supply lines, starves it, and ends in assaults; a fallen town's manors pass to the occupier. It can be liberated.
- **Raids** take from the target manor day by day, strip it, and leave a Raided hazard; a beaten raiding host pays spoils. The take costs the crown its share and the house that holds the manor the rest (the lord all of it on his own manor); the raider takes the food and goods from the land even when the house's purse cannot cover its part, and the purse stops at zero.
- **A lost town** costs the crown treasury, contentment and the council's confidence, and triggers the war's story beat — once per loss. Losing never ends the campaign.

## Sight, intelligence and the fog of knowledge

- The map is always lit; only INFORMATION is fogged. Provinces the crown controls show exact figures; the rest of the realm shows words; abroad shows only holder, stance and wealth tier.
- The crown sees enemy units within sight range of its own units and towns. What is no longer seen becomes a **ghost**: the last known position and estimate, aging until forgotten. Spies and rumours also place ghosts.
- **Spies** ride to a point outside the crown's own provinces and file a report whose quality depends on the place; the newest report overrides the words with its estimate, tagged by source and date.
- **Missives**: every letter (receipts, the steward's monthly report, spy and battle reports, decree letters, audits) lands on the missive board. The crown's own acts are truth; battle and spy reports may be wrong.
- **Hazards** (plague, unrest, raided land …) are areas with effects on marches, supply, wounds and morale; abroad only public ones are known.

## Economy (summary; detail in MANOR_SYSTEM.md)

- Every land cell is a manor held by a house. Each manor works one chief good chosen by terrain (changeable), yields by people × land value, and pays whole-gold tax under the laws in force in its province. Provinces and the realm are sums.
- The player has two purses: the crown's (the dues of the other houses, and a share of their goods) and the lord's (the tax of the manors his house holds, and his province's goods). Land can be bought inside the realm or across the border where it touches. Buildings take time and slots and yield goods or effects; transforming buildings consume inputs or stand idle.
- **Every other house of the realm has a purse** of its own (`ECONOMY_SYSTEM.md` §4): its manors' tax fills it; its dues to the crown and its household empty it. Gold for land moves between purses, and what the crown buys for its army is paid to the house.
- **Regard** is what a house feels about the crown: the opinion of the one who speaks for it, plus its own memory of what the crown did to it, which fades. Below zero a house withholds part of its dues. What it withholds stays owed until the king **presses** (the house pays what it can and remembers it) or **forgives** (the debt is struck out, and remembered in proportion to what was owed); left alone, it stands. An enemy left for a month in a house's province with no king's regiment there lowers its memory, whether or not he has taken its manors; a town's militia does not count. The Steward writes when a house begins to withhold.
- **The houses' men** (`ECONOMY_SYSTEM.md` §5): a house pays its men at home and for the first forty days of a summons each year; after that the crown pays them at the field rate. What the crown cannot pay is owed per regiment and costs morale, then men, then the houses' regiments.
- **Credit** (`ECONOMY_SYSTEM.md` §6): the crown borrows for a term from a house, the guilds or a foreign realm, at a gift that grows as the lender's regard falls. A house takes a crown manor outside a town or a town's revenue (its whole month of tax) as security, the guilds and a realm a town's revenue only. At the term the treasury pays what it holds; on the rest the manor passes to the lender, or the town's revenue pays him month by month until the rest is cleared. Debt the chaplain thinks too great costs his opinion each month. The king may ask every house for an **aid**: once a reign for each custom occasion at no cost (the knighting from Act II), or outside custom at a cost in every house's memory.
- **Abroad** (`ECONOMY_SYSTEM.md` §7): each foreign realm has a standing, and its band is the stance the screens show. Open trade, gifts, tribute and repaid loans raise it; a closed route and a default lower it; its host crossing the border drops it to the bottom, where it stays while the host is in the realm and for months after. The band sets the tolls on trade with it (none from an Enemy) and whether and at what gift it lends. Tribute paid in full to the raider realm for the three months before its reserve's day keeps the reserve home (the enemy, above). A Rival or Enemy realm with gold to spare pays the house with the lowest regard; until a skilled enough spymaster finds it, the house's log shows the gold for no reason the court knows.
- Governors run governed flows (workshops, supply lines, works, trade) and may skim; an audit can catch them.
- Industry and trade: markets buy and sell; tariffs apply at towns.

## Development axes

- Every realm has two independent scores, **Renaissance** and **Chivalry**, moving monthly by the laws the crown has decreed (foreign realms step toward a target set by their ruler's hidden preference). Scores cross tiers with hysteresis; tiers grant arm strength, upkeep costs, flags and unlocks. Chivalry binds the realm to honour (it rejects ranged and gunpowder, keeps honour-bound battle, pays heavy cavalry upkeep).
- Crossing a tier fires events (`ev_21`–`ev_30`). Ministers react to decrees by their own leanings.
- An equipment system (people and gear modelled apart: weapons, uniforms, formations and tactics as attachments) is planned to read the tiers' unlocks.

## Height and the land

- Mountains are height, not a biome: hills, mountains and peaks are bands of height. Height favours the defender in battle and raises supply use.
- Landmarks are named local peaks and hollows.

## The screens

- **The court** is a war table by daylight: the realm's map in 3D, the LEFT column for facts (the realm, the hovered country, whatever is clicked), the RIGHT for people (the council and the record of what was said), the talk on a **paper sheet** laid along the foot of the map, the speaker standing behind it. Events and the opening narration lie on the same sheet; a click on the speaker's name opens their record in the left column. The speaker's pose answers the beat: they open speaking, and after the player's answer show what it did to them: the pose written on the choice, else the change of opinion it applied (pleased, displeased, angry), as their traits turn it. The tone of typed words can only please or displease; anger and fear come from the kernel's numbers.
- **A realm's page** opens in the LEFT column from the stance on a card of its land, and the player's own from the "stance: our realm" row of his own province's card: a foreign realm's standing, tolls, treasury, debts and tribute with GIFT, TRIBUTE and BORROW; the crown's own loans with REPAY, the guilds' BORROW and the AID (`ECONOMY_SYSTEM.md` §9).
- **A house's page** opens in the LEFT column from its name on a card: who speaks for it, its regard and what makes it up, its dues, what it owes, the reasons in its log, and PRESS and FORGIVE. Its purse is a word (poor, sound, rich) until the Steward's letter or a spy states it; the page then shows the newest report with its date and how far it is to be believed (the letter's column on the Missive board).
- **Armies on the map** are figures up close and symbols from a 20 km scale bar out; between 16 and 20 km the map keeps whichever it was showing. Units of one side whose symbols would overlap draw as one **stack** on their true place (under MANORS it stands clear of the output badges, a thin line showing its place): two, three, or four cards for two, three, or four and more units, the king's household on top, else the arm most of them belong to. A stack counts units, never men. Own, hostile and last-known units never share one. A click (left, Shift or right) fans a stack out; a click on a card selects that unit and Shift adds it; a click elsewhere or a change of zoom closes it. A drag box takes every own land unit of the stacks it touches. A last-known unit shows `?` in a dashed frame of no realm's colour. The legend is folded behind its tab.
- **The WAR ROOM** is a separate 3D operations room (ink, vellum, brass, wax): sheets of the front, pieces per regiment, a folio of orders and drafts, a blue front line that posts regiments, and the staff's plans.
- **The LEDGER** draws the realm as a galaxy of things, links and actions (economy, war, court, intelligence). It shows belief, not truth, and holds the clock while open.
- **The missive board** collects every letter, counted until seen.
