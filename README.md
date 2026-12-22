<!-- For people. Keep it to about one screen: rules and details belong in the documents it links to. -->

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

## Find your way

| I want to… | Go to |
|---|---|
| know how the game plays | [Game rules](docs/design/GAME_RULES.md) |
| see what we are building | [Product plan](docs/design/PRD.md) |
| read the story *(Chinese)* | [Chapter 0](docs/design/CHAPTER_0.md) |
| make art | [Art direction](docs/design/ART_DIRECTION.md), [art team kit](docs/art_team/README.md) *(Chinese)* |
| change the code | [Architecture and rules](CLAUDE.md), then [how we work](cicd_procedure.md) |
| see what is going on now | [Issues](https://github.com/rebelliongamestudio/game_design/issues) |

`CLAUDE.md` is written for AI agents, but it is also the best map of the code.
