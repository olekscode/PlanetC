"
I am one game of Planet C online, run in its own Pharo process on the server. The coordinator writes my settings file and asks systemd to start me with `PCGameCommandLineHandler`.

## Responsibility:

- I set up a game from my settings file and the environment: its `PCOnlineGameServer`, and its `PCDatabaseRecorder` saving through a `PCDatabaseSaver`. When the file of the game exists, I continue the game it holds, which an earlier process of the game wrote before it crashed or was stopped, and I start again a turn that was open, with its full time.
- I start the game server and the saving, and I stop them. I write the whole game to its file (`K7M2.fuel`, a Fuel snapshot) each time it changes.
- I close a forgotten game, after 24 hours without activity, or a game whose game master asks for it: I mark it closed in the database, or delete it with all its data if it is a test game (its settings file says `isTest`), wait until everything is saved, delete my settings file and the file of the game so that the coordinator forgets the game, tell its pages that it is over, stop serving it, and tell whoever started me.

## Collaborators:

- `PCGame` and `PCModel` are the game itself.
- `PCOnlineGameServer` serves the game and knows how long it has been idle.
- `PCDatabaseRecorder` saves the game and marks it closed, through a `PCDatabaseSaver` whose file is next to my settings file.
- `PCGameCommandLineHandler` starts me and quits the image when I close.

## Public API and Key Messages

- `PCGameProcess fromFile:environment:` creates me. The file is a STON dictionary with `gameId` (in the database), `port` and `creator` (a login). The environment, such as `Smalltalk os environment`, gives `PLANETC_DATABASE_URL` and `PLANETC_TOKEN_SECRET`.
- `start`, `stop`.
- `whenClosedDo:` sets what to do once I closed the game.
- `closeIfIdle` closes the game if it is forgotten. I check it every minute.

```
| file process |
file := FileSystem memory root / 'K7M2.ston'.
file writeStreamDo: [ :stream |
	STON put: { 'gameId' -> 1. 'port' -> 8741. 'creator' -> 'pierre.bommel' } asDictionary onStream: stream ].
process := PCGameProcess fromFile: file environment: {
	'PLANETC_DATABASE_URL' -> 'psql://planetc:planetc@localhost:55432/planetc_test'.
	'PLANETC_TOKEN_SECRET' -> 'secret' } asDictionary.
process start.
process stop
```

## Internal Representation

- `port`: the port the coordinator chose for the game.
- `idleLimit`: a `Duration`, 24 hours.
- `watchdog`: the process that checks every minute whether the game is forgotten.
- `whenClosed`: a block.
- `gameFile`: the file of the game, next to my settings file. `writing` guards it.

### Implementation Points

- The file of the game leaves out what a new process makes again (`leavesOut:`): connections, processes, saving, the secret of the login tokens and the simulation runner. It is read only by the release that wrote it.
- It is written to a new file, which then replaces the old one in one step, so that a crash never leaves it half written.
"
Class {
	#name : 'PCGameProcess',
	#superclass : 'Object',
	#instVars : [
		'port',
		'game',
		'recorder',
		'saver',
		'idleLimit',
		'watchdog',
		'whenClosed',
		'file',
		'gameFile',
		'writing'
	],
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'instance creation' }
PCGameProcess class >> fromFile: aFile environment: anEnvironment [
	"Create the game of a settings file, written by the coordinator, with the settings of the server from the environment"

	^ self new setFile: aFile environment: anEnvironment
]

