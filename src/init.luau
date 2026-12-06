--!native

return {
	const = require("@self/const"),
	zobrist = require("@self/zobrist"),
	board = require("@self/board"),
	fen = require("@self/fen"),
	movegen = require("@self/movegen"),
	eval = require("@self/eval"),
	tt = require("@self/tt"),
	skill = require("@self/skill"),
	book = require("@self/book"),
	pgn = require("@self/pgn"),
	search = require("@self/search"),
	uci = require("@self/uci"),
}
