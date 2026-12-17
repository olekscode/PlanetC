Class {
	#name : 'PCHousehold',
	#superclass : 'CMAgent',
	#instVars : [
		'tile',
		'gains',
		'harvesters'
	],
	#category : 'PlanetC-Model',
	#package : 'PlanetC-Model'
}

{ #category : 'initialization' }
PCHousehold >> addHarvester: aHarvester [
	harvesters add: aHarvester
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
	harvesters := OrderedCollection new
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

{ #category : 'initialization' }
PCHousehold >> resetHarvest [
	harvesters do: [ :harvester | harvester resetHarvest ]

]

{ #category : 'accessing' }
PCHousehold >> stock [
	^ self totalGain - (gains size * harvesters size)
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
