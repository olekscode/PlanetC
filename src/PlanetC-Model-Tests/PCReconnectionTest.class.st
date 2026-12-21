Class {
	#name : 'PCReconnectionTest',
	#superclass : 'PCGameTestCase',
	#category : 'PlanetC-Model-Tests',
	#package : 'PlanetC-Model-Tests'
}

{ #category : 'as yet unclassified' }
PCReconnectionTest >> stateOf: aFakeWebSocket [
	^ (aFakeWebSocket messages select: [ :each | (each at: 'type' ifAbsent: [ '' ]) = 'state' ]) last
]

{ #category : 'tests' }
PCReconnectionTest >> testARunningGameLetsInOnlyItsPlayersAndSaysWhoIsOnline [

	| entry stranger |
	self deny: (server entryMessage at: 'isRunning').
	self startGameWith: #( 'bob' 'alice' ).
	self connect: 'alice' from: 'phone 1'.
	stranger := self connect: 'zoe' from: 'phone 2'.
	self assert: stranger types equals: #( 'rejected' ).
	entry := server entryMessage.
	self assert: (entry at: 'isRunning').
	self
		assert: ((entry at: 'players') collect: [ :each |
				 (each at: 'name') -> (each at: 'connected') ])
		equals: {
				('alice' -> true).
				('bob' -> false).
				('rita' -> false) }
]

{ #category : 'tests' }
PCReconnectionTest >> testNameInUseIsRefusedInTheLobby [
	| first second |
	first := self connect: 'alice' from: 'phone 1'.
	second := self connect: 'alice' from: 'phone 2'.
	self assert: second types equals: #( 'rejected' ).
	self assert: first isConnected
]

{ #category : 'tests' }
PCReconnectionTest >> testNewestPhoneContinuesTheGame [
	| first second |
	self startGameWith: #( 'alice' 'bob' ).
	first := self connect: 'alice' from: 'phone 1'.
	second := self connect: 'alice' from: 'phone 2'.
	self assert: first types last equals: 'replaced'.
	self deny: first isConnected.
	self assert: second types first equals: 'registered'.
	self assert: ((self stateOf: second) at: 'role') equals: 'Household'
]

{ #category : 'tests' }
PCReconnectionTest >> testRangerGetsNoResult [

	| state |
	self startGameWith: #( 'alice' ).
	self playRound.
	state := self stateOf: (self join: 'rita').
	self assert: (state at: 'role') equals: 'Ranger'.
	self deny: (state includesKey: 'roundResult')
]

{ #category : 'tests' }
PCReconnectionTest >> testRangerTurnStartsWithItsWholeTime [
	"A phone that is told that no time is left sends its choices at once"

	| ws states |
	self startGameWith: #( 'alice' ).
	self playRound.
	self proceedTo: 'regenerated'.
	ws := self connect: 'rita' from: 'phone 1'.
	game proceed: 30.
	(Delay forMilliseconds: 100) wait.
	states := ws messages select: [ :each |
			          (each at: 'type' ifAbsent: [ '' ]) = 'state' and: [
				          (each at: 'turn') = 'ranger' ] ].
	self deny: states isEmpty.
	self assert:
		(states allSatisfy: [ :each | (each at: 'secondsLeft') >= 29 ])
]

{ #category : 'tests' }
PCReconnectionTest >> testRejoinAfterFinishGetsFinalResults [

	| state |
	self startGameWith: #( 'alice' 'bob' ).
	self playRound.
	game finish.
	state := self stateOf: (self join: 'alice').
	self assert: (state includesKey: 'finalResults').
	self deny: (state includesKey: 'roundResult')
]

{ #category : 'as yet unclassified' }
PCReconnectionTest >> testRejoinAfterRoundGetsResult [

	| household result |
	self startGameWith: #( 'alice' 'bob' ).
	household := self householdOf: 'alice'.
	household gains
		add: 4;
		add: 6.
	self proceedTo: 'householdsDone'.
	game changeMove: #( 0 7 ) ofHousehold: 1.
	self proceedTo: 'ready'.
	result := (self stateOf: (self join: 'alice')) at: 'roundResult'.
	self assert: (result at: 'round') equals: 3.
	self assert: (result at: 'gain') equals: household gains last.
	self assert: (result at: 'total') equals: 10 + household gains last.
	self
		assert: (((result at: 'harvesters') first: 2) collect: [ :each |
				 each at: 'cell' ])
		equals: #( 0 7 )
]

{ #category : 'as yet unclassified' }
PCReconnectionTest >> testRejoinBeforeFirstRoundGetsNoResult [
	self startGameWith: #('alice' 'bob').
	self deny: ((self stateOf: (self join: 'alice')) includesKey: 'roundResult')
]

{ #category : 'tests' }
PCReconnectionTest >> testRejoinBetweenTurnsGetsNoTurn [

	| state |
	self startGameWith: #( 'alice' 'bob' ).
	self proceedTo: 'householdsDone'.
	state := self stateOf: (self join: 'alice').
	self assert: (state at: 'turn') equals: ''.
	self assert: (state at: 'secondsLeft') equals: 0
]

{ #category : 'tests' }
PCReconnectionTest >> testRejoinDuringTurnGetsTimeLeft [

	| state |
	self startGameWith: #( 'alice' 'bob' ).
	game proceed: 30.
	state := self stateOf: (self join: 'alice').
	self assert: (state at: 'turn') equals: 'households'.
	self assert: (state at: 'round') equals: 1.
	self assert: ((state at: 'secondsLeft') between: 28 and: 30)
]

{ #category : 'splitjoin' }
PCReconnectionTest >> testRejoinGetsGrid [
	| state |
	self startGameWith: #('alice' 'bob').
	state := self stateOf: (self join: 'alice').
	#('biomass' 'birds' 'protection' 'harvesters') do: [ :each |
		self assert: (state at: each) size equals: 20 ]
]

{ #category : 'as yet unclassified' }
PCReconnectionTest >> testRejoinGetsRoleBack [
	| ws |
	self startGameWith: #('alice' 'bob').
	ws := self join: 'alice'.
	self assert: (self clientNamed: 'alice') role equals: PCHouseHoldRole.
	self assert: ws types first equals: 'registered'.
	self assert: ((self stateOf: ws) at: 'role') equals: 'Household'
]

{ #category : 'splitjoin' }
PCReconnectionTest >> testRejoinInLobbyOnlyRegisters [
	| ws |
	self join: 'alice'.
	ws := self join: 'alice'.
	self assert: ws types equals: #('registered')
]

{ #category : 'tests' }
PCReconnectionTest >> testRejoinKeepsSameFamily [
	| before |
	self startGameWith: #('alice' 'bob').
	before := self householdOf: 'alice'.
	self join: 'alice'.
	self assert: (self householdOf: 'alice') identicalTo: before.
	self deny: (self householdOf: 'bob') == before
]
