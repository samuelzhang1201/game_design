<!-- For people. Keep it to about one screen with the briefs closed, and each brief to about 100 words. Rules and details belong in the documents it links to; when one of those changes what a brief says, change the brief. -->

# Beyond the King's Words

![The first council of the reign](assets/2D/events/illustrations/c0_01.png)

You are a new king. Rule for years through ministers who have their own opinions, ambitions and grudges, and who remember what you did to them.

- **Talk to your court.** Pick an answer, or type an order in your own words.
- **Run a realm.** Manors, taxes, laws, and noble houses that keep their own money and their own soldiers.
- **Fight on a living 3D map.** Orders travel by courier, so news and commands arrive late.

An AI model can voice the characters. It never decides what happens: the game's own rules do.

**Status: in development.** We are building the prologue, a complete first chapter. Its first act is playable.

## Run it

1. Install [Godot 4.7](https://godotengine.org/download) (the standard version).
2. Get the code (about 1 GB; the full history is over 3 GB):
   ```sh
   git clone --depth 1 https://github.com/rebelliongamestudio/game_design.git
   ```
3. Open `project.godot` in Godot. The first time, let it finish importing the art; this is slow.
4. Press **F5**.

An error about the *GDAI MCP plugin* is harmless.

**AI voices are optional.** Without a key the game runs offline. To turn them on, copy `.env.example` to `.env` and add an OpenAI API key; what you type to the court is then sent to OpenAI.

## First minutes

| | |
|---|---|
| **Space** | start, then pause and resume time |
| **Wheel** | zoom |
| **Right-drag** or **WASD** | move the map |
| **Left-click** | select something and read about it |
| **Right-click** a regiment | give it orders |
| **Esc** | menu: save, load, settings (English or Chinese) |

## In brief

Click one to open it. Each ends with a link to the full document.

<details>
<summary><b>How the game plays</b></summary>

- **Time** runs by the day and you can pause it. There are no turns. A month's accounts settle on its last day.
- **People** remember. Every order costs something: gold, goods or somebody's opinion of you.
- **Distance matters.** An order, a law or a battle report travels with a rider, and riders take days.
- **Land** is made of manors, each held by a house. You own a few. The other houses pay you dues, less willingly if they dislike you.
- **Soldiers** mostly belong to the houses. You summon them, and pay them if you keep them long.
- **War** is about supply, ground and morale as much as numbers. You know only what your men and spies can see.

More: [Game rules](docs/design/GAME_RULES.md)
</details>

<details>
<summary><b>What is built, and what is not</b></summary>

The goal is one finished chapter, the prologue: three years, three acts, a few hours of play.

- **Built:** the 3D map, armies and battles, the economy, laws, spies and letters, talking to the court, the story's first act, and the invasion.
- **Not yet:** ministers debating each other, factions, the second and third acts, and the chapter's ending.

More: [Product plan](docs/design/PRD.md), [the three acts](docs/design/PROLOGUE_ACTS.md), [Act I](docs/design/CHAPTER_0.md) *(Chinese; all spoilers)*
</details>

<details>
<summary><b>How the code is built</b></summary>

The simulation, called the **kernel**, runs without any graphics. Only it may change the game's state. Screens show that state and send orders to it.

| Folder in `scripts/` | What it does |
|---|---|
| `app/` | starts the game, runs the clock |
| `ui/` | screens and panels |
| `map3d/`, `war_room/`, `ledger3d/` | the 3D views |
| `common/`, `llm/` | shared tools, the AI model |
| `kernel/` | the simulation |

Each row may use the rows below it, never the ones above. Numbers to tune are in the tables in `data/`, not in code.

More: [Architecture and rules](CLAUDE.md) (written for AI agents, but the best map of the code)
</details>

<details>
<summary><b>How we work</b></summary>

1. Look in the [issues](https://github.com/rebelliongamestudio/game_design/issues): is someone already on it? If not, open one and say you are taking it.
2. Work on a branch called `yourname/topic`.
3. Open a pull request. The tests run by themselves.
4. When they are green, merge it.

Ask first when a change sets a direction: **Samuel** (@samuelzhang1201) for game design, **Tommy** (@Tommy-Zhang3759) for architecture and for how we work.

More: [How we work, in full](docs/architecture/CICD_PROCEDURE.md)
</details>

<details>
<summary><b>How it should look</b></summary>

- The map is **one picture**, lit by one sun. Nothing looks stuck on.
- **Sober and worn**, not shiny and not toy-like.
- Judge everything **at the zoom people play at**. From far away, shape and colour matter more than detail.
- Marks on the map look like **ink**, not like buttons.

More: [Art direction](docs/design/ART_DIRECTION.md), [art team kit](docs/art_team/README.md) *(Chinese)*
</details>
