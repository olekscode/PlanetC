"
I play both sessions of a real game of Planet C online, as a game master, two families and a park manager would, then close the game, which deletes it. I tell whether the whole chain works: the coordinator, a game started like any other, its WebSocket, the rules of a round and the saving to the database.

## Responsibility:

- I create a test game through the coordinator (type of business ""Test""), connect a pretend game master page and three pretend players to its WebSocket, give the roles, start, and play 2 sessions of 5 rounds: the families move their harvesters to other cells in each round, the park manager protects three cells from round 2 on.
- I wait until the 10 rounds are in the database, then close the game with the game master's `gmClose`. Being a test game, it deletes all its rows as it closes, and I check that its rounds are gone.
- I answer the result as a `PCCheck`: what failed and at which step, or how long it all took.

## Collaborators:

- `PCCoordinator` starts the game, gives its port, the login token of the game master and the database.
- `PCDatabase` tells how many rounds are saved.
- `ZnWebSocket` is the connection of each pretend page, speaking JSON as the pages of the game do.
- `PCServerStatus` runs me for the status page; `PCFullTestCommandLineHandler` runs me after a deployment.

## Public API and Key Messages

- `PCFullTest of: aCoordinator by: aGameMaster` creates me; the test game is theirs.
- `run` plays, cleans up and answers the check. It never raises.

```
(PCFullTest of: aCoordinator by: aCoordinator database firstAdministrator) run
```

## Internal Representation

- `coordinator`, `gameMaster`: as given.
- `step`: what I am doing, in plain words, for the explanation of a failure.
- `code`, `port`: of the test game, once it started.
- `gameMasterPage`: the `ZnWebSocket` of the pretend game master; `players`: those of the pretend players.

### Implementation Points

- Each pretend player reads its messages in its own process, and answers the turn of its role, so that each turn ends as soon as everyone played, not after its seconds.
- Each wait stops after 20 seconds, and each read after 10, so a silent game fails the test instead of blocking it.
- A game that does not close is left with its rows, and closes itself after 24 hours. A failure elsewhere still closes the game, which deletes it.
"
Class {
	#name : 'PCFullTest',
	#superclass : 'Object',
	#instVars : [
		'coordinator',
		'gameMaster',
		'step',
		'code',
		'port',
		'gameMasterPage',
		'players'
	],
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'instance creation' }
PCFullTest class >> of: aCoordinator by: aGameMaster [

	^ self new setCoordinator: aCoordinator gameMaster: aGameMaster
]

