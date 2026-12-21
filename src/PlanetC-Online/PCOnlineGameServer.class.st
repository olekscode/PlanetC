"
I am the game server of one game of Planet C online. I serve the same pages as `PCGameServer`, but only Apache may reach me, and only the creator of the game or an administrator may act as its game master.

## Responsibility:

- I listen on the local address only, on the port the coordinator chose, and fail if it is busy rather than take another one.
- I refuse a page that connects as the game master or the projection unless its first message holds the login token of the creator of the game or of an administrator, under `loginToken`. I read the token myself and never ask the database. The pages themselves are open to anyone: without the token they can do nothing. With the token, the newest computer takes over from an older one.
- I know how long the game has been idle: since a page joined it or sent something other than a ping or the request for the list of players that the game master page sends every 2 seconds.
- I let the game master page close the game (`gmClose`): I run what `PCGameProcess` gave me for it, in its own process. With `keep` true, a test game is first made a normal game, so that its data stays. I tell the game master page whether the game is a test, in `gmAccepted`.
- I tell `PCGameProcess` when the game changed: after each message other than a ping, and after each step of the game, so that it writes the game to its file.

## Collaborators:

- `PCLoginToken` reads the login token.
- `CMGameClient` gives the first message of each page (`handshake`).
- `PCGameProcess` creates me and closes the game when I have been idle too long, or when the game master asks.

## Public API and Key Messages

- `PCOnlineGameServer tokens:creator:` creates me, with the tokens shared with the coordinator and the login of the creator of the game.
- `startOn:` and `stop`, as for `PCGameServer`.
- `idleTime` answers how long nobody used the game, as a `Duration`.
- `whenAskedToCloseDo:` sets what closes the game when the game master asks.
- `whenChangedDo:` sets what runs after the game changed.
- `tokens:` sets the login tokens again, for a game read back from its file.

```
| game |
game := PCGame new.
game cormasModel: PCModel new.
game activeInitSelector: #init.
game server: (PCOnlineGameServer
	tokens: (PCLoginToken secret: 'secret' asByteArray)
	creator: 'pierre.bommel').
game server startOn: 8741.
game server stop
```

## Internal Representation

- `tokens`: a `PCLoginToken`.
- `creator`: the login of the game master who created the game.
- `lastActivity`: a `DateAndTime`.
- `closeAction` and `changeAction`: blocks.
"
Class {
	#name : 'PCOnlineGameServer',
	#superclass : 'PCGameServer',
	#instVars : [
		'creator',
		'lastActivity',
		'tokens',
		'closeAction',
		'changeAction'
	],
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'instance creation' }
PCOnlineGameServer class >> tokens: aLoginToken creator: aLogin [

	^ self new setTokens: aLoginToken creator: aLogin
]

{ #category : 'closing' }
PCOnlineGameServer >> acceptedMessage [
	"The game master page also learns whether the game is a test, whose data is deleted when it closes"

	^ super acceptedMessage
		  at: 'isTest' put: game recorder isTest;
		  yourself
]

{ #category : 'testing' }
PCOnlineGameServer >> allowsGameMaster: aClient [
	"Whether the login token that a page sent in its first message is the one of the creator of the game or of an administrator"

	| gameMaster |
	gameMaster := [
		              tokens gameMasterFrom:
			              (aClient handshake at: 'loginToken' ifAbsent: [ '' ]) ]
		              on: PCLoginRefused
		              do: [ ^ false ].
	^ gameMaster isAdmin or: [ gameMaster login = creator ]
]

{ #category : 'testing' }
PCOnlineGameServer >> client: newClient canReplace: oldClient [
	"The game master continues on the newest computer. Their login token was checked before"

	^ (super client: newClient canReplace: oldClient) or: [
		  self isGameMasterOrProjection: newClient ]
]

{ #category : 'activity' }
PCOnlineGameServer >> clientRegistered: aClient [

	lastActivity := DateAndTime now.
	super clientRegistered: aClient
]

{ #category : 'closing' }
PCOnlineGameServer >> closeGame [
	"Close the game as a forgotten one closes, in its own process, because it waits until everything is saved"

	closeAction
		forkAt: Processor userBackgroundPriority
		named: 'Planet C game closed by its game master'.
	^ 'closing'
]

{ #category : 'closing' }
PCOnlineGameServer >> handleGameMasterRequest: aDictionary from: aClient [
	"gmClose may ask to keep a test game as a normal game, before it closes"

	((aDictionary at: 'type') = 'gmClose' and: [
			 (self accepts: 'gmClose' from: aClient) and: [
				 (aDictionary at: 'keep' ifAbsent: [ false ]) = true ] ]) ifTrue: [
		game recorder keepGame ].
	^ super handleGameMasterRequest: aDictionary from: aClient
]

{ #category : 'activity' }
PCOnlineGameServer >> idleTime [
	"How long ago a page joined the game or sent something other than a ping"

	^ DateAndTime now - lastActivity
]

{ #category : 'initialization' }
PCOnlineGameServer >> initialize [

	super initialize.
	lastActivity := DateAndTime now.
	closeAction := [ ].
	changeAction := [ ]
]

{ #category : 'testing' }
PCOnlineGameServer >> isGameMasterOrProjection: aClient [

	^ (self gameMasterPages includes: aClient name) or: [
		  self isProjection: aClient ]
]

{ #category : 'activity' }
PCOnlineGameServer >> publishState [
	"The game sends its state after each of its steps, also at the end of a turn"

	super publishState.
	changeAction value
]

{ #category : 'activity' }
PCOnlineGameServer >> receive: aDictionary from: aClient [
	"Pings, and the list of players that the game master page asks for every 2 seconds, only read: they are not activity, so a page left open does not keep a forgotten game alive, and they change nothing to write"

	(#( 'ping' 'gmPlayers' ) includes:
		 (aDictionary at: 'type' ifAbsent: [ '' ])) ifTrue: [
		^ super receive: aDictionary from: aClient ].
	lastActivity := DateAndTime now.
	super receive: aDictionary from: aClient.
	changeAction value
]

{ #category : 'testing' }
PCOnlineGameServer >> refuses: aClient [
	"Only the creator of the game or an administrator may connect as the game master or the projection"

	^ (super refuses: aClient) or: [
			  (self isGameMasterOrProjection: aClient) and: [
				  (self allowsGameMaster: aClient) not ] ]
]

{ #category : 'initialization' }
PCOnlineGameServer >> setTokens: aLoginToken creator: aLogin [

	tokens := aLoginToken.
	creator := aLogin
]

{ #category : 'accessing' }
PCOnlineGameServer >> startZincFrom: aPortNumber [
	"Listen on the local address only, where Apache passes the requests on, and on this port only, which the coordinator chose for this game"

	(ZnNetworkingUtils
		 serverSocketOn: aPortNumber
		 interface: NetNameResolver loopBackAddress) destroy.
	^ (ZnServer on: aPortNumber)
		  bindingAddress: NetNameResolver loopBackAddress;
		  start;
		  yourself
]

{ #category : 'initialization' }
PCOnlineGameServer >> tokens: aLoginToken [
	"Set the login tokens again, after the game was read back from its file without them"

	tokens := aLoginToken
]

{ #category : 'closing' }
PCOnlineGameServer >> whenAskedToCloseDo: aBlock [
	"Run aBlock when the game master closes the game"

	closeAction := aBlock
]

{ #category : 'activity' }
PCOnlineGameServer >> whenChangedDo: aBlock [
	"Run aBlock after a page sent something other than a ping, and after each step of the game"

	changeAction := aBlock
]
