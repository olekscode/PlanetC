"
I am the home page of Planet C online, where game masters log in, create a game and continue the games they left. I start each game in its own process and tell Apache where it listens.

## Responsibility:

- I serve the home page from the pages folder (`PCGameServer class>>pagesFolder:`) at `/`, and answer its requests with JSON: `/app/login` and `/app/open-games` give a token and the open games of the game master (all of them for an administrator), `/app/games` creates a game and gives the address of its page.
- I serve the dashboard of all the games from the same folder at `/dashboard`. Its data come from another program, the data API (`planetc-data`).
- I show the status of the server to any logged-in game master, at `/status`, and run a full test when its form is sent. This page has its own login form, so that it works when the pages folder is broken. For its browser check, a logged-in game master downloads 100 KB many times from `/app/speed`, and gets the messages of a WebSocket sent back at `/app/echo`.
- I create a game: I store it in the database with a new code, choose a free port, write its settings file, start it through my launcher and wait until it answers. The address of its page has the token after the `#`.
- I write `games.map`, the code and port of each running game, which Apache reads as a `RewriteMap` to pass `/<code>/` on to the game. Apache passes on to me the address of a game that is not running: a game that is over, or a game of the original app given by its number, goes to its results at `/data/`; any other address goes to the home page, `/?code=<code>`, which says that no game has this code.

## Collaborators:

- `PCDatabase` checks passwords, stores the games and lists the open ones.
- `PCLoginToken` makes the token that the game master page sends to its game.
- A launcher starts a game from its code: `PCSystemdLauncher` on the server, `PCGameLauncherMock` in tests.
- `PCGameProcess` reads the settings file I write, and deletes it when the game closes, so that I forget it.
- `PCServerStatus` checks the server for my status page, which `PCStatusPage` writes, and `PCFullTest` plays a test game through me.

## Public API and Key Messages

- `PCCoordinator environment:folder:launcher:` creates me. The environment gives `PLANETC_DATABASE_URL`, `PLANETC_TOKEN_SECRET` , `PLANETC_RELEASE` (the name of the running release in the `releases` table), `PLANETC_BACKUPS_FOLDER` (where the nightly backups are) and `PLANETC_ADDRESS` (the address of the site, such as `planetc.cormas.org`). The folder holds the settings files and `games.map`.
- `startOn:` serves my pages on a local port, and starts again the games left with a settings file (`startGamesLeftRunning`), which were stopped without being closed, such as by a restart of the server. `stop` ends it.

```
| environment folder launcher coordinator |
environment := {
	'PLANETC_DATABASE_URL' -> 'psql://planetc:planetc@localhost:55432/planetc_test'.
	'PLANETC_TOKEN_SECRET' -> 'secret'.
	'PLANETC_RELEASE' -> 'test'.
	'PLANETC_BACKUPS_FOLDER' -> '/srv/planetc-dev/backups'.
	'PLANETC_ADDRESS' -> 'localhost' } asDictionary.
folder := FileSystem memory root.
launcher := PCGameLauncherMock folder: folder environment: environment.
coordinator := PCCoordinator environment: environment folder: folder launcher: launcher.
coordinator startOn: 8750.
coordinator stop.
launcher stopAll
```

## Internal Representation

- `release`: the name of the running release, recorded with each game.
- `folder`: a `FileReference`. `<code>.ston` is the settings file of a running game.
- `ports`: the ports games may use, 8100 to 8199.
- `backups`: a `FileReference` to the folder of the backups; `address`: the address of the site; `startedAt`: when I was created.
- `mutex`: handles one request at a time, because the database connection is shared and two new games must not take the same port.

### Implementation Points

