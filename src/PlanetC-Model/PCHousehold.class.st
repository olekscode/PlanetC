Class {
	#name : 'PCHousehold',
	#superclass : 'CMAgent',
	#instVars : [
		'tile',
		'gains',
		'harvesters',
		'deductions',
		'transfers'
	],
	#category : 'PlanetC-Model',
	#package : 'PlanetC-Model'
}

{ #category : 'initialization' }
PCHousehold >> addHarvester: aHarvester [
	harvesters add: aHarvester
]

{ #category : 'transfers' }
PCHousehold >> addTransfer: aTransfer [

	self transfers add: aTransfer
]

{ #category : 'deductions' }
PCHousehold >> deductIn: aRound [
	"Take 1 unit of biomass from the stock, in the round the game master sees"

	self deductions add: aRound
]

{ #category : 'deductions' }
PCHousehold >> deductionCount [

	^ self deductions size
]

{ #category : 'deductions' }
PCHousehold >> deductions [
	"A family written to its game file before there were deductions has none"

	^ deductions ifNil: [ deductions := OrderedCollection new ]
]

{ #category : 'deductions' }
PCHousehold >> deductionsIn: aRound [

	^ self deductions occurrencesOf: aRound
]

{ #category : 'initialization' }
PCHousehold >> gains [
	^ gains
]

{ #category : 'initialization' }
PCHousehold >> harvesters [
	^ harvesters asArray
]

{ #category : 'initialization' }
PCHousehold >> initialize [

	super initialize.
	gains := OrderedCollection new.
	harvesters := OrderedCollection new.
	deductions := OrderedCollection new.
	transfers := OrderedCollection new
]

{ #category : 'removing' }
PCHousehold >> leaveHarvesters [
	harvesters do: [ :harvester | harvester leave ]
]

{ #category : 'moving' }
PCHousehold >> moveHarvestersTo: cellIds [
	"An id of 0 means that the harvester is not placed.
	Harvesters on a cell are served in order of arrival."

	| cells |
	cells := self cormasModel cells.
	harvesters withIndexDo: [ :harvester :index |
		| cellId |
		cellId := cellIds at: index ifAbsent: [ 0 ].
		cellId = 0
			ifTrue: [ harvester leave ]
			ifFalse: [
				harvester cell == (cells at: cellId) ifFalse: [
					harvester moveTo: (cells at: cellId) ] ] ]
]

{ #category : 'initialization' }
PCHousehold >> recordGain [
	harvesters do: [ :harvester | harvester recordGain ].
	gains add: (harvesters inject: 0 into: [ :sum :harvester | sum + harvester collectedBiomass ])
]

{ #category : 'transfers' }
PCHousehold >> removeTransfer: aTransfer [

	self transfers remove: aTransfer
]

{ #category : 'initialization' }
PCHousehold >> resetHarvest [
	harvesters do: [ :harvester | harvester resetHarvest ]

]

{ #category : 'accessing' }
PCHousehold >> stock [
	"What was harvested, minus what the harvesters ate and what the game master deducted, plus what the family received from others and minus what it gave"

	^ self totalGain - (gains size * harvesters size)
	  - self deductionCount + self transferred
]

{ #category : 'accessing' }
PCHousehold >> stockAfterRound: aRound [
	"The stock saved at the end of aRound: what was harvested and eaten until then, and the deductions and transfers of the rounds up to aRound"

	^ ((gains first: aRound) inject: 0 into: [ :sum :each | sum + each ])
	  - (aRound * harvesters size)
	  - (self deductions count: [ :each | each <= aRound ])
	  +
		  ((self transfers select: [ :each | each round <= aRound ]) sum: [
			   :each | each unitsFor: self ])
]

{ #category : 'accessing' }
PCHousehold >> tile [

	^ tile
]

{ #category : 'accessing' }
PCHousehold >> tile: anObject [

	tile := anObject
]

{ #category : 'accessing' }
PCHousehold >> totalGain [
	^ gains inject: 0 into: [ :sum :each | sum + each ]
]

{ #category : 'transfers' }
PCHousehold >> transferred [
	"The units received minus the units given"

	^ self transfers sum: [ :each | each unitsFor: self ]
]

{ #category : 'transfers' }
PCHousehold >> transferredIn: aRound [

	^ (self transfers select: [ :each | each round = aRound ]) sum: [
		  :each | each unitsFor: self ]
]

{ #category : 'transfers' }
PCHousehold >> transfers [
	"A family written to its game file before there were transfers has none"

	^ transfers ifNil: [ transfers := OrderedCollection new ]
]

{ #category : 'deductions' }
PCHousehold >> undoDeduction [
	"Give back the last unit deducted, and answer its round"

	^ self deductions removeLast
]
