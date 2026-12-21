"
I record a game of Planet C online in its `PCDatabase`: its players, and each round with its timers, cells, harvesters and stocks. I am the recorder of a `PCGame` played on the server, in place of the CSV files of `PCDataCollector`.

## Responsibility:

- I save each round as one SQL string, so that it is stored completely or not at all, and saving it twice stores it once.
- I remember when each turn of the round started, its timer, and which harvesters the game master moved, until the round is saved.
- I change the stocks of a round already saved when the game master deducts on its results, and save or delete a transfer made or undone on them, with the stocks of both families, in one statement that changes them only once.
- I name players by the name they joined with, and give each family its number in the game.
- I delete a test game with everything saved of it when it closes, unless its game master chose to keep it as a normal game.

## Collaborators:

- `PCGame` sends me the messages of a recorder, listed in the comment of `PCDataCollector`.
- `PCDatabaseSaver` saves my SQL, in its own process.
- `PCGameServer` tells me the name of the player of each family and of the park manager.

## Public API and Key Messages

- `saver:` and `gameId:` give me the saver and the id of the row of the game in `games`, which the coordinator creates.
- `saveGame:` saves the players when the game starts.
- `saveRound:of:` saves a round that has just been calculated, with its transfers.
- `transferAdded:of:` and `transferRemoved:of:` save or delete a transfer of a round already saved. It saves the players again, skipping those already stored, so that each round can be saved on its own.
- `isTest:` tells me that the game is a test; `keepGame` makes it a normal game; `closeGame` marks the game closed, or deletes it if it is still a test.

```
| saver |
saver := PCDatabaseSaver
	database: (PCDatabase url: 'psql://planetc:planetc@localhost:55432/planetc_test')
	file: FileLocator imageDirectory / 'game-1-pending.ston'.
saver start.
game recorder: (PCDatabaseRecorder new
	saver: saver;
	gameId: 1;
	yourself).
game newGame
```

## Internal Representation

- `session`: 1 or 2.
- `isTest`: whether the game is deleted when it closes. A game written to its file before there was this variable has nil, read as false.
- `timers`: the timers of the round, in the order they were set, as arrays of `'park manager'` or `'families'`, the seconds and the start time. The round starts with its first turn.
- `movedHarvesters`: the harvesters the game master moved in this round.
"
Class {
	#name : 'PCDatabaseRecorder',
	#superclass : 'Object',
	#instVars : [
		'gameId',
		'session',
		'timers',
		'movedHarvesters',
		'saver',
		'isTest'
	],
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'sql' }
PCDatabaseRecorder >> cellRowsOf: aGame [

	^ aGame cormasModel cells withIndexCollect: [ :cell :id |
			  {
				  id.
				  cell biomassLevel.
				  cell isProtected.
				  (aGame isProtectionChangedByGameMasterAt: id).
				  cell nbNewBorns } ]
]

