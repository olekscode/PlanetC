"
I check that a `PCDatabaseRecorder` saves the rounds of a game played through `PCGame` in PostgreSQL, through a `PCDatabaseSaver` that keeps them while the database is down.

I need a PostgreSQL 17 database named `planetc_test` on port 55432 of this computer, with user and password `planetc`, or the one that the environment variable `PLANETC_TEST_DATABASE_URL` gives, as on the server. I delete all its tables before each test. For example, with Docker:

```
docker run -d --name planetc-test-db -p 55432:5432 -e POSTGRES_USER=planetc -e POSTGRES_PASSWORD=planetc -e POSTGRES_DB=planetc_test postgres:17
```
"
Class {
	#name : 'PCDatabaseRecorderTest',
	#superclass : 'PCGameTestCase',
	#instVars : [
		'database',
		'recorder',
		'saver',
		'file'
	],
	#category : 'PlanetC-Online-Tests',
	#package : 'PlanetC-Online-Tests'
}

{ #category : 'accessing' }
PCDatabaseRecorderTest class >> databaseUrl [
	"The database of the tests, which they empty: PLANETC_TEST_DATABASE_URL on a server, else the container planetc-test-db on a Mac"

	^ Smalltalk os environment
		  at: 'PLANETC_TEST_DATABASE_URL'
		  ifAbsent: [ 'psql://planetc:planetc@localhost:55432/planetc_test' ]
]

{ #category : 'accessing' }
PCDatabaseRecorderTest class >> newGameIn: aDatabase [
	"Empty aDatabase, create its tables and answer the id of a new game in it"

	aDatabase execute: 'DROP SCHEMA public CASCADE; CREATE SCHEMA public'.
	aDatabase createSchema.
	^ (aDatabase query:
		   'INSERT INTO game_masters (login, password_hash) VALUES (''gm'', ''x'');
		INSERT INTO releases (name, planetc, cormas, game_server, pharo, vm) VALUES (''test'', '''', '''', '''', '''', '''');
		INSERT INTO games (code, release_id, game_master_id, organisation, description, business_type, game_type, status)
			VALUES (''TEST'', 1, 1, '''', '''', '''', '''', ''started'') RETURNING id')
		  firstFieldOfFirstRecord
]

{ #category : 'running' }
PCDatabaseRecorderTest >> newSaver [

	^ PCDatabaseSaver
		  database: (PCDatabase url: self class databaseUrl)
		  file: file
]

{ #category : 'accessing' }
PCDatabaseRecorderTest >> rows: sql [

	saver savePending.
	^ (database query: sql) data
]

{ #category : 'running' }
PCDatabaseRecorderTest >> setUp [

	super setUp.
	database := PCDatabase url: self class databaseUrl.
	file := FileSystem memory root / 'pending.ston'.
	saver := self newSaver.
	recorder := PCDatabaseRecorder new
		            saver: saver;
		            gameId: (self class newGameIn: database);
		            yourself.
	game recorder: recorder.
	game newGame
]

{ #category : 'running' }
PCDatabaseRecorderTest >> tearDown [

	saver stop.
	database close.
	super tearDown
]

{ #category : 'tests' }
PCDatabaseRecorderTest >> testCorrectionsOfTheGameMasterAreMarked [

	| alice |
	self startGameWith: #( 'alice' ).
	self
		playRound;
		proceedTo: 'regenerated';
		proceedTo: 'rangerDone'.
	game protect: #( 1 2 ).
	game correctProtection: #( 2 3 ).
	self proceedTo: 'householdsDone'.
	alice := self householdOf: 'alice'.
	game move: #( 1 4 ) for: alice.
	game changeMove: #( 1 5 ) ofHousehold: 1.
	self proceedTo: 'ready'.

	self
		assert: (self rows:
				 'SELECT h.number, h.cell, h.moved_by_game_master FROM harvesters h JOIN rounds r ON r.id = h.round_id WHERE r.number = 2 AND h.cell IS NOT NULL ORDER BY h.number')
		equals: #( #( 1 1 false ) #( 2 5 true ) ).
	self
		assert: (self rows:
				 'SELECT c.cell, c.is_protected, c.protection_changed_by_game_master FROM cell_states c JOIN rounds r ON r.id = c.round_id WHERE r.number = 2 AND (c.is_protected OR c.protection_changed_by_game_master) ORDER BY c.cell')
		equals: #( #( 1 false true ) #( 2 true false ) #( 3 true true ) )
]

{ #category : 'tests' }
PCDatabaseRecorderTest >> testDeductionsAreSavedWithTheRoundOnScreen [
	"A deduction before a round is saved goes with its rows; one on the results of a saved round changes its row at once, and so does its undo"

	| alice stockOfRound1 |
	self startGameWith: #( 'alice' ).
	alice := self householdOf: 'alice'.
	game deductFrom: 1.
	self playRound.
	game
		deductFrom: 1;
		deductFrom: 1;
		undoDeductionOf: 1.
	"The driver may send a statement twice"
	recorder
		deductionsOf: alice
		changedBy: 1
		inRound: 1
		of: game.
	stockOfRound1 := alice stock.
	self
		proceedTo: 'regenerated';
		proceedTo: 'rangerDone';
		playRound.

	self
		assert: (self rows:
				 'SELECT r.number, s.stock, s.deducted FROM family_stocks s JOIN rounds r ON r.id = s.round_id ORDER BY r.number')
		equals: {
				{
					1.
					stockOfRound1.
					2 }.
				{
					2.
					alice stock.
					0 } }
]

{ #category : 'tests' }
PCDatabaseRecorderTest >> testPlayedRoundsAreSavedOnce [
	| lastRound |
	self startGameWith: #( 'alice' 'bob' ).
	self
		playRound;
		proceedTo: 'regenerated';
		proceedTo: 'rangerDone';
		playRound.
	recorder saveRound: 2 of: game.

	self
		assert: (self rows: 'SELECT session, number, started_at < ended_at FROM rounds ORDER BY number')
		equals: #( #( 1 1 true ) #( 1 2 true ) ).
	self
		assert: (self rows: 'SELECT r.number, t.set_for FROM timers t JOIN rounds r ON r.id = t.round_id ORDER BY r.number, t.set_at')
		equals: #( #( 1 'families' ) #( 2 'park manager' ) #( 2 'families' ) ).

	lastRound := 'FROM rounds r JOIN players p ON p.game_id = r.game_id AND r.number = 2'.
	self
		assert: (self rows: 'SELECT total_harvest, final_biomass, newborns FROM rounds WHERE number = 2') first
		equals: { model harvestedBiomass. model biomassAfterHarvest. model totalNewborns }.
	self
		assert: (self rows: 'SELECT count(*), sum(biomass) FROM cell_states c JOIN rounds r ON r.id = c.round_id WHERE r.number = 2') first
		equals: { model cells size. model cells sum: #biomassLevel }.
	self
		assert: (self rows: 'SELECT count(*), sum(h.biomass) ' , lastRound , ' JOIN harvesters h ON h.round_id = r.id AND h.player_id = p.id') first
		equals: { model harvesters size. model harvestedBiomass }.
	self
		assert: (self rows: 'SELECT p.name, s.stock ' , lastRound , ' JOIN family_stocks s ON s.round_id = r.id AND s.player_id = p.id ORDER BY p.name')
		equals: { { 'alice'. (self householdOf: 'alice') stock }. { 'bob'. (self householdOf: 'bob') stock } }
]

{ #category : 'tests' }
PCDatabaseRecorderTest >> testPlayersAreSavedWhenTheGameStarts [
	self startGameWith: #( 'alice' 'bob' ).

	self
		assert: (self rows: 'SELECT name, role, family FROM players ORDER BY name')
		equals: #( #( 'alice' 'family' 1 ) #( 'bob' 'family' 2 ) #( 'rita' 'park manager' nil ) )
]

{ #category : 'tests' }
PCDatabaseRecorderTest >> testRoundIsHarvestedOnlyOnceWhenTheGameMasterClicksTwice [
	"In the original app, every extra click harvested the round again"

	| cells harvest click |
	self startGameWith: #( 'alice' ).
	self connect: '[GM]' from: 'laptop'.
	server
		handleData: { ('type' -> 'gmLogin') } asDictionary
		forClient: (self clientNamed: '[GM]').
	self proceedTo: 'householdsDone'.
	cells := model cells select: [ :each | each biomassLevel = 3 ].
	game
		move: { (model cells indexOf: cells first) }
		for: (self householdOf: 'alice').
	click := [
		         server
			         handleData: {
					         ('type' -> 'gmProceed').
					         ('seconds' -> 5) } asDictionary
			         forClient: (self clientNamed: '[GM]') ].
	click value.
	self assert: game phase equals: 'ready'.
	harvest := model harvestedBiomass.
	self assert: harvest > 0.
	click value.

	self
		assert: (self householdOf: 'alice') gains asArray
		equals: { harvest }.
	self
		assert: (self rows:
				 'SELECT r.number, r.total_harvest, (SELECT sum(h.biomass) FROM harvesters h WHERE h.round_id = r.id) FROM rounds r')
		equals: { {
				1.
				harvest.
				harvest } }
]

{ #category : 'tests' }
PCDatabaseRecorderTest >> testRoundsAreKeptUntilTheDatabaseWorksAgain [

	self startGameWith: #( 'alice' ).
	database execute: 'ALTER TABLE rounds RENAME TO hidden_rounds'.
	self playRound.
	saver savePending.
	database execute: 'ALTER TABLE hidden_rounds RENAME TO rounds'.

	"A new saver, as after a restart of the game process, finds the round in the file"
	saver stop.
	saver := self newSaver.

	self
		assert: (self rows: 'SELECT session, number FROM rounds')
		equals: #( #( 1 1 ) ).
	self deny: file exists
]

{ #category : 'tests' }
PCDatabaseRecorderTest >> testRoundsAreSavedInTheBackground [

	| roundCount deadline |
	self startGameWith: #( 'alice' ).
	saver start.
	self playRound.

	roundCount := [
		              (database query: 'SELECT count(*) FROM rounds')
			              firstFieldOfFirstRecord ].
	deadline := DateAndTime now + 5 seconds.
	[ roundCount value = 1 or: [ DateAndTime now > deadline ] ]
		whileFalse: [ 20 milliSeconds wait ].

	self assert: roundCount value equals: 1
]

{ #category : 'tests' }
PCDatabaseRecorderTest >> testSavingErrorsAreShownWithoutAWindow [
	"A headless server has a Transcript that only understands some messages"

	| failingSaver old |
	failingSaver := PCDatabaseSaver
		                database:
		                (PCDatabase url:
			                 'psql://planetc:planetc@localhost:1/none')
		                file: FileSystem memory root / 'failing.ston'.
	failingSaver save: 'SELECT 1'.
	old := Transcript.
	[
		self class environment
			at: #Transcript
			put: NonInteractiveTranscript stdout.
		self
			shouldnt: [ failingSaver savePending ]
			raise: MessageNotUnderstood ] ensure: [
		self class environment at: #Transcript put: old ]
]

{ #category : 'tests' }
PCDatabaseRecorderTest >> testTransfersAreSavedWithTheRoundOnScreen [
	"A transfer before a round is saved goes with its rows; one on the results of a saved round is saved at once with the stocks of both families, and its undo removes it and gives the stocks back"

	| alice bob alicesStockOfRound1 sql |
	self startGameWith: #( 'alice' 'bob' ).
	alice := game cormasModel households asArray indexOf:
		         (self householdOf: 'alice').
	bob := game cormasModel households asArray indexOf:
		       (self householdOf: 'bob').
	game transfer: 2 from: alice to: bob.
	self playRound.
	game
		transfer: 1 from: bob to: alice;
		transfer: 5 from: alice to: bob.
	game undoTransfer: game transfers last number.
	"The driver may send a statement twice"
	recorder transferAdded: game transfers last of: game.
	alicesStockOfRound1 := (self householdOf: 'alice') stock.
	self
		proceedTo: 'regenerated';
		proceedTo: 'rangerDone';
		playRound.

	sql := 'SELECT r.number, p.name, s.stock FROM family_stocks s JOIN rounds r ON r.id = s.round_id JOIN players p ON p.id = s.player_id WHERE p.name = ''alice'' ORDER BY r.number'.
	self
		assert: (self rows: sql) equals: {
				{
					1.
					'alice'.
					alicesStockOfRound1 }.
				{
					2.
					'alice'.
					(self householdOf: 'alice') stock } };
		assert: (self rows:
					 'SELECT r.number, g.name, c.name, t.units FROM transfers t JOIN rounds r ON r.id = t.round_id JOIN players g ON g.id = t.giver_id JOIN players c ON c.id = t.receiver_id ORDER BY t.number')
		equals: {
				{ 1. 'alice'. 'bob'. 2 }.
				{ 1. 'bob'. 'alice'. 1 } }
]

{ #category : 'tests' }
PCDatabaseRecorderTest >> testTwoProcessesSaveEachStatementOnceInOrder [
	"The process of the saver and the one that closes the game both save what is pending"

	| class saved slowSaver done |
	class := Object newAnonymousSubclass.
	class addInstVarNamed: 'saved'.
	class compile: 'saved: aCollection saved := aCollection'.
	class compile:
		'execute: sql (Delay forMilliseconds: 100) wait. saved add: sql'.
	class compile: 'close'.
	saved := OrderedCollection new.
	slowSaver := PCDatabaseSaver
		             database: (class new
				              saved: saved;
				              yourself)
		             file: FileSystem memory root / 'pending.ston'.
	#( 'round 5' 'game closed' ) do: [ :sql | slowSaver save: sql ].
	done := Semaphore new.
	2 timesRepeat: [
			[ [ slowSaver savePending ] ensure: [ done signal ] ] forkAt:
				Processor activePriority ].
	2 timesRepeat: [ done waitTimeoutSeconds: 5 ].
	self assert: saved asArray equals: #( 'round 5' 'game closed' )
]