{ #category : 'running' }
PCGameProcess >> close [
	"End the game: mark it closed in the database, and once everything is saved, delete its files so that the coordinator forgets it and no process continues it, tell its pages, and stop"

	recorder closeGame.
	saver saveAllPending.
	game server whenChangedDo: [ ].
	writing critical: [ gameFile ensureDelete ].
	file ensureDelete.
	game server tellGameClosedTo: game server clients.
	self stop.
	whenClosed value
]

{ #category : 'running' }
PCGameProcess >> closeIfIdle [
	"Close the game when nobody has used it for the idle limit"

	game server idleTime >= idleLimit ifTrue: [ self close ]
]

{ #category : 'accessing' }
PCGameProcess >> game [

	^ game
]

{ #category : 'accessing' }
PCGameProcess >> idleLimit: aDuration [

	idleLimit := aDuration
]

{ #category : 'game file' }
PCGameProcess >> leavesOut: anObject [
	"The parts of a running game that are not written to its file, because a new process makes them again: connections, processes and locks, saving, the secret of the login tokens, my own blocks (their context holds the environment), and the simulation runner, whose blocks were compiled at run time"

	((anObject isKindOf: BlockClosure) and: [
		 anObject receiver isKindOf: PCGameProcess ]) ifTrue: [ ^ true ].
	^ {
		  ZnServer.
		  ZnWebSocket.
		  Socket.
		  Process.
		  Mutex.
		  PCDatabaseSaver.
		  PCDatabase.
		  PCLoginToken.
		  PCGameProcess.
		  CMSimulationProcessRunner } anySatisfy: [ :each |
		  anObject isKindOf: each ]
]

{ #category : 'initialization' }
PCGameProcess >> newGame: aGameId by: aLogin [

	| newGame |
	newGame := PCGame new.
	newGame cormasModel: PCModel new.
	newGame activeInitSelector: #init.
	newGame recorder: (PCDatabaseRecorder new
			 gameId: aGameId;
			 yourself).
	newGame server: (PCOnlineGameServer tokens: nil creator: aLogin).
	newGame newGame.
	^ newGame
]

{ #category : 'game file' }
PCGameProcess >> readGame [
	"Read back the game that an earlier process of this game wrote, before it crashed or was stopped"

	| restored |
	restored := gameFile binaryReadStreamDo: [ :stream |
			            FLMaterializer new
				            onStream: stream;
				            materializeRoot ].
	restored initializeSimulationRunner.
	^ restored
]

{ #category : 'initialization' }
PCGameProcess >> setFile: aFile environment: anEnvironment [
	"A settings file written before games could be tests has no isTest"

	| settings tokens |
	file := aFile.
	settings := STON fromString: file contents.
	port := settings at: 'port'.
	gameFile := file parent / (file basenameWithoutExtension , '.fuel').
	writing := Mutex new.
	saver := PCDatabaseSaver
		         database:
		         (PCDatabase url: (anEnvironment at: 'PLANETC_DATABASE_URL'))
		         file:
		         file parent
		         / (file basenameWithoutExtension , '.pending.ston').
	tokens := PCLoginToken secret:
		          (anEnvironment at: 'PLANETC_TOKEN_SECRET') utf8Encoded.
	game := gameFile exists
		        ifTrue: [ self readGame ]
		        ifFalse: [
				        (self
					         newGame: (settings at: 'gameId')
					         by: (settings at: 'creator')) in: [ :newGame |
						        newGame recorder isTest:
							        (settings at: 'isTest' ifAbsent: [ false ]).
						        newGame ] ].
	recorder := game recorder.
	recorder saver: saver.
	game server
		tokens: tokens;
		whenAskedToCloseDo: [ self close ];
		whenChangedDo: [ self writeGame ].
	idleLimit := 24 hours.
	whenClosed := [ ]
]

{ #category : 'running' }
PCGameProcess >> start [
	"Serve the game, new or read back from its file, then start the saving, a turn that was open, and the check of a forgotten game"

	game server serveOn: port.
	saver start.
	self writeGame.
	game resumeTurn.
	watchdog := [
		            [
			            (Delay forSeconds: 60) wait.
			            self closeIfIdle ] repeat ]
		            forkAt: Processor userBackgroundPriority
		            named: 'Planet C forgotten game check'
]

{ #category : 'running' }
PCGameProcess >> stop [

	game server stop.
	saver stop.
	watchdog == Processor activeProcess ifFalse: [ watchdog terminate ]
]

{ #category : 'accessing' }
PCGameProcess >> whenClosedDo: aBlock [
	"Run aBlock after the game closed itself"

	whenClosed := aBlock
]

{ #category : 'game file' }
PCGameProcess >> writeGame [
	"Write the whole game to its file, so that a new process of this game continues from there. The file is replaced in one step: it is never half written. A failure is shown, and the game goes on"

	[
		writing critical: [
				| newFile |
				newFile := gameFile parent / (gameFile basename , '.new').
				newFile ensureDelete.
				newFile binaryWriteStreamDo: [ :stream |
						FLSerializer new
							when: [ :each | self leavesOut: each ]
							substituteBy: [ :each |
									(each isKindOf: Mutex)
										ifTrue: [ Mutex new ]
										ifFalse: [ nil ] ];
							onStream: stream;
							object: game;
							serialize ].
				(File rename: newFile fullName to: gameFile fullName) ifNil: [
					self error: 'could not replace ' , gameFile fullName ] ] ]
		on: Error
		do: [ :e |
			Transcript crShow: 'PlanetC game not written: ' , e messageText ]
]
