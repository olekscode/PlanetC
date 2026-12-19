Class {
	#name : 'PCRangerPhase',
	#superclass : 'PCTurnPhase',
	#category : 'PlanetC-Game-Phases',
	#package : 'PlanetC-Game',
	#tag : 'Phases'
}

{ #category : 'testing' }
PCRangerPhase >> hasEveryChoice [

	^ done
]

{ #category : 'accessing' }
PCRangerPhase >> name [
	^ done
		ifTrue: [ 'rangerDone' ]
		ifFalse: [ 'rangerTurn' ]

]

{ #category : 'accessing' }
PCRangerPhase >> roles [
	^ { PCRangerRole }

]

{ #category : 'accessing' }
PCRangerPhase >> start [
	game startRangerTurn: self

]

{ #category : 'accessing' }
PCRangerPhase >> submit: aValue from: aPlayer [
	| answer |
	answer := super submit: aValue from: aPlayer.
	answer = 'ok' ifTrue: [
		game protect: aValue.
		self finishTurn ].
	^ answer

]
