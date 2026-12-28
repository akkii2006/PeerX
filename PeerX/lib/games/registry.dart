import 'aim.dart';
import 'board.dart';
import 'board2.dart';
import 'chess.dart';
import 'core.dart';
import 'jetpack.dart';
import 'party.dart';
import 'poker/poker.dart';
import 'poker/poker_view.dart';
import 'quiz.dart';
import 'race_turns.dart';
import 'rt.dart';
import 'words.dart';

/// Every game, in the order the picker shows them.
final List<GameInfo> gameList = [
  // Board
  GameInfo('chess', 'Chess', 'Board', 2, 2, create: (p, s) => Chess(), view: (c) => ChessView(c)),
  GameInfo('checkers', 'Checkers', 'Board', 2, 2, create: (p, s) => Checkers(), view: (c) => CheckersView(c)),
  GameInfo('reversi', 'Reversi', 'Board', 2, 2, create: (p, s) => Reversi(), view: reversiView),
  GameInfo('ludo', 'Ludo', 'Board', 2, 4, create: (p, s) => Ludo(p, s), view: ludoView),
  GameInfo('snakes', 'Snakes and Ladders', 'Board', 2, 4, create: (p, s) => Snakes(p, s), view: snakesView),
  GameInfo('ttt', 'Tic-tac-toe', 'Board', 2, 2, create: (p, s) => LineGame(3, 3, 3), view: lineView),
  GameInfo('connect4', 'Connect Four', 'Board', 2, 2, create: (p, s) => LineGame(7, 6, 4, drop: true), view: lineView),
  GameInfo('dots', 'Dots and Boxes', 'Board', 2, 4, create: (p, s) => Dots(p), view: dotsView),
  GameInfo('battleship', 'Battleship', 'Board', 2, 2, create: (p, s) => Battleship(s), view: battleshipView),
  // Aim
  GameInfo('carrom', 'Carrom', 'Aim', 2, 4, create: (p, s) => Carrom(p), view: (c) => TableView(c)),
  GameInfo('pool', '8-ball pool', 'Aim', 2, 2, create: (p, s) => Pool(s, alone: p == 1), view: (c) => TableView(c)),
  GameInfo('archery', 'Archery', 'Aim', 2, 4, create: (p, s) => ScoreThrows('archery', p, s), view: (c) => ThrowsView(c)),
  GameInfo('hoops', 'Basketball', 'Aim', 2, 4, create: (p, s) => ScoreThrows('hoops', p, s), view: (c) => ThrowsView(c)),
  GameInfo('darts', 'Darts', 'Aim', 2, 4, create: (p, s) => ScoreThrows('darts', p, s), view: (c) => ThrowsView(c)),
  // Guessing and party
  GameInfo('country', 'Guess the country', 'Guess', 2, 8, create: (p, s) => Quiz('country', p, s), view: quizView),
  GameInfo('city', 'Guess the city', 'Guess', 2, 8, create: (p, s) => Quiz('city', p, s), view: quizView),
  GameInfo('flag', 'Guess the flag', 'Guess', 2, 8, create: (p, s) => Quiz('flag', p, s), view: quizView),
  GameInfo('trivia', 'Trivia', 'Guess', 2, 8, create: (p, s) => Quiz('trivia', p, s), view: quizView),
  GameInfo('word', 'Word guess', 'Guess', 2, 4, create: (p, s) => WordGuess(p, s), view: (c) => WordView(c)),
  GameInfo('memory', 'Memory match', 'Guess', 2, 4, create: (p, s) => Memory(p, s), view: (c) => MemoryView(c)),
  GameInfo('draw', 'Draw and guess', 'Party', 3, 8, create: (p, s) => DrawGuess(p, s), view: (c) => DrawView(c)),
  GameInfo('lastcard', 'Last card', 'Party', 2, 6, create: (p, s) => LastCard(p, s), view: (c) => LastCardView(c)),
  GameInfo('mafia', 'Mafia', 'Party', 5, 10, create: (p, s) => Mafia(p, s), view: mafiaView),
  // Cards
  GameInfo('poker', 'Poker', 'Cards', 2, 8, create: (p, s) => Poker(p, s), view: (c) => PokerView(c)),
  // Action
  GameInfo('jetpack', 'Jetpack shooter', 'Action', 2, 6, live: (c) => RtView(ctx: c, make: (p, s) => Jetpack(p, s, c.options))),
  GameInfo('tank', 'Tank battle', 'Action', 2, 4, live: (c) => RtView(ctx: c, make: TankBattle.new)),
  GameInfo('quickdraw', 'Quick draw', 'Action', 2, 4, live: (c) => RtView(ctx: c, make: QuickDraw.new)),
  GameInfo('racing', 'Racing', 'Action', 2, 4, create: (p, s) => RaceTurns(p, s), view: (c) => RaceView(c), live: (c) => RtView(ctx: c, make: Racing.new)),
  GameInfo('airhockey', 'Air hockey', 'Action', 2, 2, live: (c) => RtView(ctx: c, make: AirHockey.new)),
  GameInfo('tabletennis', 'Table tennis', 'Action', 2, 2, live: (c) => RtView(ctx: c, make: TableTennis.new)),
];

final Map<String, GameInfo> gamesById = {for (final g in gameList) g.id: g};
