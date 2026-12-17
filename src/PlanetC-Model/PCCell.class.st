Class {
	#name : 'PCCell',
	#superclass : 'CMCell',
	#instVars : [
		'biomassLevel',
		'isProtected',
		'nbNewBorns',
		'biomassToApply',
		'nonHarvestTime'
	],
	#category : 'PlanetC-Model',
	#package : 'PlanetC-Model'
}

{ #category : 'harvest' }
PCCell >> applyPendingHarvest [
	biomassToApply >= 0 ifTrue: [
		self biomassLevel: biomassToApply.
		biomassToApply := -1 ]
]

{ #category : 'accessing' }
PCCell >> aspectDefault: look [
	<aspect>
	| colors |
	colors := {
		CMColor white.
		CMColor fromHexString: '00FF00'.
		CMColor fromHexString: '00CC00'.
		CMColor fromHexString: '006400' }.
	look
		color: (colors at: biomassLevel + 1);
		borderColor: (isProtected ifTrue: [ CMColor red ] ifFalse: [ CMColor gray ]);
		borderThickness: (isProtected ifTrue: [ 0.02 ] ifFalse: [ 0.01 ])
]

{ #category : 'as yet unclassified' }
PCCell >> biomassAfterHarvest [
	^ biomassToApply >= 0
		ifTrue: [ biomassToApply ]
		ifFalse: [ biomassLevel ]
]

{ #category : 'accessing' }
PCCell >> biomassLevel [
	<probe>
	^ biomassLevel
]

{ #category : 'accessing' }
PCCell >> biomassLevel: aValue [

	biomassLevel := (0 max: aValue) min: 3
]

{ #category : 'accessing' }
PCCell >> biomassToApply [

	^ biomassToApply
]

{ #category : 'harvest' }
PCCell >> collectHarvest [
	| harvesters |
	biomassToApply := -1.
	harvesters := self occupantsOfClass: PCHarvester.
	harvesters isEmpty ifTrue: [ ^ self ].
	self isEmpty ifTrue: [ ^ self ].
	harvesters size = 1 ifTrue: [
		self hasEnoughBiomass
			ifTrue: [ harvesters first collect: 2 ]
			ifFalse: [ harvesters first collect: 1 ].
		^ self ].
	self isFull
		ifTrue: [
			(harvesters at: 1) collect: 2.
			(harvesters at: 2) collect: 1.
			biomassToApply := (harvesters size = 2 ifTrue: [ 1 ] ifFalse: [ 0 ]) ]
		ifFalse: [
			harvesters first collect: biomassLevel.
			biomassToApply := 0 ]
]

{ #category : 'testing' }
PCCell >> hasEnoughBiomass [
	^ biomassLevel >= 2
]

{ #category : 'testing' }
PCCell >> hasHarvesters [ 
    ^ self hasOccupantsOfClass: PCHarvester

]

{ #category : 'initialization' }
PCCell >> initialize [

	super initialize.
	biomassLevel := 0.
	isProtected := false.
	nonHarvestTime := 0.
	nbNewBorns := 0.
	biomassToApply := -1.
]

{ #category : 'testing' }
PCCell >> isEmpty [ 
	^ biomassLevel = 0

]

{ #category : 'testing' }
PCCell >> isFull [ 
	^ biomassLevel = 3 
]

{ #category : 'accessing' }
PCCell >> isProtected [
	<probe>
	^ isProtected
]

{ #category : 'accessing' }
PCCell >> isProtected: anObject [

	isProtected := anObject
]

{ #category : 'accessing' }
PCCell >> nbNewBorns [
	<probe>
	^ nbNewBorns
]

{ #category : 'accessing' }
PCCell >> nonHarvestTime [

	^ nonHarvestTime
]

{ #category : 'accessing' }
PCCell >> nonHarvestTime: anObject [

	nonHarvestTime := anObject
]

{ #category : 'biomass' }
PCCell >> regrowBiomass [
	"non-harvest time = 0 (harvested last turn) -> croissance +1, compteur +1
	 non-harvest time = 1 (harvested il y a 2 tours) -> stable, compteur +1
	 non-harvest time >= 2 -> déclin -1"
	self hasHarvesters ifTrue: [ ^ self ].
	nonHarvestTime = 0
		ifTrue: [
			self biomassLevel: (biomassLevel + 1 min: 3).
			nonHarvestTime := nonHarvestTime + 1 ]
		ifFalse: [
			nonHarvestTime = 1
				ifTrue: [
					nonHarvestTime := nonHarvestTime + 1 ]
				ifFalse: [
					self biomassLevel: (biomassLevel - 1 max: 0) ] ]
]

{ #category : 'updating' }
PCCell >> updateNewbornBirds [
	| disturbedCount disturbanceRate |
	self hasEnoughBiomass ifFalse: [ ^ nbNewBorns := 0 ].
	self hasHarvesters ifTrue: [ ^ nbNewBorns := 0 ].

	disturbedCount := self neighbourhood count: [ :c | c hasHarvesters ].
	disturbanceRate := disturbedCount / self neighbourhood size asFloat.

	nbNewBorns := disturbanceRate >= 0.5
		ifTrue: [ 0 ]
		ifFalse: [
			disturbanceRate > 0.2
				ifTrue: [ 1 ]
				ifFalse: [ 2 ] ].

	nbNewBorns timesRepeat: [
		| bird |
		bird := self cormasModel newEntity: PCBird.
		bird state: #newborn.
		bird moveTo: self ]
]

{ #category : 'updating' }
PCCell >> updateNonHarvestTime [
	self hasHarvesters ifTrue: [ nonHarvestTime := 0 ]
]
