# sorenfish

[![CI](https://github.com/jojois0/sorenfish/actions/workflows/ci.yml/badge.svg)](https://github.com/jojois0/sorenfish/actions/workflows/ci.yml)

A Stockfish 19-inspired chess engine written in pure Luau (`--!native`) with zero external dependencies and no Roblox service/instance requirements. Works out of the box in Lune and Roblox Luau.

## Features

- **0x88 Board & Legal Movegen**: `buffer`-backed 0x88 board, O(1) piece lists, strict 6-field FEN import/export, direct legal move generation (castling, en passant with horizontal-pin checks, promotions, checkmate, stalemate, 50-move rule, threefold repetition), verified against exact perft counts.
- **Tapered Evaluation**: Incrementally maintained PeSTO material/PSQT and game phase, 256 KB packed `buffer` pawn hash table, pawn structure (passed, connected, isolated, doubled), bishop pair, open/semi-open/7th-rank rooks, pawn-safe piece mobility, king attack zone danger, knight outposts, king pawn shield, insufficient-material draws, and endgame mop-up, with custom `evalfn` hook support.
- **Optimized Search**: Iterative deepening negamax with alpha-beta pruning, aspiration windows, quiescence search with SEE & delta pruning, Static Exchange Evaluation (SEE) capture ordering & main-search pruning, 64-bit `bit32` Zobrist hashing, 4-slot clustered 16-byte packed `buffer` transposition table, MVV-LVA + killers + countermoves + history gravity/malus move ordering, PVS, Null Move Pruning, Reverse Futility Pruning, Futility Pruning, IIR, LMP, log-table LMR, check extensions, and clock-aware time management.
- **Opening Book, MultiPV & Strength Limiting**: Lightweight Zobrist-indexed GM opening book (`usebook`), Stockfish-style MultiPV ranked lines, and strength limiting via `skilllevel` (`0–20`) or `limitstrength` + `elo` (`1320–3190`, clamped below `1320`) using Stockfish's cubic Elo curve and `pickbest` candidate noise.
- **SAN, PGN & UCI Protocol**: Standard Algebraic Notation (`movetosan`, `santomove`), full PGN import/export (`frompgn`, `topgn` with headers, comments, variations, and custom FENs), pure-Luau UCI protocol module (`src/uci.luau`), and a Lune CLI entrypoint (`uci.luau`) for chess GUIs and Cutechess matches.

## Quick Start

Copy `src/` into your project and require it:

```lua
--!native
local sorenfish = require("./src")

local pos, err = sorenfish.fen.fromfen(sorenfish.fen.startfen)
assert(pos, err)

local res = sorenfish.search.search(pos, {
	limitstrength = true,
	elo = 1800,
	maxtime = 0.2,
})

print("move:", sorenfish.const.movetouci(res.bestmove))
print("score:", res.score, "depth:", res.depth, "nodes:", res.nodes)

sorenfish.board.makemove(pos, res.bestmove)
print("fen:", sorenfish.fen.tofen(pos))
print("state:", sorenfish.movegen.gamestate(pos))
```

## SAN & PGN

```lua
--!native
local sorenfish = require("./src")

local pos = sorenfish.fen.fromfen(sorenfish.fen.startfen)
local mv = sorenfish.pgn.santomove(pos, "Nf3")
print(sorenfish.pgn.movetosan(pos, mv)) -- "Nf3"

local game = sorenfish.pgn.frompgn("1. e4 e5 2. Qh5 Nc6 3. Bc4 Nf6 4. Qxf7# 1-0")
print(sorenfish.movegen.gamestate(game.pos)) -- "checkmate"
print(sorenfish.pgn.topgn(game.moves, { white = "player", black = "sorenfish" }))
```

## Running as a UCI Engine (Chess GUIs & Cutechess)

With [Lune](https://lune-org.github.io/docs) installed, run `uci.luau` directly or configure it as the engine command in GUIs like En Croissant, Arena, BanksiaGUI, or Cutechess:

```sh
lune run uci.luau
```

Supported UCI options: `Hash` (`1–256` MB), `Clear Hash`, `MultiPV` (`1–64`), `Skill Level` (`0–20`), `UCI_LimitStrength` (`true`/`false`), `UCI_Elo` (`1320–3190`), and `OwnBook` (`true`/`false`).
You can also drive the pure-Luau UCI handler directly in code without Lune stdio via `sorenfish.uci.newuci(outfn)` and `sorenfish.uci.handleline(state, line)`.

## Search Options

Pass an optional table to `sorenfish.search.search(pos, opts)`:

| Option | Type | Default | Description |
| --- | --- | --- | --- |
| `maxdepth` | number | `6` (or `64` if timed) | Maximum search depth |
| `maxtime` | number | `5.0` (if no limit set) | Time budget in seconds |
| `maxnodes` | number | `nil` | Node budget |
| `wtime` / `btime` | number | `nil` | Remaining clock time in seconds for White / Black |
| `winc` / `binc` | number | `0` | Clock increment in seconds for White / Black |
| `movestogo` | number | `30` | Expected moves remaining for clock allocation |
| `usebook` | boolean | `false` | Probe built-in Zobrist opening book before searching |
| `multipv` | number | `1` (`>= 4` when limited) | Number of ranked candidate lines to return in `res.lines` |
| `skilllevel` | number | `20` | `20` = unlimited full search; `0–19` pick at `depth = level + 1` |
| `limitstrength` | boolean | `false` | Enables Elo limiting (takes precedence over `skilllevel`) |
| `elo` | number | `1320` | Target Elo (`1320–3190`; values below `1320` clamp to `1320`) |
| `seed` | number | time-seeded | Optional deterministic RNG seed for strength limiting |
| `tt` | table | built-in 4 MB TT | Custom transposition table from `sorenfish.tt.newtt(mb)` |
| `usett` | boolean | `true` | Enable/disable transposition table |
| `evalfn` | function | `sorenfish.eval.evaluate` | Custom evaluation function `(pos) -> number` |

## Project Structure

- `src/const.luau` — piece/color masks, packed 18-bit moves, UCI helpers
- `src/zobrist.luau` — deterministic `bit32` 64-bit Zobrist keys
- `src/board.luau` — 0x88 board, piece lists, make/unmake, attack & draw rules
- `src/fen.luau` — strict FEN parser and exporter
- `src/movegen.luau` — legal move & capture/promotion generation, game state
- `src/eval.luau` — tapered PeSTO evaluation
- `src/tt.luau` — packed `buffer` transposition table
- `src/skill.luau` — Stockfish cubic Elo curve and MultiPV `pickbest`
- `src/book.luau` — Zobrist-indexed opening book
- `src/pgn.luau` — SAN conversion and PGN import/export
- `src/search.luau` — iterative deepening search, SEE, aspiration, pruning, MultiPV, clock management
- `src/uci.luau` — pure-Luau UCI protocol handler
- `src/init.luau` — module entrypoint
- `uci.luau` — Lune CLI launcher for UCI GUIs and Cutechess

## Running Tests & Lint

Requires [Lune](https://lune-org.github.io/docs) (and optionally [Selene](https://kampfkarren.github.io/selene) via `rokit install`):

```sh
lune run tests/perft.luau
lune run tests/search.luau
lune run tests/skill.luau
lune run tests/m5.luau
lune run tests/pgn.luau
lune run tests/uci.luau
lune run tests/m7.luau
selene src
selene tests
```

## License

MIT — see [LICENSE](LICENSE).
