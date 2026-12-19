Class {
	#name : 'PCHouseholdsPhase',
	#superclass : 'PCTurnPhase',
	#category : 'PlanetC-Game-Phases',
	#package : 'PlanetC-Game',
	#tag : 'Phases'
}

{ #category : 'accessing' }
PCHouseholdsPhase >> accepts: aValue from: aPlayer [
	^ done not

]

{ #category : 'testing' }
PCHouseholdsPhase >> hasEveryChoice [

	^ game allRequiredActionsSubmitted
]

{ #category : 'accessing' }
PCHouseholdsPhase >> name [
	^ done
		ifTrue: [ 'householdsDone' ]
		ifFalse: [ 'householdsTurn' ]

]

{ #category : 'accessing' }
PCHouseholdsPhase >> resolve [
	game resolveHouseholdsTurn

]

{ #category : 'accessing' }
PCHouseholdsPhase >> roles [
	^ { PCHouseHoldRole }

]

{ #category : 'accessing' }
PCHouseholdsPhase >> start [
	game startHouseholdsTurn: self

]

{ #category : 'accessing' }
PCHouseholdsPhase >> submit: aValue from: aPlayer [
	| answer |
	answer := super submit: aValue from: aPlayer.
	answer = 'ok' ifTrue: [ game move: aValue for: (game server agentFor: aPlayer) ].
	^ answer

]
