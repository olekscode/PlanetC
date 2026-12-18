"
I am the home page of Planet C online, where game masters log in, create a game and continue the games they left. I start each game in its own process and tell Apache where it listens.

## Responsibility:

- I serve plain HTML forms, with no JavaScript and nothing kept in the browser: the login, then the open games of the game master (all of them for an administrator) and the form of a new game. The login token is in the links and in a hidden field of the form.
- I create a game: I store it in the database with a new code, choose a free port, write its settings file, start it through my launcher and wait until it answers. Then I send the game master to its page, with the token after the `#` of the address.
- I write `games.map`, the code and port of each running game, which Apache reads as a `RewriteMap` to pass `/g/<code>/` on to the game.

## Collaborators:

- `PCDatabase` checks passwords, stores the games and lists the open ones.
- `PCLoginToken` makes the token that the game master page sends to its game.
- A launcher starts a game from its code: `PCSystemdLauncher` on the server, `PCGameLauncherMock` in tests.
- `PCGameProcess` reads the settings file I write, and deletes it when the game closes, so that I forget it.

## Public API and Key Messages

- `PCCoordinator environment:folder:launcher:` creates me. The environment gives `PLANETC_DATABASE_URL`, `PLANETC_TOKEN_SECRET` and `PLANETC_RELEASE` (the name of the running release in the `releases` table). The folder holds the settings files and `games.map`.
- `startOn:` serves my pages on a local port, `stop` ends it.

