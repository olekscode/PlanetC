"
I am one game of Planet C online, run in its own Pharo process on the server. The coordinator writes my settings file and asks systemd to start me with `PCGameCommandLineHandler`.

## Responsibility:

- I set up a game from my settings file and the environment: its `PCOnlineGameServer`, and its `PCDatabaseRecorder` saving through a `PCDatabaseSaver`.
- I start the game server and the saving, and I stop them.
- I close a forgotten game, after 24 hours without activity, or a game whose game master asks for it: I stop serving it, mark it closed in the database, delete my settings file so that the coordinator forgets the game, and tell whoever started me.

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

### Implementation Points

- If the database is down when a forgotten game closes, marking it closed stays in the file of the saver, which nothing takes up yet.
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
		'file'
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
	"End a forgotten game: stop serving it, mark it closed in the database, delete its settings so that the coordinator forgets it, and stop"

	game server stop.
	recorder closeGame.
	saver savePending.
	file ensureDelete.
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

{ #category : 'initialization' }
PCGameProcess >> setFile: aFile environment: anEnvironment [

	| settings |
	file := aFile.
	settings := STON fromString: file contents.
	port := settings at: 'port'.
	saver := PCDatabaseSaver
		         database:
		         (PCDatabase url: (anEnvironment at: 'PLANETC_DATABASE_URL'))
		         file:
		         file parent
		         / (file basenameWithoutExtension , '.pending.ston').
	recorder := PCDatabaseRecorder new
		            saver: saver;
		            gameId: (settings at: 'gameId');
		            yourself.
	game := PCGame new.
	game cormasModel: PCModel new.
	game activeInitSelector: #init.
	game recorder: recorder.
	game server: (PCOnlineGameServer
			 tokens: (PCLoginToken secret:
					  (anEnvironment at: 'PLANETC_TOKEN_SECRET') utf8Encoded)
			 creator: (settings at: 'creator')).
	game server whenAskedToCloseDo: [ self close ].
	idleLimit := 24 hours.
	whenClosed := [ ]
]

{ #category : 'running' }
PCGameProcess >> start [
	"Start the game server, then the saving of the data and the check of a forgotten game"

	game server startOn: port.
	saver start.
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
