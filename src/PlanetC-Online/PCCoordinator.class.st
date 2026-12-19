"
I am the home page of Planet C online, where game masters log in, create a game and continue the games they left. I start each game in its own process and tell Apache where it listens.

## Responsibility:

- I serve the home page from the pages folder (`PCGameServer class>>pagesFolder:`) at `/home`, and answer its requests with JSON: `/login` and `/open-games` give a token and the open games of the game master (all of them for an administrator), `/games` creates a game and gives the address of its page. Without the pages folder, I serve plain HTML forms instead.
- I show the status of the server to any logged-in game master, at `/status`, and run a full test when its form is sent. This page is plain HTML with its own login form, so that it works when the pages folder is broken. At `/echo` I send back the messages of the WebSocket of the browser check, for a logged-in game master.
- I create a game: I store it in the database with a new code, choose a free port, write its settings file, start it through my launcher and wait until it answers. The address of its page has the token after the `#`.
- I write `games.map`, the code and port of each running game, which Apache reads as a `RewriteMap` to pass `/g/<code>/` on to the game.

## Collaborators:

- `PCDatabase` checks passwords, stores the games and lists the open ones.
- `PCLoginToken` makes the token that the game master page sends to its game.
- A launcher starts a game from its code: `PCSystemdLauncher` on the server, `PCGameLauncherMock` in tests.
- `PCGameProcess` reads the settings file I write, and deletes it when the game closes, so that I forget it.
- `PCServerStatus` checks the server for my status page, and `PCFullTest` plays a test game through me.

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

