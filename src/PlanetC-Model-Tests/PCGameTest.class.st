"
I test the steps of a game of Planet C that a game master controls.

## Responsibility:

- I check that a game goes on when something fails.
- I check the corrections that a game master makes to the moves of the families.

## Collaborators:

- `PCGame` is the game that I test.
- `PCGameServer` receives the messages of the game master.

## Public API and Key Messages

My tests need no web server:

```
PCGameTest suite run
```
"
Class {
	#name : 'PCGameTest',
	#superclass : 'PCGameTestCase',
	#category : 'PlanetC-Model-Tests',
	#package : 'PlanetC-Model-Tests'
}

{ #category : 'tests' }
PCGameTest >> connectBackstage [

	| ws |
	ws := CMFakeWebSocket new.
	ws receive: {
			('type' -> 'bonjour').
			('name' -> '[Backstage]').
			('gameMaster' -> true) } asDictionary.
	ws receive: { ('type' -> 'gmLogin') } asDictionary.
	server handleWebSocket: ws.
	^ ws
]

{ #category : 'tests' }
PCGameTest >> connectGameMaster [

	| ws |
	ws := CMFakeWebSocket new.
	ws receive: {
			('type' -> 'bonjour').
			('name' -> '[GM]').
			('gameMaster' -> true) } asDictionary.
	ws receive: { ('type' -> 'gmLogin') } asDictionary.
	server handleWebSocket: ws.
	^ ws
]

{ #category : 'tests' }
PCGameTest >> testBackstageDeductsFromAFamilyAtAnyMomentAndTheFamilyLearnsIt [
	"Only backstage deducts 1 unit of biomass from the stock of a family, during a turn or on the results, and undoes the last deduction. The family's phone learns the count and its lower stock at once"

	| phone deduct lastState result |
	self startGameWith: #( 'alice' ).
	phone := self connect: 'alice' from: 'phone 1'.
	self
		connectGameMaster;
		connectBackstage.
	deduct := [ :type :pageName |
		          server
			          handleData: {
					          ('type' -> type).
					          ('household' -> 1) } asDictionary
			          forClient: (self clientNamed: pageName) ].
	lastState := [
		             phone messages reverse detect: [ :each |
			             (each at: 'type' ifAbsent: [ '' ]) = 'state' ] ].
	game proceed: 60.
	self waitForPhase: 'householdsTurn'.

	deduct value: 'gmDeduct' value: '[GM]'.
	deduct value: 'gmDeduct' value: '[Backstage]'.
	deduct value: 'gmDeduct' value: '[Backstage]'.
	deduct value: 'gmUndoDeduction' value: '[Backstage]'.
	self assert: (lastState value at: 'deductions') equals: 1.

	server
		handleData: {
				('type' -> 'move').
				('harvesterCells' -> #( 1 2 )) } asDictionary
		forClient: (self clientNamed: 'alice').
	self waitForPhase: 'householdsDone'.
	self proceedTo: 'ready'.
	result := lastState value at: 'roundResult'.
	self
		assert: (result at: 'stock')
		equals:
		(result at: 'total') - (self householdOf: 'alice') harvesters size
		- 1.

	deduct value: 'gmDeduct' value: '[Backstage]'.
	self assert: (lastState value at: 'deductions') equals: 2.
	self
		assert: ((lastState value at: 'roundResult') at: 'stock')
		equals: (result at: 'stock') - 1
]

{ #category : 'tests' }
PCGameTest >> testBackstageFollowsWhoSentAndCorrectsMovesButDoesNotMoveTheGameForward [
	"Backstage sees what the game master sees, and is not a player. Only backstage corrects the moves, and only the host page moves the game forward"

	| backstage cells harvesterCells phone |
	self startGameWith: #( 'alice' 'bob' ).
	phone := self connect: 'alice' from: 'phone 1'.
	game proceed: 0.
	self waitForPhase: 'householdsTurn'.
	server
		handleData: {
				('type' -> 'move').
				('harvesterCells' -> #( 1 7 )) } asDictionary
		forClient: (self clientNamed: 'alice').
	phone close.
	self waitForPhase: 'householdsDone'.
	self connectGameMaster.
	server
		handleData: {
				('type' -> 'gmMove').
				('household' -> 1).
				('harvesterCells' -> #( 5 6 )) } asDictionary
		forClient: (self clientNamed: '[GM]').

	backstage := CMFakeWebSocket new.
	{
		{
			('type' -> 'bonjour').
			('name' -> '[Backstage]').
			('gameMaster' -> true) }.
		{ ('type' -> 'gmLogin') }.
		{ ('type' -> 'gmPlayers') }.
		{ ('type' -> 'gmProceed') }.
		{
			('type' -> 'gmMove').
			('household' -> 2).
			('harvesterCells' -> #( 3 4 )) } } do: [ :each |
		backstage receive: each asDictionary ].
	server handleWebSocket: backstage.

	cells := game cormasModel cells.
	harvesterCells := game cormasModel households asArray collect: [
		                  :each |
		                  (each harvesters first: 2) asArray collect: [ :harvester |
			                  harvester cell ] ].
	self assert: harvesterCells equals: {
			{
				(cells at: 1).
				(cells at: 7) }.
			{
				(cells at: 3).
				(cells at: 4) } }.
	self
		assert:
			(((backstage messageOfType: 'state') at: 'moves') collect: [ :each |
				 each at: 'sent' ]) asArray
		equals: #( true false ).
	self
		assert:
			(((backstage messageOfType: 'gmPlayers') at: 'players') collect: [
				 :each | each at: 'name' ]) asArray
		equals: #( 'alice' 'bob' 'rita' ).
	self deny: (backstage types includes: 'gmProceed').
	self assert: game phase equals: 'householdsDone'
]

{ #category : 'tests' }
PCGameTest >> testBackstageTransfersBetweenFamiliesAndBothFamiliesLearnIt [
	"Only backstage transfers units of biomass from one family to another, during a turn or on the results, and undoes any transfer. Both phones learn it at once, and the stocks include it"

	| alicePhone bobPhone indexOf send lastStateOf result |
	self startGameWith: #( 'alice' 'bob' ).
	alicePhone := self connect: 'alice' from: 'phone 1'.
	bobPhone := self connect: 'bob' from: 'phone 2'.
	self
		connectGameMaster;
		connectBackstage.
	indexOf := [ :name |
	           game cormasModel households asArray indexOf:
		           (self householdOf: name) ].
	send := [ :pageName :associations |
		        server
			        handleData: associations asDictionary
			        forClient: (self clientNamed: pageName) ].
	lastStateOf := [ :phone |
		               phone messages reverse detect: [ :each |
			               (each at: 'type' ifAbsent: [ '' ]) = 'state' ] ].
	game proceed: 60.
	self waitForPhase: 'householdsTurn'.

	send value: '[GM]' value: {
			('type' -> 'gmTransfer').
			('from' -> (indexOf value: 'alice')).
			('to' -> (indexOf value: 'bob')).
			('units' -> 3) }.
	send value: '[Backstage]' value: {
			('type' -> 'gmTransfer').
			('from' -> (indexOf value: 'alice')).
			('to' -> (indexOf value: 'alice')).
			('units' -> 3) }.
	self assert:
		((lastStateOf value: alicePhone) at: 'transfers') isEmpty.

	send value: '[Backstage]' value: {
			('type' -> 'gmTransfer').
			('from' -> (indexOf value: 'alice')).
			('to' -> (indexOf value: 'bob')).
			('units' -> 3) }.
	send value: '[Backstage]' value: {
			('type' -> 'gmTransfer').
			('from' -> (indexOf value: 'bob')).
			('to' -> (indexOf value: 'alice')).
			('units' -> 1) }.
	send value: '[Backstage]' value: {
			('type' -> 'gmUndoTransfer').
			('number'
			 ->
			 (((lastStateOf value: bobPhone) at: 'transfers') last at: 'number')) }.
	{
		alicePhone.
		bobPhone } do: [ :phone |
			| transfer |
			transfer := ((lastStateOf value: phone) at: 'transfers') first.
			self
				assert: ((lastStateOf value: phone) at: 'transfers') size
				equals: 1;
				assert: (transfer at: 'giver') equals: 'alice';
				assert: (transfer at: 'receiver') equals: 'bob';
				assert: (transfer at: 'units') equals: 3 ].

	#( 'alice' 'bob' ) withIndexDo: [ :name :i |
			send value: name value: {
					('type' -> 'move').
					('harvesterCells' -> { i }) } ].
	self waitForPhase: 'householdsDone'.
	self proceedTo: 'ready'.
	result := (lastStateOf value: alicePhone) at: 'roundResult'.
	self
		assert: (result at: 'stock')
		equals:
		(result at: 'total') - (self householdOf: 'alice') harvesters size
		- 3.
	result := (lastStateOf value: bobPhone) at: 'roundResult'.
	self
		assert: (result at: 'stock')
		equals:
		(result at: 'total') - (self householdOf: 'bob') harvesters size + 3
]

{ #category : 'tests' }
PCGameTest >> testChoicesSentWhenTheTimeIsOverAreAccepted [

	self startGameWith: #( 'alice' ).
	self connect: 'alice' from: 'phone 1'.
	self connect: 'rita' from: 'phone 2'.
	game proceed: 0.
	(Delay forMilliseconds: 100) wait.
	server
		handleData: {
				('type' -> 'move').
				('harvesterCells' -> #( 0 7 )) } asDictionary
		forClient: (self clientNamed: 'alice').
	self waitForPhase: 'householdsDone'.
	self
		assert: (self householdOf: 'alice') harvesters second cell
		equals: (model cells at: 7).

	self proceedTo: 'ready'.
	self proceedTo: 'regenerated'.
	game proceed: 0.
	(Delay forMilliseconds: 100) wait.
	server
		handleData: {
				('type' -> 'protect').
				('cells' -> #( 5 )) } asDictionary
		forClient: (self clientNamed: 'rita').
	self waitForPhase: 'rangerDone'.
	self assert: (model cells at: 5) isProtected
]

{ #category : 'tests' }
PCGameTest >> testConnectedPhoneThatSendsNothingDoesNotBlockTheGame [

	self startGameWith: #( 'alice' ).
	self connect: 'alice' from: 'phone 1'.
	self proceedTo: 'householdsDone'
]

{ #category : 'tests' }
PCGameTest >> testCorrectionKeepsThePlaceOfTheHarvestersThatStay [
	| cells contested alice |
	self startGameWith: #( 'alice' 'bob' ).
	self proceedTo: 'householdsDone'.
	cells := model cells.
	contested := cells detect: [ :c | c biomassLevel = 2 ].
	alice := self householdOf: 'alice'.
	game changeMove: { 1. (cells indexOf: contested). 4 } ofHousehold: 1.
	game changeMove: { (cells indexOf: contested) } ofHousehold: 2.

	game changeMove: { 0. (cells indexOf: contested). 5 } ofHousehold: 1.

	self assert: (contested occupantsOfClass: PCHarvester) first household equals: alice.
	self assert: alice harvesters third cell equals: (cells at: 5).
	self deny: alice harvesters first isSituated
]

{ #category : 'tests' }
PCGameTest >> testFailedCalculationCanBeCorrectedAndRepeated [
	| gameMaster contested id last neighbours result |
	self startGameWith: #( 'alice' 'bob' ).
	gameMaster := self connectGameMaster.
	self proceedTo: 'householdsDone'.
	contested := model cells detect: [ :c | c biomassLevel = 3 ].
	id := model cells indexOf: contested.
	game changeMove: { id } ofHousehold: 1.
	game changeMove: { id } ofHousehold: 2.

	"A cell without neighbours makes the calculation fail"
	last := model cells last.
	neighbours := last neighbourhoodWithNils.
	last neighbourhoodWithNils: #(  ).
	server
		handleData: { 'type' -> 'gmProceed'. 'seconds' -> 5 } asDictionary
		forClient: (self clientNamed: '[GM]').
	result := (gameMaster messageOfType: 'gmProceed') at: 'result'.
	self assert: (result beginsWith: 'Error').
	self assert: game phase equals: 'householdsDone'.

	last neighbourhoodWithNils: neighbours.
	game changeMove: #(  ) ofHousehold: 2.
	self proceedTo: 'ready'.
	self assert: (model households collect: [ :h | h gains asArray ]) asArray equals: #( #( 2 ) #( 0 ) ).
	self assert: contested biomassAfterHarvest equals: 3.
	self
		assert: (model birds count: [ :b | b state = #newborn ])
		equals: model totalNewborns
]

{ #category : 'tests' }
PCGameTest >> testGameMasterPageThatConnectsDuringATurnLearnsTheTimeLeft [
	"Such as after a reload of the page, or after the game was started again from its file"

	| ws reply |
	self startGameWith: #( 'alice' 'bob' ).
	self playRound.
	self proceedTo: 'regenerated'.
	self proceedTo: 'rangerDone'.
	game proceed: 60.
	self waitForPhase: 'householdsTurn'.
	ws := CMFakeWebSocket new.
	ws receive: {
			('type' -> 'bonjour').
			('name' -> '[GM]').
			('gameMaster' -> true) } asDictionary.
	ws receive: { ('type' -> 'gmLogin') } asDictionary.
	ws receive: { ('type' -> 'gmPlayers') } asDictionary.
	server handleWebSocket: ws.
	reply := ws messageOfType: 'gmPlayers'.
	self assert:
		((reply at: 'secondsLeft' ifAbsent: [ 0 ]) between: 55 and: 60)
]

{ #category : 'tests' }
PCGameTest >> testGameMasterPageThatConnectsGetsThePositionsAndTheResults [

	| state family |
	self startGameWith: #( 'alice' 'bob' ).
	self proceedTo: 'householdsDone'.
	game changeMove: #( 0 7 ) ofHousehold: 2.
	state := self connectGameMaster messageOfType: 'state'.
	self assert: (state at: 'phase') equals: 'householdsDone'.
	self assert: (((state at: 'moves') at: 2) at: 'name') equals: 'bob'.
	self
		assert: ((((state at: 'moves') at: 2) at: 'cells') first: 3)
		equals: #( 0 7 0 ).

	self proceedTo: 'ready'.
	state := self connectGameMaster messageOfType: 'state'.
	family := ((state at: 'results') at: 'families') second.
	self assert: (family at: 'name') equals: 'bob'.
	self
		assert: (family at: 'gains')
		equals: (self householdOf: 'bob') gains asArray
]

{ #category : 'tests' }
PCGameTest >> testGameOverSendsThePlayersAwayAndOpensANewGame [

	| phone close results |
	self startGameWith: #( 'alice' 'bob' ).
	phone := self connect: 'alice' from: 'phone'.
	self connectGameMaster.
	close := [
		         server
			         handleData: { ('type' -> 'gmClose') } asDictionary
			         forClient: (self clientNamed: '[GM]') ].
	self playRound.
	close value.
	self assert: game phase equals: 'ready'.
	self deny: (phone types includes: 'gameClosed').
	game finish.
	close value.
	self assert: (phone types includes: 'gameClosed').
	self assert: game phase equals: 'lobby'.
	self assertEmpty: server players.
	self startGameWith: #( 'carol' ).
	self playRound.
	results := (self connectGameMaster messageOfType: 'state') at:
		           'results'.
	self
		assert:
		((results at: 'families') collect: [ :each | each at: 'name' ])
		equals: #( 'carol' ).
	self assertEmpty: (results at: 'previous')
]

{ #category : 'tests' }
PCGameTest >> testOnlyBackstageCorrectsTheProtectedCellsAfterTheParkManagersTurn [
	"Backstage corrects the park manager's cells between the park manager's turn and the families' turn, and every phone sees the correction"

	| phone correct protectedCells lastProtection |
	self startGameWith: #( 'alice' ).
	phone := self connect: 'alice' from: 'phone 1'.
	self
		connectBackstage;
		connectGameMaster.
	correct := [ :cells :pageName |
		           server
			           handleData: {
					           ('type' -> 'gmProtect').
					           ('cells' -> cells) } asDictionary
			           forClient: (self clientNamed: pageName) ].
	protectedCells := [
		                  (1 to: model cells size) select: [ :each |
			                  (model cells at: each) isProtected ] ].
	self
		playRound;
		proceedTo: 'regenerated';
		proceedTo: 'rangerDone'.
	game protect: #( 1 2 ).

	correct value: #( 5 ) value: '[GM]'.
	self assert: protectedCells value asArray equals: #( 1 2 ).
	correct value: #( 2 3 ) value: '[Backstage]'.
	self assert: protectedCells value asArray equals: #( 2 3 ).
	lastProtection := (phone messages select: [ :each |
		                   (each at: 'type' ifAbsent: [ '' ]) = 'protection' ])
		                  last.
	self
		assert: (lastProtection at: 'values') asArray
		equals: (model cells collect: #isProtected) asArray.
	self proceedTo: 'householdsDone'.
	correct value: #( 4 ) value: '[Backstage]'.
	self assert: protectedCells value asArray equals: #( 2 3 )
]

{ #category : 'tests' }
PCGameTest >> testRoundsAreSavedByTheRecorderOfTheGame [
	"A deduction on the results of a saved round changes its line of the stocks"

	| folder rows columns |
	folder := FileSystem memory root.
	game recorder: (PCDataCollector new
			 folder: folder;
			 yourself).
	game newGame.
	self startGameWith: #( 'alice' ).
	self playRound.
	game deductFrom: 1.
	self
		assert: (folder / 'cell_states.csv') contents lines size
		equals: model cells size + 1.
	rows := (folder / 'family_stocks.csv') contents lines collect: [
		        :each | each splitOn: $, ].
	columns := #( 'stock' 'deducted' ) collect: [ :each |
		           rows first indexOf: each ].
	self
		assert: (columns collect: [ :each | rows second at: each ])
		equals: {
				(self householdOf: 'alice') stock printString.
				'1' }
]

{ #category : 'tests' }
PCGameTest >> testSecondSessionKeepsTheResultsOfTheFirst [

	| results first |
	self startGameWith: #( 'alice' 'bob' ).
	self proceedTo: 'householdsDone'.
	game changeMove: #( 1 ) ofHousehold: 1.
	game changeMove: #( 1 ) ofHousehold: 2.
	self proceedTo: 'ready'.
	self assert: game finish equals: 'ok'.
	self assert: game startSecondSession equals: 'ok'.
	results := (self connectGameMaster messageOfType: 'state') at:
		           'results'.
	self assert: (results at: 'session') equals: 2.
	self assert: (results at: 'rounds') equals: 0.
	first := (results at: 'previous') first.
	self assert: (first at: 'session') equals: 1.
	self assert: (first at: 'rounds') equals: 1.
	self assert: ((first at: 'ranger') first at: 'secondsPlayed') >= 0.
	self
		assert: ((first at: 'ranger') first at: 'biomassBeforeHarvest')
		equals: model initialBiomassMatrix sum
]

{ #category : 'tests' }
PCGameTest >> testTurnWaitsForAFamilyThatLostItsConnection [

	| sendMove |
	sendMove := [ :name |
		            server
			            handleData: {
					            ('type' -> 'move').
					            ('harvesterCells' -> #( 1 2 )) } asDictionary
			            forClient: (self clientNamed: name) ].
	self startGameWith: #( 'alice' 'bob' ).
	self connect: 'alice' from: 'phone 1'.
	game proceed: 60.
	self waitForPhase: 'householdsTurn'.
	sendMove value: 'alice'.
	1 second wait.
	self assert: game phase equals: 'householdsTurn'.
	self connect: 'bob' from: 'phone 2'.
	sendMove value: 'bob'.
	self waitForPhase: 'householdsDone'
]