- A code has 4 characters without look-alikes (no I, L, O, 0 or 1), and no game ever had it, so an old link never opens another game.
"
Class {
	#name : 'PCCoordinator',
	#superclass : 'Object',
	#instVars : [
		'database',
		'tokens',
		'release',
		'folder',
		'launcher',
		'ports',
		'server',
		'mutex',
		'backups',
		'address',
		'startedAt'
	],
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'instance creation' }
PCCoordinator class >> environment: anEnvironment folder: aFolder launcher: aLauncher [
	"Create the coordinator of the server, which keeps the settings of each game in aFolder and starts them with aLauncher"

	^ self new
		  setEnvironment: anEnvironment
		  folder: aFolder
		  launcher: aLauncher
]

{ #category : 'accessing' }
PCCoordinator >> address [

	^ address
]

{ #category : 'pages' }
PCCoordinator >> address: aPage ofGame: aCode token: aToken identity: anArray [
	"Answer the address of the game master page or the projection of a game, relative to my pages. After the #, which the browser keeps to itself, it gives the page the login token and what it shows of the game: organisation, type of business, public or professional"

	^ String streamContents: [ :stream |
			  stream
				  nextPutAll: aCode;
				  nextPut: $/;
				  nextPutAll: aPage;
				  nextPutAll: '#token=';
				  nextPutAll: aToken urlEncoded.
			  #( 'org' 'business' 'audience' )
				  with: anArray
				  do: [ :key :value |
						  stream
							  nextPut: $&;
							  nextPutAll: key;
							  nextPut: $=;
							  nextPutAll: value urlEncoded ] ]
]

{ #category : 'pages' }
PCCoordinator >> answer: aRequest with: aDispatcher [
	"Answer my page or request at the address of aRequest. Every address under /data is the dashboard, which shows the part of its address. Any other address is one where no game runs"

	| response |
	response := aDispatcher handleRequest: aRequest.
	response code = 404 ifFalse: [ ^ response ].
	^ aRequest uri firstPathSegment = 'data'
		  ifTrue: [ aDispatcher handleRequest: (ZnRequest get: '/data') ]
		  ifFalse: [ self redirectFromGameAddress: aRequest ]
]

{ #category : 'accessing' }
PCCoordinator >> backups [

	^ backups
]

{ #category : 'requests' }
PCCoordinator >> createGame: aRequest [
	"Create the game that the organization form describes, start it and answer the address of its game master page"

	| fields gameMaster code |
	fields := aRequest entity.
	gameMaster := [ tokens gameMasterFrom: (fields at: 'token') ]
		              on: PCLoginRefused
		              do: [ ^ self json: Dictionary new status: 403 ].
	code := self startGameOf: gameMaster with: fields.
	code ifEmpty: [ ^ self json: Dictionary new status: 503 ].
	^ self
		  json: { ('address' -> (self
				    address: 'host'
				    ofGame: code
				    token: (fields at: 'token')
				    identity: {
						    (fields at: 'organisation').
						    (fields at: 'businessType').
						    (fields at: 'gameType') })) } asDictionary
		  status: 200
]

{ #category : 'accessing' }
PCCoordinator >> database [

	^ database
]

{ #category : 'requests' }
PCCoordinator >> echo: aRequest [
	"Open the WebSocket of the browser check of the status page. Its first message must be the token of a logged-in game master, because a WebSocket cannot send it in a header. Then it sends back each message, for at most two minutes, until the browser leaves"

	^ (ZnWebSocketDelegate handler: [ :webSocket |
			   | until |
			   until := DateAndTime now + 2 minutes.
			   [
				   tokens gameMasterFrom: webSocket readMessage.
				   [ DateAndTime now < until ] whileTrue: [
					   webSocket sendMessage: webSocket readMessage ].
				   webSocket close ]
				   on: Error
				   do: [ ] ]) handleRequest: aRequest
]

{ #category : 'accessing' }
PCCoordinator >> folder [

	^ folder
]

{ #category : 'games' }
PCCoordinator >> freePort [

	| used |
	used := self runningGames values.
	^ ports
		  detect: [ :each |
				  (used includes: each) not and: [
						  [
							  (ZnNetworkingUtils
								   serverSocketOn: each
								   interface: NetNameResolver loopBackAddress) destroy.
							  true ]
							  on: SocketError
							  do: [ false ] ] ]
		  ifNone: [ self error: 'No free port for a new game' ]
]

{ #category : 'games' }
PCCoordinator >> gameAnswersOn: aPort [
	"Wait up to 15 seconds for a new game to answer its first page"

	150 timesRepeat: [
			[
				ZnClient new
					beOneShot;
					timeout: 1;
					get: 'http://127.0.0.1:' , aPort printString , '/'.
				^ true ]
				on: NetworkError
				do: [ (Delay forMilliseconds: 100) wait ] ].
	^ false
]

{ #category : 'requests' }
PCCoordinator >> gameMasterWithPassword: fields [

	^ database
		  gameMasterLogin: (fields at: 'login')
		  password: (fields at: 'password')
]

{ #category : 'requests' }
PCCoordinator >> giveOpenGames: aRequest [
	"Answer the same as logIn:, for a home page that has a token already, such as after a reload or at the end of a game"

	^ [
		  self
			  json: (self openGamesOf:
					   (tokens gameMasterFrom: (aRequest entity at: 'token')))
			  status: 200 ]
		  on: PCLoginRefused
		  do: [ self json: Dictionary new status: 403 ]
]

{ #category : 'pages' }
PCCoordinator >> html: aString status: aCode [

	^ (ZnResponse statusLine: (ZnStatusLine code: aCode))
		  entity: (ZnEntity html: aString);
		  yourself
]

{ #category : 'requests' }
PCCoordinator >> json: anObject status: aCode [

	^ (ZnResponse statusLine: (ZnStatusLine code: aCode))
		  entity: (ZnEntity json: (STONJSON toString: anObject));
		  yourself
]

{ #category : 'requests' }
PCCoordinator >> logIn: aRequest [
	"Check the login and password, and answer the token and the open games of the game master"

	^ [
		  self
			  json:
			  (self openGamesOf: (self gameMasterWithPassword: aRequest entity))
			  status: 200 ]
		  on: PCLoginRefused
		  do: [ self json: Dictionary new status: 403 ]
]

{ #category : 'running' }
PCCoordinator >> mapPagesOn: aDispatcher [
	"The home page has its own file, because index.html at / is the page of the players in a local game. The requests of the pages are under /app/"

	PCGameServer mapPagesAt: #(  ) on: aDispatcher.
	PCGameServer mapPage: 'home.html' at: '/' on: aDispatcher.
	PCGameServer mapPage: 'dashboard.html' at: '/data' on: aDispatcher.
	aDispatcher
		map: '/app/login'
		to: [ :request :response | mutex critical: [ self logIn: request ] ];
		map: '/app/open-games' to: [ :request :response |
			mutex critical: [ self giveOpenGames: request ] ];
		map: '/app/games'
		to: [ :request :response |
			mutex critical: [ self createGame: request ] ]
]

{ #category : 'games' }
PCCoordinator >> newCode [
	"Answer a code of 4 characters, easy to read and type, that no game ever had. It starts with a letter, so that it is never the number of a game of the original app. Without vowels, it does not make words"

	| letters code |
	letters := 'bcdfghjkmnpqrstvwxyz'.
	[
		code := letters atRandom asString
		        ,
		        ((String new: 3) collect: [ :each |
			         (letters , '23456789') atRandom ]).
		database hasGameCode: code ] whileTrue.
	^ code
]

{ #category : 'requests' }
PCCoordinator >> openGamesOf: aGameMaster [
	"Answer what the home page shows to a logged-in game master: a new token, and the games they can continue with the addresses of their pages"

	| token |
	token := tokens tokenFor: aGameMaster.
	^ {
		  ('login' -> aGameMaster login).
		  ('token' -> token).
		  ('games'
		   -> ((database openGamesFor: aGameMaster) collect: [ :each |
					    | identity |
					    identity := {
						                each second.
						                each fourth.
						                each fifth }.
					    {
						    ('code' -> each first).
						    ('organisation' -> each second).
						    ('description' -> each third).
						    ('creator' -> each sixth).
						    ('isTest' -> (each at: 7)).
						    ('gameMasterPage' -> (self
							      address: 'host'
							      ofGame: each first
							      token: token
							      identity: identity)).
						    ('backstage' -> (self
							      address: 'backstage'
							      ofGame: each first
							      token: token
							      identity: identity)).
						    ('projection' -> (self
							      address: 'projection'
							      ofGame: each first
							      token: token
							      identity: identity)) } asDictionary ])) } asDictionary
]

{ #category : 'accessing' }
PCCoordinator >> ports [

	^ ports
]

{ #category : 'pages' }
PCCoordinator >> redirectFromGameAddress: aRequest [
	"Apache passes on to me the address of a game that is not running. A game of the original app, given by its number, and a game that is over go to their results; any other address goes to the home page, which then says that no game has this code"

	| name |
	name := aRequest uri segments first asLowercase.
	^ ZnResponse redirect: ((name isAllDigits or: [
			    mutex critical: [ database hasGameCode: name ] ])
			   ifTrue: [ '/data/' , name ]
			   ifFalse: [ '/?code=' , name urlEncoded ])
]

{ #category : 'accessing' }
PCCoordinator >> release [

	^ release
]

{ #category : 'games' }
PCCoordinator >> runningGames [
	"Answer the port of each game whose settings file is in my folder, by code. A game deletes its file when it closes"

	^ ((folder files select: [ :each |
		    each extension = 'ston' and: [
			    (each basename occurrencesOf: $.) = 1 ] ]) collect: [ :each |
			   each basenameWithoutExtension
			   -> ((STON fromString: each contents) at: 'port') ]) asDictionary
]

{ #category : 'initialization' }
PCCoordinator >> setEnvironment: anEnvironment folder: aFolder launcher: aLauncher [

	database := PCDatabase url:
		            (anEnvironment at: 'PLANETC_DATABASE_URL').
	tokens := PCLoginToken secret:
		          (anEnvironment at: 'PLANETC_TOKEN_SECRET') utf8Encoded.
	release := anEnvironment at: 'PLANETC_RELEASE'.
	backups := (anEnvironment at: 'PLANETC_BACKUPS_FOLDER')
		           asFileReference.
	address := anEnvironment at: 'PLANETC_ADDRESS'.
	folder := aFolder.
	launcher := aLauncher.
	ports := 8100 to: 8199.
	mutex := Mutex new.
	startedAt := DateAndTime now
]

{ #category : 'requests' }
PCCoordinator >> showStatus: aRequest [
	"Answer the status page of the server to a logged-in game master. The home page posts the token; the form of the page asks for a full test. Without a token, it has its own login form, because it must work when the home page doesn't"

	| page isLogin gameMaster status |
	page := PCStatusPage release: release.
	isLogin := aRequest method = #POST and: [
		           aRequest entity includesField: 'password' ].
	gameMaster := [
		              isLogin
			              ifTrue: [
			              self gameMasterWithPassword: aRequest entity ]
			              ifFalse: [
			              tokens gameMasterFrom: (self tokenOf: aRequest) ] ]
		              on: PCLoginRefused
		              do: [
				              ^ self
					                html: (page loginPage: (isLogin
								                  ifTrue: [ 'Wrong login or password.' ]
								                  ifFalse: [ 'Please log in.' ]))
					                status: 403 ].
	status := PCServerStatus of: self.
	(aRequest method = #POST and: [
		 aRequest entity includesField: 'test' ]) ifTrue: [
		status runFullTestBy: gameMaster ].
	^ self
		  html: (page pageOf: status token: (tokens tokenFor: gameMaster))
		  status: 200
]

{ #category : 'requests' }
PCCoordinator >> speed: aRequest [
	"Answer 100 KB to a logged-in game master. The browser check of the status page downloads them many times to measure the speed. A larger answer would keep my process busy while a slow browser downloads it, because the socket of Pharo tries again without waiting when its buffer is full"

	[ tokens gameMasterFrom: (self tokenOf: aRequest) ]
		on: PCLoginRefused
		do: [ ^ self json: Dictionary new status: 403 ].
	^ ZnResponse ok: (ZnEntity bytes: (ByteArray new: 100000))
]

{ #category : 'games' }
PCCoordinator >> startGameOf: aGameMaster with: fields [
	"Store a new game, write its settings, start its process and wait until it answers. Answer its code, or an empty string if it did not answer. isTest comes from the form as true or 'true'"

	| code port id |
	code := self newCode.
	port := self freePort.
	id := database
		      createGame: code
		      by: aGameMaster
		      release: release
		      with: fields.
	folder / (code , '.ston') writeStreamDo: [ :stream |
			STON
				put: {
						('gameId' -> id).
						('port' -> port).
						('creator' -> aGameMaster login).
						('isTest' -> ((fields at: 'isTest') asString = 'true')) }
						asDictionary
				onStream: stream ].
	self writeMap.
	launcher start: code.
	^ (self gameAnswersOn: port)
		  ifTrue: [ code ]
		  ifFalse: [ '' ]
]

{ #category : 'games' }
PCCoordinator >> startGamesLeftRunning [
	"Start every game that still has its settings file: it was stopped without being closed, such as by a restart of the server, and continues from its own file. Starting a game that runs does nothing"

	self runningGames keysDo: [ :code |
			[ launcher start: code ]
				on: Error
				do: [ :e |
						Transcript crShow:
							'Game ' , code , ' not started again: ' , e messageText ] ]
]

{ #category : 'running' }
PCCoordinator >> startOn: aPortNumber [
	"Serve the home page and its requests on the local address, where Apache passes the requests on, and start again the games left running. One request at a time, except the browser check: the database connection is shared, and two new games must not take the same port"

	| dispatcher |
	dispatcher := ZnDispatcherDelegate new.
	self mapPagesOn: dispatcher.
	dispatcher
		map: '/status'
		to: [ :request :response |
			mutex critical: [ self showStatus: request ] ];
		map: '/app/echo' to: [ :request :response | self echo: request ];
		map: '/app/speed' to: [ :request :response | self speed: request ].
	server := (ZnServer on: aPortNumber)
		          bindingAddress: NetNameResolver loopBackAddress;
		          delegate: (ZnValueDelegate with: [ :request |
					           self answer: request with: dispatcher ]);
		          start;
		          yourself.
	self startGamesLeftRunning
]

{ #category : 'accessing' }
PCCoordinator >> startedAt [

	^ startedAt
]

{ #category : 'running' }
PCCoordinator >> stop [

	server stop.
	database close
]

{ #category : 'requests' }
PCCoordinator >> tokenOf: aRequest [
	"A form posts the token. A request from a script sends it in its header, so that it never reaches the logs of the web server"

	^ aRequest method = #POST
		  ifTrue: [ aRequest entity at: 'token' ifAbsent: [ '' ] ]
		  ifFalse: [
				  ((aRequest headers at: 'Authorization' ifAbsent: [ '' ])
					   copyReplaceAll: 'Bearer '
					   with: '') trimBoth ]
]

{ #category : 'accessing' }
PCCoordinator >> tokens [

	^ tokens
]

{ #category : 'games' }
PCCoordinator >> writeMap [
	"Write the code and port of each running game, one per line, for the RewriteMap of Apache"

	(folder / 'games.map')
		ensureDelete;
		writeStreamDo: [ :stream |
				self runningGames keysAndValuesDo: [ :code :port |
							stream
								nextPutAll: code;
								space;
								print: port;
								lf ] ]
]