{ #category : 'recording' }
PCDatabaseRecorder >> closeGame [
	"End the game in the database: delete a test game with everything saved of it, or mark the game closed"

	self isTest ifTrue: [
		^ saver save: (PCDatabase deletionOfGame: gameId) ].
	saver save:
		'UPDATE games SET status = ''closed'', updated_at = now() WHERE id = '
		, gameId printString
]

{ #category : 'recording' }
PCDatabaseRecorder >> deductionsOf: aHousehold changedBy: units inRound: round of: aGame [
	"Set the stock and the deductions of the family in the saved round of the deductions and in the saved rounds after it to those of the game, so that saving it twice changes nothing"

	| rows |
	rows := (round to: aGame cormasModel currentStep - 1) collect: [
			        :each |
			        {
				        each.
				        (aHousehold stockAfterRound: each).
				        (aHousehold deductionsIn: each) } ].
	saver save: (String streamContents: [ :s |
				 s
					 <<
						 'UPDATE family_stocks s SET stock = v.stock, deducted = v.deducted FROM rounds r, players p, (VALUES ';
					 << (self values: rows);
					 <<
						 ') AS v(number, stock, deducted) WHERE r.id = s.round_id AND p.id = s.player_id AND r.game_id = ';
					 print: gameId;
					 << ' AND r.session = ';
					 print: session;
					 << ' AND r.number = v.number AND p.name = ';
					 << (self literal: (aGame server nameFor: aHousehold)) ])
]

{ #category : 'accessing' }
PCDatabaseRecorder >> gameId: anInteger [

	gameId := anInteger
]

{ #category : 'recording' }
PCDatabaseRecorder >> gameMasterMoved: someHarvesters [

	movedHarvesters addAll: someHarvesters
]

{ #category : 'sql' }
PCDatabaseRecorder >> harvesterRowsOf: aGame [

	| cells rows |
	cells := aGame cormasModel cells.
	rows := OrderedCollection new.
	aGame cormasModel households do: [ :family |
			| name |
			name := aGame server nameFor: family.
			family harvesters withIndexDo: [ :harvester :h |
					rows add: {
							name.
							h.
							(harvester cell ifNotNil: [ :c | cells indexOf: c ]).
							harvester collectedBiomass.
							(movedHarvesters includes: harvester) } ] ].
	^ rows
]

{ #category : 'recording' }
PCDatabaseRecorder >> householdsTurnStarted: seconds [

	timers add: {
			'families'.
			seconds.
			DateAndTime now }
]

{ #category : 'initialization' }
PCDatabaseRecorder >> initialize [

	super initialize.
	session := 1.
	isTest := false.
	self startNewRound
]

{ #category : 'sql' }
PCDatabaseRecorder >> insertInto: tableAndColumns select: expressions from: rows as: valueColumns [
	"Answer an insert of rows that belong to the round just inserted, which is empty when the round was saved before"

	^ 'INSERT INTO ' , tableAndColumns , ' SELECT new_round.id, ' , expressions , ' FROM new_round, (VALUES ' , (self values: rows) , ') AS ' , valueColumns
]

{ #category : 'accessing' }
PCDatabaseRecorder >> isTest [
	"A game written to its file before games could be deleted has none, and is kept"

	^ isTest ifNil: [ false ]
]

{ #category : 'accessing' }
PCDatabaseRecorder >> isTest: aBoolean [

	isTest := aBoolean
]

{ #category : 'recording' }
PCDatabaseRecorder >> keepGame [
	"Keep a test game when it closes, as a normal game: its game master chose to"

	isTest := false.
	saver save:
		'UPDATE games SET is_test = false, updated_at = now() WHERE id = '
		, gameId printString
]

{ #category : 'sql' }
PCDatabaseRecorder >> literal: anObject [
	"Answer anObject as SQL, with a string quoted and nil as NULL"

	^ String streamContents: [ :s |
		  anObject p3PrintUsing: P3FormattedStatement new on: s ]
]

{ #category : 'sql' }
PCDatabaseRecorder >> literalsOf: aTransfer in: aGame [
	"Its number, units, time, game, session, round, giver and receiver, as SQL"

	^ {
		  aTransfer number.
		  aTransfer units.
		  aTransfer time.
		  gameId.
		  session.
		  aTransfer round.
		  (aGame server nameFor: aTransfer giver).
		  (aGame server nameFor: aTransfer receiver) } collect: [ :each |
		  self literal: each ]
]

{ #category : 'recording' }
PCDatabaseRecorder >> newGame [

	session := 1.
	self startNewRound
]

{ #category : 'recording' }
PCDatabaseRecorder >> newSession [

	session := session + 1.
	self startNewRound
]

{ #category : 'sql' }
PCDatabaseRecorder >> playersSqlOf: aGame [
	"Insert the players that are not saved yet, with the number of each family in the game"

	| server rows |
	server := aGame server.
	rows := aGame cormasModel households asArray withIndexCollect: [
			        :family
			        :f |
			        {
				        gameId.
				        (server nameFor: family).
				        'family'.
				        f } ].
	rows := rows
	        ,
		        ((server playersOf: PCRangerRole) asArray collect: [ :player |
				         {
					         gameId.
					         player name.
					         'park manager'.
					         nil } ]).
	^ 'INSERT INTO players (game_id, name, role, family) VALUES '
	  , (self values: rows) , ' ON CONFLICT DO NOTHING'
]

{ #category : 'recording' }
PCDatabaseRecorder >> rangerTurnStarted: seconds [

	timers add: {
			'park manager'.
			seconds.
			DateAndTime now }
]

{ #category : 'sql' }
PCDatabaseRecorder >> roundStartedAt [
	"The first round has no turn of the park manager, so a round starts with its first turn"

	^ timers ifEmpty: [ nil ] ifNotEmpty: [ timers first last ]
]

{ #category : 'recording' }
PCDatabaseRecorder >> saveGame: aGame [

	saver save: (self playersSqlOf: aGame)
]

{ #category : 'recording' }
PCDatabaseRecorder >> saveRound: round of: aGame [

	| sql |
	sql := (self playersSqlOf: aGame) , ';
' , (self sqlForRound: round of: aGame).
	self startNewRound.
	saver save: sql
]

{ #category : 'accessing' }
PCDatabaseRecorder >> saver: aSaver [

	saver := aSaver
]

{ #category : 'sql' }
PCDatabaseRecorder >> sqlForRound: round of: aGame [
	"Insert the round, and its timers, cells, harvesters, transfers and stocks only if the round was not saved yet"

	| model players transfers |
	model := aGame cormasModel.
	players := ' JOIN players p ON p.game_id = ' , gameId printString , ' AND p.name = v.name'.
	transfers := self transferRowsOf: aGame inRound: round.
	^ String streamContents: [ :s |
		s
			<< 'WITH new_round AS (INSERT INTO rounds (game_id, session, number, started_at, ended_at, total_harvest, final_biomass, newborns) VALUES ';
			<< (self values: { { gameId. session. round. self roundStartedAt. DateAndTime now. model harvestedBiomass. model biomassAfterHarvest. model totalNewborns } });
			<< ' ON CONFLICT DO NOTHING RETURNING id)'.
		timers ifNotEmpty: [
			s
				<< ', new_timers AS (';
				<< (self insertInto: 'timers (round_id, set_for, seconds, set_at)' select: 'v.set_for, v.seconds, v.set_at::timestamptz' from: timers as: 'v(set_for, seconds, set_at)');
				<< ')' ].
		s
			<< ', new_cells AS (';
			<< (self insertInto: 'cell_states (round_id, cell, biomass, is_protected, protection_changed_by_game_master, newborns)' select: 'v.*' from: (self cellRowsOf: aGame) as: 'v(cell, biomass, is_protected, protection_changed_by_game_master, newborns)');
			<< '), new_harvesters AS (';
			<< (self insertInto: 'harvesters (round_id, player_id, number, cell, biomass, moved_by_game_master)' select: 'p.id, v.number, v.cell::integer, v.biomass, v.moved' from: (self harvesterRowsOf: aGame) as: 'v(name, number, cell, biomass, moved)');
			<< players;
			<< ')'.
		transfers ifNotEmpty: [
			s
				<< ', new_transfers AS (';
				<< (self insertInto: 'transfers (round_id, number, giver_id, receiver_id, units, transferred_at)' select: 'v.number, g.id, c.id, v.units, v.at::timestamptz' from: transfers as: 'v(number, giver, receiver, units, at)');
				<< ' JOIN players g ON g.game_id = ';
				<< gameId printString;
				<< ' AND g.name = v.giver JOIN players c ON c.game_id = ';
				<< gameId printString;
				<< ' AND c.name = v.receiver)' ].
		s
			<< ' ';
			<< (self insertInto: 'family_stocks (round_id, player_id, stock, deducted)' select: 'p.id, v.stock, v.deducted' from: (self stockRowsOf: aGame inRound: round) as: 'v(name, stock, deducted)');
			<< players ]
]

{ #category : 'initialization' }
PCDatabaseRecorder >> startNewRound [

	timers := OrderedCollection new.
	movedHarvesters := IdentitySet new
]

{ #category : 'sql' }
PCDatabaseRecorder >> stockRowsOf: aGame inRound: round [

	^ aGame cormasModel households asArray collect: [ :family |
			  {
				  (aGame server nameFor: family).
				  family stock.
				  (family deductionsIn: round) } ]
]

{ #category : 'recording' }
PCDatabaseRecorder >> transferAdded: aTransfer of: aGame [
	"Save a transfer on the results of a round already saved, and change at once the stocks of both families in that round and the saved rounds after it"

	saver save: (self
			 with:
				 ('INSERT INTO transfers (round_id, number, giver_id, receiver_id, units, transferred_at) SELECT r.id, {1}, g.id, c.id, {2}, {3}::timestamptz FROM rounds r, players g, players c WHERE r.game_id = {4} AND r.session = {5} AND r.number = {6} AND g.game_id = {4} AND g.name = {7} AND c.game_id = {4} AND c.name = {8} ON CONFLICT DO NOTHING RETURNING 1'
					  format: (self literalsOf: aTransfer in: aGame))
			 changingStocksBy: aTransfer
			 times: 1
			 in: aGame)
]

{ #category : 'recording' }
PCDatabaseRecorder >> transferRemoved: aTransfer of: aGame [
	"Delete an undone transfer of a round already saved, and give back at once the stocks of both families in that round and the saved rounds after it"

	saver save: (self
			 with:
				 ('DELETE FROM transfers USING rounds r WHERE transfers.round_id = r.id AND r.game_id = {4} AND r.session = {5} AND transfers.number = {1} RETURNING 1'
					  format: (self literalsOf: aTransfer in: aGame))
			 changingStocksBy: aTransfer
			 times: -1
			 in: aGame)
]

{ #category : 'sql' }
PCDatabaseRecorder >> transferRowsOf: aGame inRound: round [

	^ aGame transfers
		  select: [ :each | each round = round ]
		  thenCollect: [ :each |
				  {
					  each number.
					  (aGame server nameFor: each giver).
					  (aGame server nameFor: each receiver).
					  each units.
					  each time } ]
]

{ #category : 'sql' }
PCDatabaseRecorder >> values: rows [
	"Answer the rows as the SQL of a VALUES list"

	^ ', ' join: (rows collect: [ :row |
			   '(' , (', ' join: (row collect: [ :each | self literal: each ]))
			   , ')' ])
]

{ #category : 'sql' }
PCDatabaseRecorder >> with: aChangeOfTransfers changingStocksBy: aTransfer times: aSign in: aGame [
	"Answer one statement that changes the stocks of both families only if aChangeOfTransfers changed a row, so that saving it twice changes them once"

	| literals |
	literals := (self literalsOf: aTransfer in: aGame) , {
		            (self literal: aTransfer units * aSign).
		            (self literal: aTransfer units * aSign negated) }.
	^ String streamContents: [ :s |
			  s
				  << 'WITH changed AS (';
				  << aChangeOfTransfers;
				  << ') ';
				  <<
					  ('UPDATE family_stocks s SET stock = s.stock + CASE WHEN p.name = {8} THEN {9} ELSE {10} END FROM rounds r, players p, changed WHERE r.id = s.round_id AND p.id = s.player_id AND r.game_id = {4} AND r.session = {5} AND r.number >= {6} AND p.name IN ({7}, {8})'
						   format: literals) ]
]
