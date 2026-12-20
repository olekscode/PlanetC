"
I check a `PCGameProcess` the way the server runs it: started from the file of its game, listening on the local address only, letting only the creator of the game or an administrator act as its game master, and closing itself when it is forgotten.

I start a real game server on port 8741 of this computer and need the same PostgreSQL database as `PCDatabaseRecorderTest`, whose comment says how to start it.
"
Class {
	#name : 'PCGameProcessTest',
	#superclass : 'TestCase',
	#instVars : [
		'database',
		'gameId',
		'process',
		'closed',
		'settingsFile',
		'folder',
		'previousFolder'
	],
	#category : 'PlanetC-Online-Tests',
	#package : 'PlanetC-Online-Tests'
}

{ #category : 'running' }
PCGameProcessTest >> connect: aName token: aToken [
	"Answer whether a page connecting as aName with a login token is accepted as the game master or the projection"

	| ws |
	ws := CMFakeWebSocket new.
	ws receive: {
			('type' -> 'bonjour').
			('name' -> aName).
			('gameMaster' -> true).
			('loginToken' -> aToken) } asDictionary.
	ws receive: { ('type' -> 'gmLogin') } asDictionary.
	process game server handleWebSocket: ws.
	^ ws types includes: 'gmAccepted'
]

{ #category : 'running' }
PCGameProcessTest >> connectGameMasterFrom: aDevice [
	"Connect the creator's game master page from a device, and keep it connected"

	| ws |
	ws := CMFakeWebSocket new.
	ws receive: {
			('type' -> 'bonjour').
			('name' -> '[GM]').
			('gameMaster' -> true).
			('token' -> aDevice).
			('loginToken' -> (self tokenOf: 'pierre.bommel' isAdmin: false)) }
			asDictionary.
	ws receive: { ('type' -> 'gmLogin') } asDictionary.
	process game server handleWebSocket: ws.
	"A fake socket closes once its messages are read"
	ws instVarNamed: 'connected' put: true.
	^ ws
]

{ #category : 'running' }
PCGameProcessTest >> join: aName [
	"Connect a phone as aName, keep it connected, and answer its client"

	| ws |
	ws := CMFakeWebSocket sayingBonjour: aName.
	process game server handleWebSocket: ws.
	"A fake socket closes once its messages are read"
	ws instVarNamed: 'connected' put: true.
	^ process game server clients detect: [ :each | each name = aName ]
]

{ #category : 'running' }
PCGameProcessTest >> move: cellIds from: aName [

	process game server
		receive: {
				('type' -> 'move').
				('harvesterCells' -> cellIds) } asDictionary
		from:
		(process game server clients detect: [ :each | each name = aName ])
]

{ #category : 'running' }
PCGameProcessTest >> newProcessOnPort: aPort [
	"Answer the process of a game started by the coordinator, or started again"

	^ self newProcessOnPort: aPort isTest: false
]

{ #category : 'running' }
PCGameProcessTest >> newProcessOnPort: aPort isTest: aBoolean [
	"Answer the process of a game started by the coordinator, or started again, marked as a test game or not"

	settingsFile := folder / 'K7M2.ston'.
	settingsFile writeStreamDo: [ :stream |
			STON
				put: {
						('gameId' -> gameId).
						('port' -> aPort).
						('creator' -> 'pierre.bommel').
						('isTest' -> aBoolean) } asDictionary
				onStream: stream ].
	^ PCGameProcess fromFile: settingsFile environment: {
			  ('PLANETC_DATABASE_URL' -> PCDatabaseRecorderTest databaseUrl).
			  ('PLANETC_TOKEN_SECRET' -> 'test secret') } asDictionary
]

{ #category : 'running' }
PCGameProcessTest >> proceedUntil: aPhaseName [
	"Proceed, with turns of no time, until the game is in a phase"

	| deadline |
	deadline := DateAndTime now + 10 seconds.
	[ process game phase = aPhaseName ] whileFalse: [
			self assert: DateAndTime now < deadline.
			process game proceed: 0.
			(Delay forMilliseconds: 20) wait ]
]

{ #category : 'running' }
PCGameProcessTest >> setUp [

	super setUp.
	previousFolder := PCGameServer pagesFolder.
	PCGameServer pagesFolder: PCPagesTest newPagesFolder.
	folder := (FileLocator temp / 'planetc-game-process-test')
		          ensureDeleteAll;
		          ensureCreateDirectory;
		          yourself.
	database := PCDatabase url: PCDatabaseRecorderTest databaseUrl.
	gameId := PCDatabaseRecorderTest newGameIn: database.
	process := self newProcessOnPort: 8741.
	closed := false.
	process whenClosedDo: [ closed := true ].
	process start
]

{ #category : 'running' }
PCGameProcessTest >> stateOf: aGame [

	^ {
		  aGame phase.
		  aGame cormasModel currentStep.
		  aGame cormasModel biomass.
		  (aGame cormasModel households collect: [ :household |
				   household harvesters collect: [ :harvester |
					   harvester cell ifNotNil: [ :cell | cell id ] ] ]) asArray }
]

{ #category : 'running' }
PCGameProcessTest >> statusOf: aPath [

	^ ZnClient new
		  beOneShot;
		  timeout: 5;
		  enforceHttpSuccess: false;
		  get: 'http://127.0.0.1:8741' , aPath;
		  in: [ :client | client response code ]
]

{ #category : 'running' }
PCGameProcessTest >> tearDown [

	process stop.
	database close.
	folder ensureDeleteAll.
	PCGameServer pagesFolder: previousFolder.
	super tearDown
]

{ #category : 'tests' }
PCGameProcessTest >> testContinuesFromItsFileAfterItsProcessEnded [
	"As when systemd restarts a game that crashed during a turn: the turn starts again with its full time, and keeps the moves already sent"

	| state |
	#( 'alice' 'bob' ) do: [ :each |
		(self join: each) role: PCHouseHoldRole ].
	(self join: 'rita') role: PCRangerRole.
	process game startGame.
	self proceedUntil: 'rangerDone'.
	process game proceed: 60.
	self waitForPhase: 'householdsTurn'.
	self move: #( 3 4 ) from: 'alice'.
	state := self stateOf: process game.
	process stop.
	process := self newProcessOnPort: 8741.
	process start.
	self assert: (self stateOf: process game) equals: state.
	self assert: (self
			 connect: '[GM]'
			 token: (self tokenOf: 'pierre.bommel' isAdmin: false)).
	#( 'alice' 'bob' 'rita' ) do: [ :each | self join: each ].
	self move: #( 5 ) from: 'bob'.
	self waitForPhase: 'householdsDone'
]

{ #category : 'tests' }
PCGameProcessTest >> testForgottenGameClosesItselfAndIsMarkedClosed [

	| player |
	process idleLimit: 200 milliSeconds.
	player := CMFakeWebSocket sayingBonjour: 'alice'.
	process game server handleWebSocket: player.
	process closeIfIdle.
	self deny: closed.
	(Delay forMilliseconds: 300) wait.
	process game server
		receive: { ('type' -> 'ping') } asDictionary
		from:
		(process game server clients detect: [ :each | each name = 'alice' ]).
	process closeIfIdle.
	self assert: closed.
	self deny: process game server isRunning.
	self deny: settingsFile exists.
	self deny: (settingsFile parent / 'K7M2.fuel') exists.
	self
		assert: (database query:
				 'SELECT status FROM games WHERE id = ' , gameId printString)
				firstFieldOfFirstRecord
		equals: 'closed'
]

{ #category : 'tests' }
PCGameProcessTest >> testGameMasterContinuesOnTheNewestComputer [

	| laptop other |
	laptop := self connectGameMasterFrom: 'laptop'.
	other := self connectGameMasterFrom: 'other computer'.
	self assert: (other types includes: 'gmAccepted').
	self assert: (laptop types includes: 'replaced')
]

{ #category : 'tests' }
PCGameProcessTest >> testGameMasterPageLeftOpenDoesNotKeepAForgottenGameAlive [
	"The page asks for the players every 2 seconds"

	process idleLimit: 200 milliSeconds.
	self connectGameMasterFrom: 'laptop'.
	(Delay forMilliseconds: 300) wait.
	process game server
		receive: { ('type' -> 'gmPlayers') } asDictionary
		from:
		(process game server clients detect: [ :each | each name = '[GM]' ]).
	process closeIfIdle.
	self assert: closed
]

{ #category : 'tests' }
PCGameProcessTest >> testListensOnlyOnTheLocalAddressAndPortItWasGiven [

	| busy addresses |
	self assert: (self statusOf: '/') equals: 200.
	busy := ZnNetworkingUtils
		        serverSocketOn: 8742
		        interface: NetNameResolver loopBackAddress.
	[
		self
			should: [ (self newProcessOnPort: 8742) start ]
			raise: SocketError ] ensure: [ busy destroy ].
	addresses := process game server localNetworkAddresses reject: [
		             :each | each = '127.0.0.1' ].
	addresses ifEmpty: [
		^ self skip: 'This computer has no network address' ].
	self
		should: [
				ZnClient new
					beOneShot;
					timeout: 2;
					get: 'http://' , addresses first , ':8741/' ]
		raise: NetworkError
]

{ #category : 'tests' }
PCGameProcessTest >> testOnlyTheCreatorOrAnAdministratorActsAsTheGameMaster [

	{
		('' -> false).
		('forged.token' -> false).
		((self tokenOf: 'souad.merbouti' isAdmin: false) -> false).
		((self tokenOf: 'pierre.bommel' isAdmin: false) -> true).
		((self tokenOf: 'oleksandr.zaitsev' isAdmin: true) -> true) } do: [
			:each |
			self
				assert: (self connect: '[GM]' token: each key)
				equals: each value.
			self
				assert: (self connect: '[Projection]' token: each key)
				equals: each value ]
]

{ #category : 'tests' }
PCGameProcessTest >> testOnlyTheGameMasterClosesTheGame [

	| server deadline phone |
	server := process game server.
	phone := CMFakeWebSocket sayingBonjour: 'alice'.
	server handleWebSocket: phone.
	"A fake socket closes once its messages are read"
	phone instVarNamed: 'connected' put: true.
	self connectGameMasterFrom: 'laptop'.
	server
		receive: { ('type' -> 'gmClose') } asDictionary
		from: (server clients detect: [ :each | each name = 'alice' ]).
	(Delay forMilliseconds: 200) wait.
	self deny: closed.
	server
		receive: { ('type' -> 'gmClose') } asDictionary
		from: (server clients detect: [ :each | each name = '[GM]' ]).
	deadline := DateAndTime now + 5 seconds.
	[ closed or: [ DateAndTime now > deadline ] ] whileFalse: [
		(Delay forMilliseconds: 20) wait ].
	self assert: closed.
	self assert: (phone types includes: 'gameClosed').
	self deny: settingsFile exists.
	self
		assert: (database query:
				 'SELECT status FROM games WHERE id = ' , gameId printString)
				firstFieldOfFirstRecord
		equals: 'closed'
]

{ #category : 'tests' }
PCGameProcessTest >> testTestGameIsDeletedWhenClosedUnlessTheGameMasterKeepsIt [
	"keep, and what is left of the game in the database: nothing, or a normal game"

	{
		(false -> #(  )).
		(true -> #( #( false 'closed' ) )) } do: [ :each |
			| page gameMaster deadline |
			process stop.
			(folder / 'K7M2.fuel') ensureDelete.
			gameId := PCDatabaseRecorderTest newGameIn: database.
			database execute:
				'UPDATE games SET is_test = true WHERE id = ' , gameId printString.
			process := self newProcessOnPort: 8741 isTest: true.
			closed := false.
			process whenClosedDo: [ closed := true ].
			process start.
			page := self connectGameMasterFrom: 'laptop'.
			self assert: ((page messageOfType: 'gmAccepted') at: 'isTest').
			gameMaster := process game server clients detect: [ :client |
				              client name = '[GM]' ].
			process game server
				receive: {
						('type' -> 'gmClose').
						('keep' -> each key) } asDictionary
				from: gameMaster.
			deadline := DateAndTime now + 5 seconds.
			[ closed or: [ DateAndTime now > deadline ] ] whileFalse: [
				(Delay forMilliseconds: 20) wait ].
			self assert: closed.
			self
				assert: (database query:
						 'SELECT is_test, status FROM games WHERE id = '
						 , gameId printString) records asArray
				equals: each value ]
]

{ #category : 'running' }
PCGameProcessTest >> tokenOf: aLogin isAdmin: aBoolean [

	^ (PCLoginToken secret: 'test secret' asByteArray) tokenFor:
		  (PCGameMaster login: aLogin isAdmin: aBoolean)
]

{ #category : 'running' }
PCGameProcessTest >> waitForPhase: aPhaseName [

	| deadline |
	deadline := DateAndTime now + 5 seconds.
	[ process game phase = aPhaseName or: [ DateAndTime now > deadline ] ]
		whileFalse: [ (Delay forMilliseconds: 20) wait ].
	self assert: process game phase equals: aPhaseName
]
