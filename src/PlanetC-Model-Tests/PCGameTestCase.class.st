"
I am the superclass of the tests that play a game of Planet C, from the lobby to the phase they need, with players who are not real phones.

## Responsibility:

- I create a game and its model, without starting a web server.
- I let players join, give them a role and start the game.
- I play the game up to a phase, the way a game master does.

## Collaborators:

- `PCGame` is the game that is played.
- `PCGameServer` receives the players.
- `CMFakeWebSocket` replaces the connection of a phone and keeps the messages that it receives.

## Public API and Key Messages

- `join:` connects a player, or connects them again. Their phone disconnects at once.
- `connect:from:` connects the phone of a player and keeps it connected.
- `startGameWith:` starts a game with these families and a park manager called rita.
- `proceedTo:` goes to the next step and waits for a phase.
- `playRound` plays the first round until its results are shown.

```
self startGameWith: #( 'alice' 'bob' ).
self playRound
```
"
Class {
	#name : 'PCGameTestCase',
	#superclass : 'TestCase',
	#instVars : [
		'model',
		'game',
		'server'
	],
	#category : 'PlanetC-Model-Tests',
	#package : 'PlanetC-Model-Tests'
}

{ #category : 'testing' }
PCGameTestCase class >> isAbstract [

	^ self == PCGameTestCase
]

{ #category : 'testing' }
PCGameTestCase >> clientNamed: aName [

	^ server clients detect: [ :each | each name = aName ]
]

{ #category : 'playing' }
PCGameTestCase >> connect: aName from: aDevice [
	"Connect a phone that stays connected, unlike join:"

	| ws |
	ws := CMFakeWebSocket new.
	ws receive: {
			('type' -> 'bonjour').
			('name' -> aName).
			('token' -> aDevice).
			('gameMaster' -> (aName = '[GM]')) } asDictionary.
	server handleWebSocket: ws.
	"A fake socket closes once its messages are read"
	ws instVarNamed: 'connected' put: true.
	^ ws
]

{ #category : 'testing' }
PCGameTestCase >> householdOf: aName [

	^ server agentFor: (self clientNamed: aName)
]

{ #category : 'playing' }
PCGameTestCase >> join: aName [
	| ws |
	ws := CMFakeWebSocket sayingBonjour: aName.
	server handleWebSocket: ws.
	^ ws
]

{ #category : 'playing' }
PCGameTestCase >> playRound [
	self proceedTo: 'householdsDone'.
	self proceedTo: 'ready'
]

{ #category : 'playing' }
PCGameTestCase >> proceedTo: aPhaseName [
	game proceed: 0.
	self waitForPhase: aPhaseName
]

{ #category : 'running' }
PCGameTestCase >> setUp [
	super setUp.
	model := PCModel new.
	model nbFamilies: 2.
	game := PCGame new.
	game cormasModel: model.
	game activeInitSelector: #init.
	game recorder: (PCDataCollector new folder: FileSystem memory root; yourself).
	game newGame.
	server := game server
]

{ #category : 'playing' }
PCGameTestCase >> startGameWith: someNames [
	someNames do: [ :each |
		self join: each.
		(self clientNamed: each) role: PCHouseHoldRole ].
	self join: 'rita'.
	(self clientNamed: 'rita') role: PCRangerRole.
	game startGame
]

{ #category : 'playing' }
PCGameTestCase >> waitForPhase: aPhaseName [

	| deadline |
	deadline := DateAndTime now + 5 seconds.
	[ game phase = aPhaseName or: [ DateAndTime now > deadline ] ]
		whileFalse: [ (Delay forMilliseconds: 5) wait ].
	self assert: game phase equals: aPhaseName
]
