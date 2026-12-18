"
I check the `PCCoordinator` the way a game master uses it in a browser: logging in, creating a game that starts and answers, and finding their open games again on any computer.

I start the coordinator on port 8750 of this computer, and its games from port 8100, in this image through a `PCGameLauncherMock`. I need the same PostgreSQL database as `PCDatabaseRecorderTest`, whose comment says how to start it.
"
Class {
	#name : 'PCCoordinatorTest',
	#superclass : 'TestCase',
	#instVars : [
		'database',
		'folder',
		'launcher',
		'coordinator',
		'environment'
	],
	#category : 'PlanetC-Online-Tests',
	#package : 'PlanetC-Online-Tests'
}

{ #category : 'running' }
PCCoordinatorTest >> createGameWith: aToken [
	"Create a game and answer its code, read from the address of the game master page it leads to"

	| response |
	response := self post: '/games' fields: {
			            ('token' -> aToken).
			            ('organisation' -> 'Lycée Sainte-Anne').
			            ('description' -> 'Seconde B').
			            ('businessType' -> 'Education').
			            ('gameType' -> 'Public') } asDictionary.
	self assert: response code equals: 303.
	^ (response location copyAfter: $/) copyUpTo: $/
]

{ #category : 'running' }
PCCoordinatorTest >> get: aPath [

	^ ZnClient new
		  beOneShot;
		  timeout: 30;
		  enforceHttpSuccess: false;
		  get: 'http://127.0.0.1:8750' , aPath;
		  response
]

{ #category : 'running' }
PCCoordinatorTest >> openGamesOf: aLogin password: aPassword [
	"Answer the codes of the games offered to continue after logging in"

	| page |
	page := (self post: '/login' fields: {
			         ('login' -> aLogin).
			         ('password' -> aPassword) } asDictionary) contents.
	^ (page allRangesOfRegexMatches: 'g/[A-Z0-9]+/gm') asSet collect: [
		  :range | page copyFrom: range first + 2 to: range last - 3 ]
]

{ #category : 'running' }
PCCoordinatorTest >> portOf: aCode [

	^ ((folder / 'games.map') contents lines detect: [ :each |
		   each beginsWith: aCode , ' ' ]) substrings second asInteger
]

{ #category : 'running' }
PCCoordinatorTest >> post: aPath fields: aDictionary [

	| client |
	client := ZnClient new
		          beOneShot;
		          timeout: 20;
		          followRedirects: false;
		          enforceHttpSuccess: false;
		          url: 'http://127.0.0.1:8750' , aPath.
	aDictionary keysAndValuesDo: [ :key :value |
		client formAt: key put: value ].
	client post.
	^ client response
]

{ #category : 'running' }
PCCoordinatorTest >> setUp [

	super setUp.
	database := PCDatabase url: PCDatabaseRecorderTest databaseUrl.
	PCDatabaseRecorderTest newGameIn: database.
	database
		saveGameMaster: 'pierre.bommel' password: 'p1' isAdmin: false;
		saveGameMaster: 'souad.merbouti' password: 's1' isAdmin: false;
		saveGameMaster: 'oleksandr.zaitsev' password: 'o1' isAdmin: true.
	folder := (FileLocator temp / 'planetc-coordinator-test')
		          ensureDeleteAll;
		          ensureCreateDirectory;
		          yourself.
	environment := {
		               ('PLANETC_DATABASE_URL'
		                -> PCDatabaseRecorderTest databaseUrl).
		               ('PLANETC_TOKEN_SECRET' -> 'test secret').
		               ('PLANETC_RELEASE' -> 'test').
		               ('PLANETC_BACKUPS_FOLDER'
		                -> '/nonexistent-planetc-backups').
		               ('PLANETC_ADDRESS' -> 'localhost') } asDictionary.
	launcher := PCGameLauncherMock
		            folder: folder
		            environment: environment.
	coordinator := PCCoordinator
		               environment: environment
		               folder: folder
		               launcher: launcher.
	coordinator startOn: 8750
]

{ #category : 'running' }
PCCoordinatorTest >> tearDown [

	coordinator stop.
	launcher stopAll.
	database close.
	folder ensureDeleteAll.
	super tearDown
]

{ #category : 'tests' }
PCCoordinatorTest >> testFullTestPlaysARoundThenDeletesItsGame [

	| lastRound roundBefore check |
	lastRound := [
		             (database query:
			              'SELECT coalesce(pg_sequence_last_value(''rounds_id_seq''), 0)')
			             firstFieldOfFirstRecord ].
	roundBefore := lastRound value.
	check := (PCFullTest
		          of: coordinator
		          by:
		          (PCGameMaster login: 'oleksandr.zaitsev' isAdmin: true))
		         run.
	self assert: check isOk description: check explanation.
	self assert: lastRound value > roundBefore.
	self assertEmpty: coordinator runningGames.
	self
		assert: (database query:
				 'SELECT count(*) FROM games WHERE business_type = ''Test''')
				firstFieldOfFirstRecord
		equals: 0
]

{ #category : 'tests' }
PCCoordinatorTest >> testGameMasterCreatesAGameThatStartsAndIsSaved [

	| code |
	code := self createGameWith:
		        (self tokenOf: 'pierre.bommel' password: 'p1').
	self
		assert: (ZnClient new
				 beOneShot;
				 get: 'http://127.0.0.1:' , (self portOf: code) printString , '/';
				 in: [ :client | client response code ])
		equals: 200.
	self
		assert: (database query:
				 'SELECT g.organisation, g.status, m.login FROM games g JOIN game_masters m ON m.id = g.game_master_id WHERE g.code = '''
				 , code , '''') records first asArray
		equals: #( 'Lycée Sainte-Anne' 'open' 'pierre.bommel' )
]

{ #category : 'tests' }
PCCoordinatorTest >> testGamesLeftWithASettingsFileStartAgain [
	"As after a restart of the systemd user manager or of the server, which stops the games without closing them, and the coordinator with them"

	| code |
	code := self createGameWith:
		        (self tokenOf: 'pierre.bommel' password: 'p1').
	launcher stopAll.
	coordinator stop.
	coordinator := PCCoordinator
		               environment: environment
		               folder: folder
		               launcher: launcher.
	coordinator startOn: 8750.
	self assert: (coordinator gameAnswersOn: (self portOf: code))
]

{ #category : 'tests' }
PCCoordinatorTest >> testLoggedInGameMasterSeesTheStatusReport [

	| response |
	response := self get: '/status?token='
		            ,
		            (self tokenOf: 'pierre.bommel' password: 'p1')
			            urlEncoded.
	self assert: response code equals: 200.
	self assert: (response contents includesSubstring: 'id="report"')
]

{ #category : 'tests' }
PCCoordinatorTest >> testOnlyALoggedInGameMasterGetsTheEchoOfTheBrowserCheck [

	| echo |
	self
		should: [
			ZnWebSocket to:
			'ws://127.0.0.1:8750/echo?token=forged.token' asZnUrl ]
		raise: ZnWebSocketFailed.
	echo := ZnWebSocket to: ('ws://127.0.0.1:8750/echo?token='
		         , (self tokenOf: 'pierre.bommel' password: 'p1') urlEncoded)
			        asZnUrl.
	[
		echo sendMessage: 'ping 1'.
		self assert: echo readMessage equals: 'ping 1' ] ensure: [
		echo close ]
]

{ #category : 'tests' }
PCCoordinatorTest >> testOpenGamesOfTheirCreatorOrAnAdministratorAreOffered [

	| pierre souad |
	pierre := self createGameWith:
		          (self tokenOf: 'pierre.bommel' password: 'p1').
	souad := self createGameWith:
		         (self tokenOf: 'souad.merbouti' password: 's1').
	self
		assert: (self openGamesOf: 'pierre.bommel' password: 'p1')
		equals: { pierre } asSet.
	self
		assert: (self openGamesOf: 'oleksandr.zaitsev' password: 'o1')
		equals: {
				pierre.
				souad } asSet.
	database execute:
		'UPDATE games SET status = ''closed'' WHERE code = ''' , pierre
		, ''''.
	self assert:
		(self openGamesOf: 'pierre.bommel' password: 'p1') isEmpty
]

{ #category : 'tests' }
PCCoordinatorTest >> testWrongPasswordOrTokenGetsNothing [

	self assert:
		(self tokenOf: 'pierre.bommel' password: 'wrong') isEmpty.
	self
		assert: (self post: '/games' fields: {
					 ('token' -> 'forged.token').
					 ('organisation' -> 'Lycée Sainte-Anne').
					 ('description' -> '').
					 ('businessType' -> 'Education').
					 ('gameType' -> 'Public') } asDictionary) code
		equals: 403.
	self
		assert:
		(database query: 'SELECT count(*) FROM games')
			firstFieldOfFirstRecord
		equals: 1.
	self
		assert: (self get: '/status?token=forged.token') code
		equals: 403
]

{ #category : 'running' }
PCCoordinatorTest >> tokenOf: aLogin password: aPassword [
	"Log in as a game master and answer the token that the page of their games holds"

	| page marker start |
	page := (self post: '/login' fields: {
			         ('login' -> aLogin).
			         ('password' -> aPassword) } asDictionary) contents.
	marker := 'name="token" value="'.
	start := page indexOfSubCollection: marker.
	start = 0 ifTrue: [ ^ '' ].
	^ (page copyFrom: start + marker size to: page size) copyUpTo: $"
]
