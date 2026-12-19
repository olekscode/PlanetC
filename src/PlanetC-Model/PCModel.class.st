Class {
	#name : 'PCModel',
	#superclass : 'CMModel',
	#instVars : [
		'nbFamilies',
		'currentStep',
		'maxSteps'
	],
	#category : 'PlanetC-Model',
	#package : 'PlanetC-Model'
}

{ #category : 'as yet unclassified' }
PCModel class >> modelName [

	^ 'PlanetC'
]

{ #category : 'accessing' }
PCModel class >> prefix [

	^ 'PC'
]

{ #category : 'as yet unclassified' }
PCModel >> applyActions [
	"Newborns left by a failed attempt"
	(self birds select: [ :bird | bird state = #newborn ]) do: [ :bird | self removeEntity: bird ].
	self households do: [ :h | h resetHarvest ].
	self cells do: [ :cell | cell collectHarvest ].
	self cells do: [ :cell | cell updateNewbornBirds ].
	self cells do: [ :cell | cell updateNonHarvestTime ].
	currentStep := currentStep + 1
]

{ #category : 'as yet unclassified' }
PCModel >> applyBiomassMatrix: aMatrix [
	| rows cols index |
	rows := 4.
	cols := 5.
	index := 0.
	1 to: rows do: [ :i |
		1 to: cols do: [ :j |
			index := index + 1.
			(self cellAt: i at: j) biomassLevel: (aMatrix at: index) ] ]
]

{ #category : 'as yet unclassified' }
PCModel >> biomass [ 
	<probeNamed: 'Total biomass' color: '61C38D'>
	^ self cells sum: [ :cell | cell biomassLevel ]


]

{ #category : 'as yet unclassified' }
PCModel >> biomassAfterHarvest [
	<probeNamed: 'Biomass after harvest' color: '2E7D32'>
	^ self cells sum: [ :cell | cell biomassAfterHarvest ]
]

{ #category : 'as yet unclassified' }
PCModel >> birds [
	^ self @@ PCBird
]

{ #category : 'accessing' }
PCModel >> currentStep [

	^ currentStep
]

{ #category : 'as yet unclassified' }
PCModel >> harvestedBiomass [ 
	<probeNamed: 'Total harvested biomass' color: 'B90E0A'>
	^ self harvesters sum: [ :harvester | harvester collectedBiomass ]

]

{ #category : 'initialization' }
PCModel >> harvesters [ 
	^ self @@ PCHarvester

]

{ #category : 'as yet unclassified' }
PCModel >> households [ 
	^ self @@ PCHousehold

]

{ #category : 'init' }
PCModel >> init [
	<init>
	self makeAgentsScatteredInCells.
	currentStep := 1.
	self createGridNumberOfRows: 4 numberOfColumns: 5 neighbourhood: 8 closed: true.
	self applyBiomassMatrix: self initialBiomassMatrix.
	self initializeHouseholds.
	self initializeRanger.

]

{ #category : 'as yet unclassified' }
PCModel >> initialBiomassMatrix [ 

	^ #( 
		1 1 2 1 1 
		2 0 2 3 2
		1 3 1 2 1
		1 3 1 0 2 )

]

{ #category : 'initialization' }
PCModel >> initializeHouseholds [
	1 to: nbFamilies do: [ :i |
		| household |
		household := self newEntity: PCHousehold.
		household tile: 'family' , (i - 1 \\ 20 + 1) printString.
		1 to: 20 // nbFamilies + (i <= (20 \\ nbFamilies) ifTrue: [ 1 ] ifFalse: [ 0 ]) do: [ :j |
			| harvester |
			harvester := self newEntity: PCHarvester.
			harvester household: household.
			household addHarvester: harvester ] ]
]

{ #category : 'initialization' }
PCModel >> initializeRanger [
	| ranger |
	ranger := self newEntity: PCRanger.
]

{ #category : 'initialization' }
PCModel >> installAdultBirds [
	self birds do: [ :b | self removeEntity: b ].
	(self cells select: [ :cell | cell hasEnoughBiomass ]) do: [ :cell |
		| bird |
		bird := self newEntity: PCBird.
		bird state: #adult.
		bird moveTo: cell ]

]

{ #category : 'accessing' }
PCModel >> maxSteps [
	<parameterIntegerMin: 5 max: 10 default: 10 >
	^ maxSteps
]

{ #category : 'accessing' }
PCModel >> maxSteps: anObject [

	maxSteps := anObject
]

{ #category : 'accessing' }
PCModel >> nbFamilies [ 
	<parameterIntegerDefault: 5>
	^ nbFamilies

]

{ #category : 'accessing' }
PCModel >> nbFamilies: anObject [

	nbFamilies := anObject
]

{ #category : 'as yet unclassified' }
PCModel >> rangers [ 
	^ self @@ PCRanger 

]

{ #category : 'stepping' }
PCModel >> step [
	<control>
	currentStep > maxSteps ifTrue: [ ^ self ].
	self updateEnvironment.
	self applyActions
]

{ #category : 'accessing' }
PCModel >> totalNewborns [
	<probeNamed: 'New borns' color: '2A9D8F'>
	^ self cells inject: 0 into: [ :sum :cell | sum + cell nbNewBorns ]

]

{ #category : 'as yet unclassified' }
PCModel >> updateEnvironment [
	self cells do: [ :cell | cell isProtected: false ].
"	self cells do: [ :cell | cell applyPendingHarvest ].
	currentStep = 1 ifFalse: [
		self cells do: [ :cell | cell regrowBiomass ] ]."
	self installAdultBirds.
	self households do: [ :h | h leaveHarvesters ]
]