{ #category : 'pages' }
PCFullTest >> ask: someAssociations expecting: aResult [
	"Send a game master request and fail unless its reply has aResult"

	| type reply |
	type := someAssociations first value.
	self send: someAssociations on: gameMasterPage.
	reply := self
		         readOn: gameMasterPage
		         until: [ :message | (message at: 'type') = type ].
	(reply at: 'result') = aResult ifFalse: [
		self error: type , ' answered ' , (reply at: 'result') asString ]
]

{ #category : 'running' }
PCFullTest >> closeGame [
	"Close the test game as its game master would: being a test, it deletes itself. A game that does not close is left, with its rows: it closes itself after 24 hours"

	code ifNil: [ ^ self ].
	step := 'Closing the test game ' , code.
	players do: [ :each | each close ].
	gameMasterPage ifNil: [ self connectGameMaster ].
	self send: { ('type' -> 'gmClose') } on: gameMasterPage.
	self
		waitUntil: [ (coordinator runningGames includesKey: code) not ]
		failing: 'it is still running'.
	gameMasterPage close.
	step := 'Checking that the test game ' , code , ' was deleted'.
	(coordinator database roundsSavedOf: code) = 0 ifFalse: [
		self error: 'its rounds are still in the database' ]
]

{ #category : 'pages' }
PCFullTest >> connect: aHello [
	"Open a WebSocket to the test game, as a page of the game does, and say who it is"

	| page |
	page := ZnWebSocket to:
	        ('ws://127.0.0.1:' , port printString , '/ws') asZnUrl.
	page stream timeout: 10.
	self send: aHello on: page.
	^ page
]

{ #category : 'pages' }
PCFullTest >> connectGameMaster [

	gameMasterPage := self connect: {
			                  ('type' -> 'bonjour').
			                  ('name' -> '[GM]').
			                  ('gameMaster' -> true).
			                  ('loginToken'
			                   -> (coordinator tokens tokenFor: gameMaster)) }.
	self send: { ('type' -> 'gmLogin') } on: gameMasterPage.
	self
		readOn: gameMasterPage
		until: [ :message | (message at: 'type') = 'gmAccepted' ]
]

{ #category : 'pages' }
PCFullTest >> join: aName as: aRole answering: aBlock [
	"Connect a pretend player, which answers each turn with what aBlock gives for it, if anything. The game master gives it its role once the game lists it"

	| page |
	page := self connect: {
			        ('type' -> 'bonjour').
			        ('name' -> aName) }.
	players add: page.
	[ self play: page answering: aBlock ]
		forkAt: Processor userBackgroundPriority
		named: 'Planet C full test: ' , aName.
	self
		waitUntil: [
				(self playersAndPhase at: 'players') anySatisfy: [ :each |
					(each at: 'name') = aName ] ]
		failing: aName , ' is not in the game'.
	self
		ask: {
				('type' -> 'gmAssignRole').
				('role' -> aRole).
				('player' -> aName) }
		expecting: 'ok'
]

{ #category : 'pages' }
PCFullTest >> joinFamily: aName withCells: someNumbers [
	"A pretend family, whose harvesters go to other cells in each round"

	self join: aName as: 'Household' answering: [ :turn |
			(turn at: 'turn') = 'households' ifTrue: [
					{
						('type' -> 'move').
						('harvesterCells'
						 -> (someNumbers collect: [ :each | each + (turn at: 'round') ])) }
						asDictionary ] ]
]

{ #category : 'pages' }
PCFullTest >> joinParkManager [
	"The pretend park manager, who protects three cells where no family goes in this round"

	self join: 'Test park manager' as: 'Ranger' answering: [ :turn |
			(turn at: 'turn') = 'ranger' ifTrue: [
					{
						('type' -> 'protect').
						('cells'
						 -> (#( -1 4 9 ) collect: [ :each | each + (turn at: 'round') ])) }
						asDictionary ] ]
]

{ #category : 'pages' }
PCFullTest >> messageOn: aPage [
	"Answer the next message of the game to a page. The game sends some as text, such as registered, which pages ignore"

	| message |
	[ (message := STONJSON fromString: aPage readMessage) isDictionary ]
		whileFalse.
	^ message
]

{ #category : 'accessing' }
PCFullTest >> numberOfRounds [
	"Of each session"

	^ 5
]

{ #category : 'running' }
PCFullTest >> play [

	step := 'Starting a test game'.
	code := coordinator startGameOf: gameMaster with: {
			        ('organisation' -> 'Full test').
			        ('description' -> 'Deleted when the test ends').
			        ('businessType' -> 'Others').
			        ('gameType' -> 'Professional').
			        ('isTest' -> true) } asDictionary.
	code ifEmpty: [
			code := nil.
			self error: 'the game did not answer' ].
	port := coordinator runningGames at: code.
	step := 'Connecting the game master'.
	self connectGameMaster.
	step := 'Connecting the players'.
	self joinFamily: 'Test family 1' withCells: #( 0 5 ).
	self joinFamily: 'Test family 2' withCells: #( 10 15 ).
	self joinParkManager.
	step := 'Starting the game'.
	self ask: { ('type' -> 'gmStart') } expecting: 'started'.
	self playSession: 1.
	step := 'Starting session 2'.
	self ask: { ('type' -> 'gmNextSession') } expecting: 'ok'.
	self playSession: 2.
	step := 'Saving the rounds'.
	self
		waitUntil: [
			(coordinator database roundsSavedOf: code)
			= (2 * self numberOfRounds) ]
		failing: 'some rounds are not in the database'
]

{ #category : 'pages' }
PCFullTest >> play: aPage answering: aBlock [
	"Read every message of a pretend player until its page closes, and answer its turns"

	[
		[ aPage isConnected ] whileTrue: [
				[
					| message |
					message := self messageOn: aPage.
					(message at: 'type' ifAbsent: [ '' ]) = 'turn' ifTrue: [
							(aBlock value: message) ifNotNil: [ :answer |
								self send: answer associations on: aPage ] ] ]
					on: ConnectionTimedOut
					do: [ ] ] ]
		on: Error
		do: [ ]
]

{ #category : 'running' }
PCFullTest >> playSession: aNumber [
	"Play the rounds of a session, then end it as the game master does. The park manager has no turn in round 1"

	1 to: self numberOfRounds do: [ :round |
			step := 'Playing round ' , round printString , ' of session '
			        , aNumber printString.
			round > 1 ifTrue: [
					self proceedTo: 'regenerated'.
					self proceedTo: 'rangerDone' ].
			self proceedTo: 'householdsDone'.
			self proceedTo: 'ready' ].
	step := 'Ending session ' , aNumber printString.
	self ask: { ('type' -> 'gmFinish') } expecting: 'ok'
]

{ #category : 'pages' }
PCFullTest >> playersAndPhase [
	"Answer what the game master page shows of the game: its phase and players"

	self send: { ('type' -> 'gmPlayers') } on: gameMasterPage.
	^ self
		  readOn: gameMasterPage
		  until: [ :message | (message at: 'type') = 'gmPlayers' ]
]

{ #category : 'running' }
PCFullTest >> proceedTo: aPhase [
	"Go on to the next turn, as the game master does, and wait until the players have played it"

	self
		ask: {
				('type' -> 'gmProceed').
				('seconds' -> 5) }
		expecting: 'ok'.
	self
		waitUntil: [ (self playersAndPhase at: 'phase') = aPhase ]
		failing: 'the game did not reach the phase ' , aPhase
]

{ #category : 'pages' }
PCFullTest >> readOn: aPage until: aBlock [
	"Read the messages of a page until one satisfies aBlock, and answer it. The game refusing the page is a failure"

	| message |
	[
		message := self messageOn: aPage.
		(message at: 'type' ifAbsent: [ '' ]) = 'rejected' ifTrue: [
			self error: 'the game refused the page' ].
		aBlock value: message ] whileFalse.
	^ message
]

{ #category : 'running' }
PCFullTest >> run [
	"Play both sessions of a real game, as a game master, two families and a park manager would, then close the game, which deletes it. Answer the result as a check of the status page"

	| started problems |
	started := DateAndTime now.
	problems := OrderedCollection new.
	[ self play ]
		on: Error
		do: [ :error | problems add: step , ': ' , error messageText ].
	[ self closeGame ]
		on: Error
		do: [ :error | problems add: step , ': ' , error messageText ].
	^ PCCheck
		  name: 'Full test'
		  ok: problems isEmpty
		  explanation: (problems
				   ifEmpty: [
						   'A test game started, two pretend families and a park manager played 2 sessions of '
						   , self numberOfRounds printString
						   ,
						   ' rounds, all were saved, then the game was closed and deleted, in '
						   , (DateAndTime now - started) asSeconds printString
						   , ' seconds' ]
				   ifNotEmpty: [ '. ' join: problems ])
]

{ #category : 'pages' }
PCFullTest >> send: someAssociations on: aPage [

	aPage sendMessage: (STONJSON toString: someAssociations asDictionary)
]

{ #category : 'initialization' }
PCFullTest >> setCoordinator: aCoordinator gameMaster: aGameMaster [

	coordinator := aCoordinator.
	gameMaster := aGameMaster.
	players := OrderedCollection new
]

{ #category : 'running' }
PCFullTest >> waitUntil: aBlock failing: anExplanation [
	"Wait up to 20 seconds for aBlock to become true"

	| deadline |
	deadline := DateAndTime now + 20 seconds.
	[ aBlock value ] whileFalse: [
			DateAndTime now > deadline ifTrue: [ self error: anExplanation ].
			(Delay forMilliseconds: 200) wait ]
]