{ #category : 'accessing' }
PCCoordinator >> backups [

	^ backups
]

{ #category : 'pages' }
PCCoordinator >> browserCheckScript [
	"Send a message every 2 seconds on the WebSocket of /echo for a minute, and tell whether every one came back"

	^ '<script>
function checkBrowser(button) {
  const out = document.getElementById("browser");
  const url = new URL("echo?token=" + encodeURIComponent(button.dataset.token), location.href);
  url.protocol = url.protocol === "https:" ? "wss:" : "ws:";
  let opened = false, done = false, sent = 0, answered = 0, timer;
  const end = (text) => {
    if (done) return;
    done = true;
    clearInterval(timer);
    ws.close();
    button.disabled = false;
    out.textContent = text;
  };
  button.disabled = true;
  out.textContent = "Checking...";
  const ws = new WebSocket(url);
  ws.onopen = () => {
    opened = true;
    timer = setInterval(() => {
      if (sent === 30) {
        end(answered === sent
          ? "✓ The connection stayed open for one minute and all " + sent + " messages came back."
          : "✗ Only " + answered + " of " + sent + " messages came back.");
        return;
      }
      sent++;
      ws.send("ping " + sent);
      out.textContent = "Checking... " + answered + " of " + sent + " messages came back.";
    }, 2000);
  };
  ws.onmessage = () => { answered++; };
  ws.onclose = () => end(opened
    ? "✗ The connection closed after about " + (sent * 2) + " seconds."
    : "✗ This browser could not open a connection to the server.");
}
</script>'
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
				    address: 'gm'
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
	"Open the WebSocket of the browser check of the status page, for a logged-in game master. It sends back each message, for at most two minutes, until the browser leaves"

	[
		tokens gameMasterFrom:
			(aRequest uri queryAt: 'token' ifAbsent: [ '' ]) ]
		on: PCLoginRefused
		do: [
		^ self page: (self loginForm: 'Please log in again.') status: 403 ].
	^ (ZnWebSocketDelegate handler: [ :webSocket |
			   | until |
			   until := DateAndTime now + 2 minutes.
			   [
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

{ #category : 'old pages' }
PCCoordinator >> gamesPageOf: aGameMaster [
	"The games the game master can continue, the form to create a new one, and a link to the status of the server. The token in the links and the form keeps them logged in"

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
<button type="submit">Create the game</button></form>
<p class="small"><a href="status?token=';
				  nextPutAll: token urlEncoded;
				  nextPutAll: '">Status of the server</a></p>' ]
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

{ #category : 'pages' }
PCCoordinator >> loginForm [

	^ self loginForm: ''
]

{ #category : 'pages' }
PCCoordinator >> loginForm: aMessage [

	^ self loginForm: aMessage sentTo: 'login'
]

{ #category : 'pages' }
PCCoordinator >> loginForm: aMessage sentTo: aPath [

	^ String streamContents: [ :stream |
			  stream
				  nextPutAll: '<form method="post" action="';
				  nextPutAll: aPath;
				  nextPutAll: '">
<label>Login <input name="login" required autocomplete="username" autocapitalize="none"></label>
<label>Password <input name="password" type="password" required autocomplete="current-password"></label>
<button type="submit">Log in</button></form><p class="error">';
				  nextPutAll: aMessage asHTMLString;
				  nextPutAll: '</p>' ]
]

{ #category : 'old pages' }
PCCoordinator >> mapOldPagesOn: aDispatcher [
	"The plain forms, for a server that does not have the pages folder"

	aDispatcher
		map: '/'
		to: [ :request :response | self page: self loginForm status: 200 ];
		map: '/login'
		to: [ :request :response |
			mutex critical: [ self oldLogIn: request ] ];
		map: '/games' to: [ :request :response |
			mutex critical: [ self oldCreateGame: request ] ]
]

{ #category : 'running' }
PCCoordinator >> mapPagesOn: aDispatcher [
	"The home page has its own path, because the page at / is the one of the players in a local game"

	PCGameServer mapPagesAt: #( '/home' ) on: aDispatcher.
	aDispatcher
		map: '/' to: [ :request :response | ZnResponse redirect: 'home' ];
		map: '/login'
		to: [ :request :response | mutex critical: [ self logIn: request ] ];
		map: '/open-games' to: [ :request :response |
			mutex critical: [ self giveOpenGames: request ] ];
		map: '/games'
		to: [ :request :response |
			mutex critical: [ self createGame: request ] ]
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

{ #category : 'old pages' }
PCCoordinator >> oldCreateGame: aRequest [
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

{ #category : 'old pages' }
PCCoordinator >> oldLogIn: aRequest [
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
						    ('gameMasterPage' -> (self
							      address: 'gm'
							      ofGame: each first
							      token: token
							      identity: identity)).
						    ('projection' -> (self
							      address: 'projection'
							      ofGame: each first
							      token: token
							      identity: identity)) } asDictionary ])) } asDictionary
]

{ #category : 'pages' }
PCCoordinator >> page: aBody status: aCode [

	^ (ZnResponse statusLine: (ZnStatusLine code: aCode))
		  entity: (ZnEntity html:
					   '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Planet C</title><style>
body { font-family: system-ui, sans-serif; max-width: 34rem; margin: 2rem auto; padding: 0 1rem; color: #1d2b1f; }
h1 { color: #2e6b34; } label { display: block; margin: .8rem 0; } input, select, button { display: block; width: 100%; padding: .5rem; margin-top: .3rem; font-size: 1rem; box-sizing: border-box; }
button { background: #2e6b34; color: white; border: 0; border-radius: .3rem; margin-top: 1rem; cursor: pointer; }
li { margin: .8rem 0; } pre { white-space: pre-wrap; } .result { border: 2px solid; border-radius: .5rem; padding: 0 1rem; margin-bottom: 1.5rem; } .error { color: #a12a2a; } .small { color: #666; font-size: .9rem; }
</style></head><body><h1>Planet C</h1>' , aBody , '</body></html>');
		  yourself
]

{ #category : 'accessing' }
PCCoordinator >> ports [

	^ ports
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
	"Answer the status page of the server to a logged-in game master. Its form asks for a full test first. Without a token, it has its own login form, because it must work when the home page doesn't"

	| isLogin gameMaster status |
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
					                page: (self
							                 loginForm: (isLogin
									                  ifTrue: [ 'Wrong login or password.' ]
									                  ifFalse: [ 'Please log in.' ])
							                 sentTo: 'status')
					                status: 403 ].
	status := PCServerStatus of: self.
	(aRequest method = #POST and: [ isLogin not ]) ifTrue: [
		status runFullTestBy: gameMaster ].
	^ self
		  page:
		  (self statusPageOf: status token: (tokens tokenFor: gameMaster))
		  status: 200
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
	PCGameServer pagesFolder
		ifNil: [ self mapOldPagesOn: dispatcher ]
		ifNotNil: [ self mapPagesOn: dispatcher ].
	dispatcher
		map: '/status'
		to: [ :request :response |
			mutex critical: [ self showStatus: request ] ];
		map: '/echo' to: [ :request :response | self echo: request ].
	server := (ZnServer on: aPortNumber)
		          bindingAddress: NetNameResolver loopBackAddress;
		          delegate: dispatcher;
		          start;
		          yourself.
	self startGamesLeftRunning
]

{ #category : 'accessing' }
PCCoordinator >> startedAt [

	^ startedAt
]

{ #category : 'pages' }
PCCoordinator >> statusPageOf: aStatus token: aToken [
	"The result of a full test if one was just run, the checks of the server in plain words, the forms of the full test and of the check of this browser, then the technical record with a button that copies the whole report"

	^ String streamContents: [ :stream |
			  aStatus hasFullTest ifTrue: [
					  stream
						  nextPutAll: (aStatus fullTest isOk
								   ifTrue: [
									   '<div class="result"><h2>✓ The full test passed</h2><p>' ]
								   ifFalse: [
									   '<div class="result error"><h2>✗ The full test failed</h2><p>' ]);
						  nextPutAll: aStatus fullTest explanation asHTMLString;
						  nextPutAll: '.</p><p class="small">Run at ';
						  nextPutAll:
							  (aStatus fullTestTime printString copyFrom: 12 to: 19);
						  nextPutAll: '</p></div>' ].
			  stream nextPutAll: (aStatus isReady
					   ifTrue: [ '<h2>Everything is ready for a game</h2>' ]
					   ifFalse: [ '<h2 class="error">There is a problem</h2>' ]).
			  stream nextPutAll: '<ul>'.
			  aStatus checks do: [ :each |
					  stream
						  nextPutAll: (each isOk
								   ifTrue: [ '<li>✓ <b>' ]
								   ifFalse: [ '<li class="error">✗ <b>' ]);
						  nextPutAll: each name asHTMLString;
						  nextPutAll: '</b><br>';
						  nextPutAll: each explanation asHTMLString;
						  nextPutAll: '</li>' ].
			  stream
				  nextPutAll:
					  '</ul><form method="post" action="status" onsubmit="const button = this.querySelector(''button''); button.disabled = true; button.textContent = ''Running the full test...''"><input type="hidden" name="token" value="';
				  nextPutAll: aToken asHTMLString;
				  nextPutAll:
					  '"><button type="submit">Run a full test</button></form><p class="small">Plays round 1 of a test game with pretend players, then deletes it. About 10 seconds.</p><h2>This browser</h2><button type="button" data-token="';
				  nextPutAll: aToken asHTMLString;
				  nextPutAll:
					  '" onclick="checkBrowser(this)">Check this browser</button><p id="browser" class="small">Keeps a connection to the server open for one minute, as a game does. Run it on the Wi-Fi of the venue.</p>';
				  nextPutAll: self browserCheckScript;
				  nextPutAll:
					  '<h2>Technical record</h2><button type="button" onclick="navigator.clipboard.writeText(document.getElementById(''report'').textContent).then(() => { this.textContent = ''Copied'' })">Copy report</button><pre id="report" class="small">';
				  nextPutAll: aStatus report asHTMLString;
				  nextPutAll: '</pre>' ]
]

{ #category : 'running' }
PCCoordinator >> stop [

	server stop.
	database close
]

{ #category : 'requests' }
PCCoordinator >> tokenOf: aRequest [

	^ aRequest method = #POST
		  ifTrue: [ aRequest entity at: 'token' ifAbsent: [ '' ] ]
		  ifFalse: [ aRequest uri queryAt: 'token' ifAbsent: [ '' ] ]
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