```
| environment folder launcher coordinator |
environment := {
	'PLANETC_DATABASE_URL' -> 'psql://planetc:planetc@localhost:55432/planetc_test'.
	'PLANETC_TOKEN_SECRET' -> 'secret'.
	'PLANETC_RELEASE' -> 'test' } asDictionary.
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
		'mutex'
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

{ #category : 'pages' }
PCCoordinator >> address: aPage ofGame: aCode token: aToken identity: anArray [
	"Answer the address of the game master page or the projection of a game, relative to my pages. After the #, which the browser keeps to itself, it gives the page the login token and what it shows of the game: organisation, type of business, public or professional"

	^ String streamContents: [ :stream |
			  stream
				  nextPutAll: 'g/';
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

{ #category : 'requests' }
PCCoordinator >> createGame: aRequest [
	"Create the game of the form, start it and send the game master to its page"

	| fields gameMaster code |
	aRequest method = #POST ifFalse: [
		^ self page: self loginForm status: 200 ].
	fields := aRequest entity.
	gameMaster := [ tokens gameMasterFrom: (fields at: 'token') ]
		              on: PCLoginRefused
		              do: [
		              ^ self
			                page: (self loginForm: 'Please log in again.')
			                status: 403 ].
	code := self startGameOf: gameMaster with: fields.
	code ifEmpty: [
			^ self
				  page: (self loginForm:
						   'The game could not start. Please log in and try again.')
				  status: 503 ].
	^ (ZnResponse statusLine: ZnStatusLine seeOther)
		  setLocation: (self
				   address: 'gm'
				   ofGame: code
				   token: (fields at: 'token')
				   identity: {
						   (fields at: 'organisation').
						   (fields at: 'businessType').
						   (fields at: 'gameType') });
		  yourself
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

{ #category : 'pages' }
PCCoordinator >> gamesPageOf: aGameMaster [
	"The games the game master can continue, and the form to create a new one. The token in the links and the form keeps them logged in"

	| token games |
	token := tokens tokenFor: aGameMaster.
	games := database openGamesFor: aGameMaster.
	^ String streamContents: [ :stream |
			  games ifNotEmpty: [
					  stream nextPutAll: '<h2>Continue your game</h2><ul>'.
					  games do: [ :each |
							  | identity |
							  identity := {
								              each second.
								              each fourth.
								              each fifth }.
							  stream
								  nextPutAll: '<li><b>';
								  nextPutAll: each second asHTMLString;
								  nextPutAll: '</b> ';
								  nextPutAll: each third asHTMLString;
								  nextPutAll: ' <span class="small">';
								  nextPutAll: each first;
								  nextPutAll: (each sixth = aGameMaster login
										   ifTrue: [ '' ]
										   ifFalse: [ ', ' , each sixth asHTMLString ]);
								  nextPutAll: '</span><br><a href="';
								  nextPutAll: (self
										   address: 'gm'
										   ofGame: each first
										   token: token
										   identity: identity);
								  nextPutAll: '">Game master page</a> · <a href="';
								  nextPutAll: (self
										   address: 'projection'
										   ofGame: each first
										   token: token
										   identity: identity);
								  nextPutAll: '" target="_blank">Projection</a></li>' ].
					  stream nextPutAll: '</ul>' ].
			  stream
				  nextPutAll:
					  '<h2>New game</h2><form method="post" action="games"><input type="hidden" name="token" value="';
				  nextPutAll: token;
				  nextPutAll: '">
<label>Organization <input name="organisation" required minlength="3" maxlength="60" autocomplete="organization"></label>
<label>Description <input name="description" maxlength="200"></label>
<label>Type of business <select name="businessType" required><option value="">Choose...</option><option>Education</option><option>Private company</option><option>General public</option><option>Officials</option><option>Others</option><option>Test</option></select></label>
<label>Public or professional <select name="gameType" required><option value="">Choose...</option><option>Public</option><option>Professional</option></select></label>
<button type="submit">Create the game</button></form>' ]
]

{ #category : 'requests' }
PCCoordinator >> logIn: aRequest [
	"Check the login and password of the form, and answer the page of the game master's games"

	| gameMaster |
	aRequest method = #POST ifFalse: [
		^ self page: self loginForm status: 200 ].
	gameMaster := [
		              database
			              gameMasterLogin: (aRequest entity at: 'login')
			              password: (aRequest entity at: 'password') ]
		              on: PCLoginRefused
		              do: [
			              ^ self
				                page: (self loginForm: 'Wrong login or password.')
				                status: 403 ].
	^ self page: (self gamesPageOf: gameMaster) status: 200
]

{ #category : 'pages' }
PCCoordinator >> loginForm [

	^ self loginForm: ''
]

{ #category : 'pages' }
PCCoordinator >> loginForm: aMessage [

	^ String streamContents: [ :stream |
			  stream nextPutAll: '<form method="post" action="login">
<label>Login <input name="login" required autocomplete="username" autocapitalize="none"></label>
<label>Password <input name="password" type="password" required autocomplete="current-password"></label>
<button type="submit">Log in</button></form><p class="error">'.
			  stream nextPutAll: aMessage asHTMLString.
			  stream nextPutAll: '</p>' ]
]

{ #category : 'games' }
PCCoordinator >> newCode [
	"Answer a code of 4 characters, easy to read and type, that no game ever had"

	| code |
	[
		code := (String new: 4) collect: [ :each |
			        'ABCDEFGHJKMNPQRSTUVWXYZ23456789' atRandom ].
		database hasGameCode: code ] whileTrue.
	^ code
]

{ #category : 'pages' }
PCCoordinator >> page: aBody status: aCode [

	^ (ZnResponse statusLine: (ZnStatusLine code: aCode))
		  entity: (ZnEntity html:
					   '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Planet C</title><style>
body { font-family: system-ui, sans-serif; max-width: 34rem; margin: 2rem auto; padding: 0 1rem; color: #1d2b1f; }
h1 { color: #2e6b34; } label { display: block; margin: .8rem 0; } input, select, button { display: block; width: 100%; padding: .5rem; margin-top: .3rem; font-size: 1rem; box-sizing: border-box; }
button { background: #2e6b34; color: white; border: 0; border-radius: .3rem; margin-top: 1rem; cursor: pointer; }
li { margin: .8rem 0; } .error { color: #a12a2a; } .small { color: #666; font-size: .9rem; }
</style></head><body><h1>Planet C</h1>' , aBody , '</body></html>');
		  yourself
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
	folder := aFolder.
	launcher := aLauncher.
	ports := 8100 to: 8199.
	mutex := Mutex new
]

{ #category : 'games' }
PCCoordinator >> startGameOf: aGameMaster with: fields [
	"Store a new game, write its settings, start its process and wait until it answers. Answer its code, or an empty string if it did not answer"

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
						('creator' -> aGameMaster login) } asDictionary
				onStream: stream ].
	self writeMap.
	launcher start: code.
	^ (self gameAnswersOn: port)
		  ifTrue: [ code ]
		  ifFalse: [ '' ]
]

{ #category : 'running' }
PCCoordinator >> startOn: aPortNumber [
	"Serve the pages of the game masters on the local address, where Apache passes the requests on. One request at a time: the database connection is shared, and two new games must not take the same port"

	| dispatcher |
	dispatcher := ZnDispatcherDelegate new.
	dispatcher
		map: '/'
		to: [ :request :response | self page: self loginForm status: 200 ];
		map: '/login'
		to: [ :request :response | mutex critical: [ self logIn: request ] ];
		map: '/games'
		to: [ :request :response |
			mutex critical: [ self createGame: request ] ].
	server := (ZnServer on: aPortNumber)
		          bindingAddress: NetNameResolver loopBackAddress;
		          delegate: dispatcher;
		          start;
		          yourself
]

{ #category : 'running' }
PCCoordinator >> stop [

	server stop.
	database close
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
