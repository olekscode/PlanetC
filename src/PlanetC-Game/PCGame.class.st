Class {
	#name : 'PCGame',
	#superclass : 'CMGame',
	#instVars : [
		'runnerPresenter',
		'recorder',
		'rangerRounds',
		'householdsWithMove',
		'turnEndsAt',
		'finished',
		'session',
		'turnSeconds',
		'previousSessions',
		'sessionStartedAt',
		'cellsProtectedByParkManager',
		'lastTransferNumber'
	],
	#category : 'PlanetC-Game',
	#package : 'PlanetC-Game'
}

{ #category : 'initialization' }
PCGame >> allRequiredActionsSubmitted [
	| players |
	players := server householdClients select: [ :c | c isConnected ].
	^ players notEmpty and: [
		players allSatisfy: [ :c | householdsWithMove includes: (server agentFor: c) ] ]
]

{ #category : 'game flow' }
PCGame >> beginNextRound [

	self cormasModel updateEnvironment.
	cellsProtectedByParkManager := Set new.
	server broadcast: (Dictionary new
			 at: 'type' put: 'round';
			 at: 'round' put: self cormasModel currentStep;
			 at: 'maxRounds' put: self cormasModel maxSteps;
			 yourself).
	self broadcastState
]

{ #category : 'broadcast' }
PCGame >> broadcastBiomass [
	server broadcast: (Dictionary new
		at: 'type' put: 'biomass';
		at: 'values' put: (self cormasModel cells collect: #biomassLevel) asArray;
		yourself)
]

{ #category : 'broadcast' }
PCGame >> broadcastBirds [
	| message |
	message := Dictionary new
		at: 'type' put: 'birds';
		at: 'values' put: (self cormasModel cells collect: [ :c |
			Dictionary new
				at: 'adults' put: ((c occupantsOfClass: PCBird) count: [ :b | b state = #adult ]);
				at: 'newborns' put: ((c occupantsOfClass: PCBird) count: [ :b | b state = #newborn ]);
				yourself ]) asArray;
		yourself.
	server broadcast: message
]

{ #category : 'broadcast' }
PCGame >> broadcastHarvesters [
	| message |
	message := Dictionary new
		at: 'type' put: 'harvesters';
		at: 'values' put: (self cormasModel cells collect: [ :c |
			| counts |
			counts := Dictionary new.
			(c occupantsOfClass: PCHarvester) do: [ :h |
				| key |
				key := server nameFor: h household.
				counts at: key put: (counts at: key ifAbsent: [ 0 ]) + 1 ].
			counts associations collect: [ :assoc |
				Dictionary new
					at: 'household' put: assoc key;
					at: 'count' put: assoc value;
					yourself ] ]) asArray;
		yourself.
	(self phase = 'householdsTurn' or: [ self phase = 'householdsDone' ])
		ifTrue: [ server householdClients do: [ :c |
			c sendMessage: (Dictionary new
				at: 'type' put: 'harvesters';
				at: 'values' put: ((message at: 'values') collect: [ :entries |
					entries select: [ :e | (e at: 'household') = c name ] ]);
				yourself) ] ]
		ifFalse: [ server broadcast: message ]

]

{ #category : 'broadcast' }
PCGame >> broadcastProtection [
	server broadcast: (Dictionary new
		at: 'type' put: 'protection';
		at: 'values' put: (self cormasModel cells collect: #isProtected) asArray;
		yourself)
]

{ #category : 'game flow' }
PCGame >> broadcastRegeneration [
	| model |
	model := self cormasModel.
	self broadcastState.
	server broadcast: (Dictionary new
		at: 'type' put: 'regenerated';
		at: 'round' put: model currentStep - 1;
		at: 'maxRounds' put: model maxSteps;
		yourself)
]

{ #category : 'results' }
PCGame >> broadcastResults [

	server householdClients do: [ :client |
			[
				client sendMessage:
					((self roundResultOf: (server agentFor: client))
						 at: 'type' put: 'roundResult';
						 yourself) ]
				on: Error
				do: [ :e |
						Transcript crShow:
							'Could not send results to ' , client name printString , ': '
							, e messageText ] ]
]

{ #category : 'game flow' }
PCGame >> broadcastRoundEnd [
	self broadcastState.
	self broadcastResults.
	server broadcast: (Dictionary new
		at: 'type' put: 'roundEnded';
		at: 'round' put: self cormasModel currentStep - 1;
		at: 'maxRounds' put: self cormasModel maxSteps;
		yourself)

]

{ #category : 'broadcast' }
PCGame >> broadcastState [

	self broadcastBiomass.
	self broadcastBirds.
	self broadcastProtection.
	self broadcastHarvesters.
	server publishState.
	self refreshCormasUI
]

{ #category : 'testing' }
PCGame >> canStart [
	^ server canStart
]

{ #category : 'game flow' }
PCGame >> catchUp: aClient [
	"Send the state of the game to a player or a game master page"

	(self phase = 'lobby' or: [
		 aClient hasRole not or: [ aClient isConnected not ] ]) ifTrue: [
		^ self ].
	[ aClient sendMessage: (self stateFor: aClient) ]
		on: Error
		do: [ :e |
				Transcript crShow:
					'Could not send the state to ' , aClient name printString , ': '
					, e messageText ]
]

{ #category : 'results' }
PCGame >> cellNumberOf: aHarvester [
	"The number of its cell, or 0 when it is not placed"

	^ aHarvester isSituated
		  ifTrue: [ self cormasModel cells indexOf: aHarvester cell ]
		  ifFalse: [ 0 ]
]

{ #category : 'accessing' }
PCGame >> changeMove: cellIds ofHousehold: index [

	| household cellsBefore |
	self phase = 'householdsDone' ifFalse: [ ^ 'notReady' ].
	household := self cormasModel households asArray
		             at: index
		             ifAbsent: [ ^ 'notReady' ].
	cellsBefore := household harvesters collect: [ :harvester |
		               harvester -> harvester cell ].
	self move: cellIds for: household.
	self saveData: [
			recorder gameMasterMoved: (cellsBefore
					 reject: [ :each | each key cell == each value ]
					 thenCollect: #key) ].
	^ 'ok'
]

{ #category : 'deductions' }
PCGame >> changedDeductionsOf: aHousehold by: units inRound: round [
	"A round not saved yet saves its deductions with it"

	round < self cormasModel currentStep ifTrue: [
			self saveData: [
					recorder
						deductionsOf: aHousehold
						changedBy: units
						inRound: round
						of: self ] ].
	server publishState
]

{ #category : 'transfers' }
PCGame >> changedTransfer: aTransfer by: aRecording [
	"A round not saved yet saves its transfers with it"

	aTransfer round < self cormasModel currentStep ifTrue: [
		self saveData: aRecording ].
	server publishState
]

{ #category : 'game flow' }
PCGame >> correctProtection: cellIds [
	"The game master's correction of the park manager's choice, after their turn"

	self phase = 'rangerDone' ifFalse: [ ^ 'notReady' ].
	self showProtection: cellIds.
	^ 'ok'
]

{ #category : 'deductions' }
PCGame >> deductFrom: index [
	"Take 1 unit of biomass from the stock of a family, in the round the game master sees. Before the first harvest, it belongs to round 1"

	| household round |
	self isInLobby ifTrue: [ ^ 'notReady' ].
	household := self cormasModel households asArray
		             at: index
		             ifAbsent: [ ^ 'notReady' ].
	round := self roundOnScreen max: 1.
	household deductIn: round.
	self changedDeductionsOf: household by: 1 inRound: round.
	^ 'ok'
]

{ #category : 'game flow' }
PCGame >> finish [
	| model |
	model := self cormasModel.
	((#('ready' 'regenerated' 'ended') includes: self phase) and: [ model currentStep > 1 ])
		ifFalse: [ ^ 'notReady' ].
	finished := true.
	model maxSteps: model currentStep - 1.
		server broadcast: (self resultsMessage
		at: 'type' put: 'gameOver';
		at: 'ranger' put: rangerRounds asArray;
		at: 'session' put: session;
		yourself).
	server publishState.
	^ 'ok'

]

{ #category : 'results' }
PCGame >> harvesterResultsFor: aHousehold [
	^ aHousehold harvesters withIndexCollect: [ :harvester :index |
		Dictionary new
			at: 'name' put: 'H' , index printString;
			at: 'cell' put: (self cellNumberOf: harvester);
			at: 'gains' put: harvester gains asArray;
			at: 'gain' put: (harvester gains ifEmpty: [ 0 ] ifNotEmpty: [ :g | g last ]);
			at: 'total' put: harvester totalGain;
			yourself ]
]

{ #category : 'initialization' }
PCGame >> householdsWithPlayer [
	^ self cormasModel households asArray select: [ :h | (server nameFor: h) notEmpty ]
]

{ #category : 'initialization' }
PCGame >> initialize [

	super initialize.
	finished := false.
	turnSeconds := 0.
	session := 1.
	lastTransferNumber := 0.
	recorder := PCDataCollector new.
	rangerRounds := OrderedCollection new.
	householdsWithMove := Set new.
	cellsProtectedByParkManager := Set new.
	server := PCGameServer new.
	server game: self
]

{ #category : 'game flow' }
PCGame >> isLastRound [
	^ self cormasModel currentStep > self cormasModel maxSteps

]

{ #category : 'testing' }
PCGame >> isProtectionChangedByGameMasterAt: cellId [

	^ (self cormasModel cells at: cellId) isProtected
	  ~= (cellsProtectedByParkManager includes: cellId)
]

{ #category : 'transfers' }
PCGame >> lastTransferNumber [
	"A game written to its file before there were transfers has none"

	^ lastTransferNumber ifNil: [ lastTransferNumber := 0 ]
]

{ #category : 'transfers' }
PCGame >> messageOfTransfer: aTransfer [

	| households |
	households := self cormasModel households asArray.
	^ Dictionary new
		  at: 'number' put: aTransfer number;
		  at: 'round' put: aTransfer round;
		  at: 'from' put: (households indexOf: aTransfer giver);
		  at: 'to' put: (households indexOf: aTransfer receiver);
		  at: 'giver' put: (server nameFor: aTransfer giver);
		  at: 'receiver' put: (server nameFor: aTransfer receiver);
		  at: 'units' put: aTransfer units;
		  yourself
]

{ #category : 'broadcast' }
PCGame >> move: cellIds for: aHousehold [
	aHousehold moveHarvestersTo: cellIds.
	householdsWithMove add: aHousehold.
	self broadcastHarvesters.
	server publishState.
	self refreshCormasUI

]

{ #category : 'broadcast' }
PCGame >> moves [
	"The cell of each harvester of each family, or 0 when it is not placed, whether the family sent its move in the last turn of the families, and how many units were deducted from it"

	^ self cormasModel households asArray withIndexCollect: [ :household :index |
		Dictionary new
			at: 'index' put: index;
			at: 'name' put: (server nameFor: household);
			at: 'cells' put: (household harvesters collect: [ :harvester | self cellNumberOf: harvester ]);
			at: 'sent' put: (householdsWithMove includes: household);
			at: 'deductions' put: household deductionCount;
			yourself ]
]

{ #category : 'initialization' }
PCGame >> newGame [
	self initializeSimulation.
	(self cormasModel parameters detect: [ :p | p name = #maxSteps ]) setDefaultValueFor: self cormasModel.
	rounds := OrderedCollection new.
	finished := false.
	session := 1.
	rangerRounds := OrderedCollection new.
	householdsWithMove := Set new.
	previousSessions := OrderedCollection new.
	recorder newGame
]

{ #category : 'game flow' }
PCGame >> numberOfRounds [
	^ self cormasModel maxSteps

]

{ #category : 'accessing' }
PCGame >> phase [
	^ self phaseName

]

{ #category : 'accessing' }
PCGame >> phaseName [
	finished ifTrue: [ ^ 'ended' ].
	^ super phaseName

]

{ #category : 'game flow' }
PCGame >> phasesForRound: aNumber [
	^ aNumber = 1
		ifTrue: [ {
			PCReadyPhase of: self.
			PCHouseholdsPhase of: self.
			PCResultsPhase of: self.
			PCRegeneratedPhase of: self } ]
		ifFalse: [ {
			PCRangerPhase of: self.
			PCHouseholdsPhase of: self.
			PCResultsPhase of: self.
			PCRegeneratedPhase of: self } ]

]

{ #category : 'game flow' }
PCGame >> proceed: seconds [
	| model |
	self isInLobby ifTrue: [ ^ 'notReady' ].
	model := self cormasModel.
	self phase = 'ended' ifTrue: [
		finished := false.
		model maxSteps: model currentStep ].
	self currentRound currentPhase canProceed ifFalse: [ ^ 'notReady' ].
	finished := false.
	turnSeconds := seconds.
	self proceed.
	^ 'ok'

]

{ #category : 'game flow' }
PCGame >> protect: cellIds [
	"The park manager's choice"

	self cormasModel currentStep = 1 ifTrue: [ ^ self ].
	cellsProtectedByParkManager := cellIds asSet.
	self showProtection: cellIds
]

{ #category : 'accessing' }
PCGame >> recorder [

	^ recorder
]

{ #category : 'accessing' }
PCGame >> recorder: aRecorder [

	recorder := aRecorder
]

{ #category : 'ui' }
PCGame >> refreshCormasUI [
	runnerPresenter ifNil: [ ^ self ].
	UIManager default defer: [
		[ runnerPresenter
			displayCurrentTimeStep;
			updateSelectedNotebookPage ]
			on: Error
			do: [ :e | Transcript crShow: 'Cormas view not updated: ' , e messageText ] ]

]

{ #category : 'game flow' }
PCGame >> regenerate [
	| model |
	model := self cormasModel.
	model cells do: [ :c | c applyPendingHarvest ].
	model cells do: [ :c | c regrowBiomass ].
	model households do: [ :h | h leaveHarvesters ].
	model cells do: [ :c | c isProtected: false ].
	model installAdultBirds.
	model removeDestroyedEntities.
	rangerRounds ifNotEmpty: [ rangerRounds last at: 'biomass' put: model biomass ]
]

{ #category : 'broadcast' }
PCGame >> resolveHouseholdsTurn [
	| model round |
	model := self cormasModel.
	round := model currentStep.
	model applyActions.
	model households do: [ :household | household recordGain ].
	rangerRounds add: (Dictionary new
		at: 'round' put: round;
		at: 'protected' put: ((model cells select: #isProtected) collect: [ :c | model cells indexOf: c ]) asArray;
		at: 'newborns' put: model totalNewborns;
		at: 'biomassBeforeHarvest' put: model biomass;
		at: 'biomassAfterHarvest' put: model biomassAfterHarvest;
		at: 'secondsPlayed' put: (DateAndTime now - sessionStartedAt) asSeconds;
		yourself).
	self incrementCurrentTimeStep.
	model removeDestroyedEntities.
	self saveData: [ self recordData ].
	self saveData: [ recorder saveRound: round of: self ]
]

{ #category : 'ui' }
PCGame >> resultsMessage [
	^ self sessionResults
		at: 'previous' put: previousSessions asArray;
		yourself

]

{ #category : 'game flow' }
PCGame >> resumeTurn [
	"After the game was read back from its file, start again the turn that was open, with its full time. The moves already sent are kept"

	self phase = 'householdsTurn' ifTrue: [
		^ self waitForHouseholdsTurn: self currentRound currentPhase ].
	self phase = 'rangerTurn' ifTrue: [
		^ self waitForRangerTurn: self currentRound currentPhase ]
]

{ #category : 'accessing' }
PCGame >> roundOnScreen [
	"The round being played, or the round whose results are shown"

	^ (#( 'newBiomass' 'rangerTurn' 'rangerDone' 'householdsTurn'
	      'householdsDone' ) includes: self phase)
		  ifTrue: [ self cormasModel currentStep ]
		  ifFalse: [ self cormasModel currentStep - 1 ]
]

{ #category : 'results' }
PCGame >> roundResultOf: aHousehold [

	| gains |
	gains := aHousehold gains.
	^ Dictionary new
		  at: 'round' put: gains size;
		  at: 'gain' put: (gains ifEmpty: [ 0 ] ifNotEmpty: [ gains last ]);
		  at: 'total' put: aHousehold totalGain;
		  at: 'deducted' put: aHousehold deductionCount;
		  at: 'transferred' put: aHousehold transferred;
		  at: 'stock' put: aHousehold stock;
		  at: 'harvesters' put: (self harvesterResultsFor: aHousehold);
		  yourself
]

{ #category : 'game flow' }
PCGame >> runStep [
	super runStep.
	self broadcastState
	

	
]

{ #category : 'accessing' }
PCGame >> runnerPresenter: aPresenter [
	runnerPresenter := aPresenter
]

{ #category : 'as yet unclassified' }
PCGame >> saveData: aBlock [
	aBlock
		on: Error
		do: [ :e | Transcript crShow: 'PlanetC data not saved: ' , e messageText ]
]

{ #category : 'accessing' }
PCGame >> secondsLeft [
	"The seconds left in the turn that is open, or 0 between turns. Rounded up, so that no phone sends its choices before the time is over"

	^ (self phase = 'rangerTurn' or: [ self phase = 'householdsTurn' ])
		  ifTrue: [
			  ((turnEndsAt - DateAndTime now) asMilliSeconds / 1000) ceiling
				  max: 0 ]
		  ifFalse: [ 0 ]
]

{ #category : 'accessing' }
PCGame >> server: aGameServer [

	server := aGameServer.
	server game: self
]

{ #category : 'accessing' }
PCGame >> session [
	^ session
]

{ #category : 'broadcast' }
PCGame >> sessionResults [
	| families |
	families := self householdsWithPlayer.
	^ Dictionary new
		at: 'type' put: 'results';
		at: 'session' put: session;
		at: 'rounds' put: self cormasModel currentStep - 1;
		at: 'families' put: (families collect: [ :household |
			| gains |
			gains := household gains.
			Dictionary new
				at: 'name' put: (server nameFor: household);
				at: 'gains' put: gains asArray;
				at: 'total' put: household totalGain;
				at: 'deducted' put: household deductionCount;
				at: 'transferred' put: household transferred;
				at: 'stock' put: household stock;
				at: 'harvesters' put: (self harvesterResultsFor: household);
				yourself ]);
		at: 'ranger' put: rangerRounds asArray;
		yourself
]

{ #category : 'game flow' }
PCGame >> showProtection: cellIds [

	self cormasModel rangers first protect: cellIds.
	self refreshCormasUI.
	self broadcastProtection.
	server publishState
]

{ #category : 'initialization' }
PCGame >> startGame [
	self canStart ifFalse: [ ^ self ].
	self cormasModel nbFamilies: (server playersOf: PCHouseHoldRole) size.
	super startGame.
	server assignAgents.
	sessionStartedAt := DateAndTime now.
	self startRounds.
	self saveData: [ recorder saveGame: self ].
	self broadcastState.

]

{ #category : 'game flow' }
PCGame >> startHouseholdsTurn: aPhase [
	householdsWithMove := Set new.
	self saveData: [ recorder householdsTurnStarted: turnSeconds ].
	self waitForHouseholdsTurn: aPhase
]

{ #category : 'game flow' }
PCGame >> startRangerTurn: aPhase [

	self saveData: [ recorder rangerTurnStarted: turnSeconds ].
	"The new round is already sent with the time left"
	turnEndsAt := DateAndTime now + turnSeconds seconds.
	self beginNextRound.
	self waitForRangerTurn: aPhase
]

{ #category : 'game flow' }
PCGame >> startSecondSession [
	(self phase = 'ended' and: [ session ~= 2 ]) ifFalse: [ ^ 'notReady' ].
	previousSessions add: self sessionResults.
	self initializeSimulation.
	(self cormasModel parameters detect: [ :p | p name = #maxSteps ]) setDefaultValueFor: self cormasModel.
	finished := false.
	rangerRounds := OrderedCollection new.
	householdsWithMove := Set new.
	server assignAgents.
	session := 2.
	sessionStartedAt := DateAndTime now.
	recorder newSession.
	rounds := OrderedCollection new.
	self startRounds.
	server broadcast: (Dictionary new
		at: 'type' put: 'sessionStarted';
		at: 'session' put: session;
		at: 'maxRounds' put: self cormasModel maxSteps;
		yourself).
	server broadcastStartGame.
	self broadcastState.
	^ 'ok'

]

{ #category : 'as yet unclassified' }
PCGame >> stateFor: aClient [
	| model isHousehold household hidden state phase |
	model := self cormasModel.
	phase := self phase.
	isHousehold := aClient role = PCHouseHoldRole.
	isHousehold ifTrue: [ household := server agentFor: aClient ].

	hidden := phase = 'householdsTurn' or: [ phase = 'householdsDone' ].

	state := Dictionary new
		at: 'type' put: 'state';
		at: 'role' put: aClient role roleName;
		at: 'phase' put: phase;
		at: 'session' put: session;
		at: 'harvesterCount' put: (isHousehold ifTrue: [ household harvesters size ] ifFalse: [ 0 ]);
		at: 'deductions' put: (isHousehold ifTrue: [ household deductionCount ] ifFalse: [ 0 ]);
		at: 'transfers' put: (isHousehold
			ifTrue: [ household transfers asArray collect: [ :each | self messageOfTransfer: each ] ]
			ifFalse: [ #() ]);
		at: 'round' put: self roundOnScreen;
		at: 'turn' put: (phase = 'rangerTurn'
			ifTrue: [ 'ranger' ]
			ifFalse: [ phase = 'householdsTurn' ifTrue: [ 'households' ] ifFalse: [ '' ] ]);
		at: 'secondsLeft' put: self secondsLeft;
		at: 'submitted' put: (isHousehold and: [ householdsWithMove includes: household ]);
		at: 'biomass' put: (model cells collect: #biomassLevel) asArray;
		at: 'birds' put: (model cells collect: [ :c |
			Dictionary new
				at: 'adults' put: ((c occupantsOfClass: PCBird) count: [ :b | b state = #adult ]);
				at: 'newborns' put: ((c occupantsOfClass: PCBird) count: [ :b | b state = #newborn ]);
				yourself ]) asArray;
		at: 'protection' put: (model cells collect: [ :c |
			c isProtected and: [ isHousehold not or: [ phase ~= 'rangerTurn' ] ] ]) asArray;
		at: 'harvesters' put: (model cells collect: [ :c |
			| here mine |
			here := c occupantsOfClass: PCHarvester.
			mine := isHousehold
				ifTrue: [ here count: [ :h | h household == household ] ]
				ifFalse: [ 0 ].
			Dictionary new
				at: 'mine' put: mine;
				at: 'others' put: (hidden ifTrue: [ 0 ] ifFalse: [ here size - mine ]);
				yourself ]) asArray;
		yourself.

	aClient role = PCGameMasterRole ifTrue: [
		^ state
			at: 'maxRounds' put: model maxSteps;
			at: 'moves' put: self moves;
			at: 'transfers' put: (self transfers collect: [ :each | self messageOfTransfer: each ]);
			at: 'results' put: self resultsMessage;
			yourself ].

	"Game over: the final tables"
		finished ifTrue: [
		^ state
			at: 'finalResults' put: (self resultsMessage at: 'ranger' put: rangerRounds asArray; at: 'session'   put: session; yourself);
			yourself ].

	(isHousehold and: [ (#('ready' 'regenerated' 'ended') includes: phase) and: [ household gains notEmpty ] ]) ifTrue: [
		state at: 'roundResult' put: (self roundResultOf: household) ].
	^ state
]

{ #category : 'transfers' }
PCGame >> transfer: units from: giverIndex to: receiverIndex [
	"Move units of biomass from the stock of one family to the stock of another, in the round the game master sees. Before the first harvest, it belongs to round 1"

	| households giver receiver transfer |
	self isInLobby ifTrue: [ ^ 'notReady' ].
	households := self cormasModel households asArray.
	giver := households at: giverIndex ifAbsent: [ ^ 'notReady' ].
	receiver := households at: receiverIndex ifAbsent: [ ^ 'notReady' ].
	(giver == receiver or: [ units < 1 ]) ifTrue: [ ^ 'notReady' ].
	lastTransferNumber := self lastTransferNumber + 1.
	transfer := PCTransfer
		            number: lastTransferNumber
		            round: (self roundOnScreen max: 1)
		            units: units
		            from: giver
		            to: receiver.
	giver addTransfer: transfer.
	receiver addTransfer: transfer.
	self
		changedTransfer: transfer
		by: [ recorder transferAdded: transfer of: self ].
	^ 'ok'
]

{ #category : 'transfers' }
PCGame >> transfers [
	"The transfers of this session, in the order they were made"

	^ (self cormasModel households flatCollect: #transfers) asSet asArray
		  sort: [ :a :b | a number <= b number ]
]

{ #category : 'deductions' }
PCGame >> undoDeductionOf: index [

	| household |
	household := self cormasModel households asArray
		             at: index
		             ifAbsent: [ ^ 'notReady' ].
	household deductionCount = 0 ifTrue: [ ^ 'notReady' ].
	self
		changedDeductionsOf: household
		by: -1
		inRound: household undoDeduction.
	^ 'ok'
]

{ #category : 'transfers' }
PCGame >> undoTransfer: aNumber [

	| transfer |
	transfer := self transfers
		            detect: [ :each | each number = aNumber ]
		            ifNone: [ ^ 'notReady' ].
	transfer giver removeTransfer: transfer.
	transfer receiver removeTransfer: transfer.
	self
		changedTransfer: transfer
		by: [ recorder transferRemoved: transfer of: self ].
	^ 'ok'
]

{ #category : 'game flow' }
PCGame >> waitForChoicesOf: aPhase [
	"Wait until every connected player of the turn has sent their choices. When the time is over, their phones send the choices made so far, so wait up to 3 more seconds for them"

	[ DateAndTime now < turnEndsAt and: [ aPhase hasEveryChoice not ] ]
		whileTrue: [ (Delay forMilliseconds: 500) wait ].
	[
		DateAndTime now < (turnEndsAt + 3 seconds) and: [
				aPhase hasEveryChoice not and: [
					(server playersOf: aPhase roles first) anySatisfy: #isConnected ] ] ]
		whileTrue: [ (Delay forMilliseconds: 100) wait ]
]

{ #category : 'game flow' }
PCGame >> waitForHouseholdsTurn: aPhase [
	"Announce the turn of the families, and end it when its time is over or when every connected family has moved"

	| round seconds |
	seconds := turnSeconds.
	round := self cormasModel currentStep.
	turnEndsAt := DateAndTime now + seconds seconds.
	[ [
		server broadcast: (Dictionary new
			at: 'type' put: 'turn';
			at: 'round' put: round;
			at: 'turn' put: 'households';
			at: 'seconds' put: seconds;
			yourself).

		server publishState.
		self waitForChoicesOf: aPhase.
		aPhase finishTurn.
		server broadcast: (Dictionary new
			at: 'type' put: 'turnEnded';
			at: 'round' put: round;
			at: 'turn' put: 'households';
			yourself).
		self broadcastState ]
			on: Error
			do: [ :e |
				aPhase finishTurn.
				Transcript crShow: 'Households turn crashed: ', e messageText ] ] forkNamed: 'Households turn'
]

{ #category : 'game flow' }
PCGame >> waitForRangerTurn: aPhase [
	"Announce the turn of the park manager, and end it when its time is over or when they protected cells"

	| round seconds |
	seconds := turnSeconds.
	round := self cormasModel currentStep.
	turnEndsAt := DateAndTime now + seconds seconds.
	[ [
		server broadcast: (Dictionary new
			at: 'type' put: 'turn';
			at: 'round' put: round;
			at: 'turn' put: 'ranger';
			at: 'seconds' put: seconds;
			yourself).
		self broadcastState.
		self waitForChoicesOf: aPhase.
		server broadcast: (Dictionary new
			at: 'type' put: 'turnEnded';
			at: 'round' put: round;
			at: 'turn' put: 'ranger';
			yourself) ]
			on: Error
			do: [ :e | Transcript crShow: 'Ranger turn crashed: ', e messageText ].
	aPhase finishTurn.
	server publishState ] forkNamed: 'Ranger turn'
]
