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
		'environment',
		'previousFolder'
	],
	#category : 'PlanetC-Online-Tests',
	#package : 'PlanetC-Online-Tests'
}

{ #category : 'running' }
PCCoordinatorTest >> createGameWith: aToken [

	^ self createGameWith: aToken isTest: false
]

{ #category : 'running' }
PCCoordinatorTest >> createGameWith: aToken isTest: aBoolean [
	"Create a game and answer its code, read from the address of the game master page it leads to"

	| response |
	response := self post: '/app/games' fields: {
			            ('token' -> aToken).
			            ('organisation' -> 'Lycée Sainte-Anne').
			            ('description' -> 'Seconde B').
			            ('businessType' -> 'Education').
			            ('gameType' -> 'Public').
			            ('isTest' -> aBoolean printString) } asDictionary.
	self assert: response code equals: 200.
	^ ((STONJSON fromString: response contents) at: 'address') copyUpTo:
		  $/
]

{ #category : 'running' }
PCCoordinatorTest >> defaultTimeLimit [
	"The full test plays 10 rounds"

	^ 2 minutes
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
PCCoordinatorTest >> logIn: aLogin password: aPassword [

	^ self post: '/app/login' fields: {
			  ('login' -> aLogin).
			  ('password' -> aPassword) } asDictionary
]

{ #category : 'running' }
PCCoordinatorTest >> openGamesOf: aToken [
	"Answer the codes of the games that the home page offers to continue"

	| response |
	response := self
		            post: '/app/open-games'
		            fields: { ('token' -> aToken) } asDictionary.
	^ ((STONJSON fromString: response contents) at: 'games')
		  collect: [ :each | each at: 'code' ]
		  as: Set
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
	previousFolder := PCGameServer pagesFolder.
	PCGameServer pagesFolder: PCPagesTest newPagesFolder.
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
	PCGameServer pagesFolder: previousFolder.
	super tearDown
]

{ #category : 'tests' }
PCCoordinatorTest >> testAnAddressThatIsNotARunningGameLeadsToItsResultsOrHome [
	"Apache passes on to me the address of a game only when the game is not running"

	| code |
	code := self createGameWith:
		        (self tokenOf: 'pierre.bommel' password: 'p1').
	{
		('/' , code asUppercase -> ('/data/' , code)).
		('/' , code , '/host' -> ('/data/' , code)).
		('/523/' -> '/data/523').
		('/xb7k/projection' -> '/?code=xb7k').
		('/XB7K' -> '/?code=xb7k') } do: [ :each |
			| response |
			response := ZnClient new
				            beOneShot;
				            followRedirects: false;
				            enforceHttpSuccess: false;
				            get: 'http://127.0.0.1:8750' , each key;
				            response.
			self assert: response isRedirect description: each key.
			self assert: response location equals: each value ]
]

{ #category : 'tests' }
PCCoordinatorTest >> testCodesAreEasyToReadAndStartWithALetter [
	"A code that starts with a letter is never the number of a game of the original app"

	100 timesRepeat: [
			self assert: (coordinator newCode matchesRegex:
					 '[bcdfghjkmnpqrstvwxyz][bcdfghjkmnpqrstvwxyz2-9][bcdfghjkmnpqrstvwxyz2-9][bcdfghjkmnpqrstvwxyz2-9]') ]
]

{ #category : 'tests' }
PCCoordinatorTest >> testFullTestPlaysBothSessionsThenDeletesItsGame [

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
	self assert: lastRound value - roundBefore equals: 10.
	self assertEmpty: coordinator runningGames.
	self
		assert: (database query:
				 'SELECT count(*) FROM games')
				firstFieldOfFirstRecord
		equals: 1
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
	"From the home page, which posts its token, or with the login form of the status page itself, which works without the home page. A token in the address is refused, so that it never reaches the logs of the web server"

	| token fromHome fromItsForm |
	token := self tokenOf: 'pierre.bommel' password: 'p1'.
	fromHome := self
		            post: '/status'
		            fields: { ('token' -> token) } asDictionary.
	fromItsForm := self post: '/status' fields: {
			               ('login' -> 'pierre.bommel').
			               ('password' -> 'p1') } asDictionary.
	{
		fromHome.
		fromItsForm } do: [ :response |
			self assert: response code equals: 200.
			self assert: (response contents includesSubstring: 'id="report"') ].
	self
		assert: (self get: '/status?token=' , token urlEncoded) code
		equals: 403
]

{ #category : 'tests' }
PCCoordinatorTest >> testLoginGivesTheOpenGames [

	| code answer game |
	code := self createGameWith:
		        (self tokenOf: 'pierre.bommel' password: 'p1').
	answer := STONJSON fromString:
		          (self logIn: 'pierre.bommel' password: 'p1') contents.
	game := (answer at: 'games') first.
	self assert: (answer at: 'games') size equals: 1.
	self assert: (game at: 'organisation') equals: 'Lycée Sainte-Anne'.
	self assert:
		((game at: 'gameMasterPage') beginsWith: code , '/host#token=').
	self assert:
		((game at: 'backstage') beginsWith: code , '/backstage#token=').
	self assert:
		((game at: 'projection') beginsWith: code , '/projection#token=')
]

{ #category : 'tests' }
PCCoordinatorTest >> testOnlyALoggedInGameMasterCanRunTheBrowserCheck [
	"The token goes in a header and in the first message of the WebSocket, never in the address"

	| token speed refused echo |
	token := self tokenOf: 'pierre.bommel' password: 'p1'.
	speed := [ :aToken |
		         ZnClient new
			         beOneShot;
			         enforceHttpSuccess: false;
			         url: 'http://127.0.0.1:8750/app/speed';
			         headerAt: 'Authorization' put: 'Bearer ' , aToken;
			         get;
			         response ].
	self assert: (speed value: 'forged.token') code equals: 403.
	self assert: (speed value: token) contents size equals: 100000.
	self
		assert: (self get: '/app/speed?token=' , token urlEncoded) code
		equals: 403.
	refused := ZnWebSocket to: 'ws://127.0.0.1:8750/app/echo' asZnUrl.
	[
		refused sendMessage: 'forged.token'.
		self should: [ refused readMessage ] raise: ConnectionClosed ]
		ensure: [ refused isConnected ifTrue: [ refused close ] ].
	echo := ZnWebSocket to: 'ws://127.0.0.1:8750/app/echo' asZnUrl.
	[
		echo sendMessage: token.
		echo sendMessage: 'ping 1'.
		self assert: echo readMessage equals: 'ping 1' ] ensure: [
		echo close ]
]

{ #category : 'tests' }
PCCoordinatorTest >> testOnlyGamesMarkedAsTestsAreSavedAndOfferedAsTests [

	| token real test games |
	token := self tokenOf: 'pierre.bommel' password: 'p1'.
	real := self createGameWith: token isTest: false.
	test := self createGameWith: token isTest: true.
	self
		assert: ({
				 real.
				 test } collect: [ :each |
					 (database
						  query: 'SELECT is_test FROM games WHERE code = $1'
						  with: { each }) firstFieldOfFirstRecord ])
		equals: #( false true ).
	games := (STONJSON fromString:
		          (self logIn: 'pierre.bommel' password: 'p1') contents)
		         at: 'games'.
	self
		assert: ({
				 real.
				 test } collect: [ :each |
				 (games detect: [ :game | (game at: 'code') = each ]) at: 'isTest' ])
		equals: #( false true )
]

{ #category : 'tests' }
PCCoordinatorTest >> testOpenGamesOfTheirCreatorOrAnAdministratorAreOffered [

	| pierreToken pierre souad |
	pierreToken := self tokenOf: 'pierre.bommel' password: 'p1'.
	pierre := self createGameWith: pierreToken.
	souad := self createGameWith:
		         (self tokenOf: 'souad.merbouti' password: 's1').
	self assert: (self openGamesOf: pierreToken) equals: { pierre } asSet.
	self
		assert:
		(self openGamesOf:
			 (self tokenOf: 'oleksandr.zaitsev' password: 'o1'))
		equals: {
				pierre.
				souad } asSet.
	database execute:
		'UPDATE games SET status = ''closed'' WHERE code = ''' , pierre
		, ''''.
	self assertEmpty: (self openGamesOf: pierreToken)
]

{ #category : 'tests' }
PCCoordinatorTest >> testServesTheHomePage [

	self assert: (self get: '/') contents equals: 'the home page'.
	self
		assert: (self get: '/assets/app.js') contents
		equals: 'the script'.
	#( '/data' '/data/' '/data/523/charts' '/data/compare/differences' )
		do: [ :each |
				self
					assert: (self get: each) contents = 'the dashboard'
					description: each ]
]

{ #category : 'tests' }
PCCoordinatorTest >> testWrongPasswordOrTokenGetsNothing [

	self
		assert: (self logIn: 'pierre.bommel' password: 'wrong') code
		equals: 403.
	self
		assert: (self post: '/app/games' fields: {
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
		assert: (self
				 post: '/app/open-games'
				 fields: { ('token' -> 'forged.token') } asDictionary) code
		equals: 403.
	self
		assert: (self get: '/status?token=forged.token') code
		equals: 403
]

{ #category : 'running' }
PCCoordinatorTest >> tokenOf: aLogin password: aPassword [

	^ (STONJSON fromString:
		   (self logIn: aLogin password: aPassword) contents) at: 'token'
]
