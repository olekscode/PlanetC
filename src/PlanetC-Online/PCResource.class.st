"
I am something the server can run out of, such as memory or game ports: how much is free, out of how much, and how much must stay free for new games.

## Responsibility:

- I know my free and total amounts, and tell which share is used.
- I tell whether enough is free.
- I am unknown when the server could not read my amounts.

## Collaborators:

- `PCServerStatus` makes me from the facts of the machine.
- `PCStatusPage` draws me as a gauge.

## Public API and Key Messages

- `PCResource name:unit:needed:amounts:` creates me. The amounts are the free and the total one, or an empty array when they could not be read.
- `isKnown`, `isEnough`, `usedPercent`, `description`.

```
(PCResource name: 'Memory' unit: 'GB' needed: 1 amounts: #( 2.5 4 )) usedPercent ""38""
```
"
Class {
	#name : 'PCResource',
	#superclass : 'Object',
	#instVars : [
		'name',
		'free',
		'total',
		'needed',
		'unit'
	],
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'instance creation' }
PCResource class >> name: aName unit: aUnit needed: aNumber amounts: anArray [
	"Create a resource from its free and total amounts. The array is empty when they could not be read"

	^ self new
		  setName: aName
		  unit: aUnit
		  needed: aNumber
		  amounts: anArray
]

{ #category : 'private' }
PCResource >> amount: aNumber [

	^ aNumber isInteger
		  ifTrue: [ aNumber printString ]
		  ifFalse: [ aNumber printShowingDecimalPlaces: 1 ]
]

{ #category : 'accessing' }
PCResource >> description [

	self isKnown ifFalse: [ ^ 'unknown' ].
	^ (self amount: free) , ' ' , unit , ' free of '
	  , (self amount: total)
]

{ #category : 'accessing' }
PCResource >> free [

	^ free
]

{ #category : 'testing' }
PCResource >> isEnough [

	^ self isKnown and: [ free >= needed ]
]

{ #category : 'testing' }
PCResource >> isKnown [

	^ total > 0
]

{ #category : 'accessing' }
PCResource >> name [

	^ name
]

{ #category : 'accessing' }
PCResource >> needed [

	^ needed
]

{ #category : 'accessing' }
PCResource >> neededDescription [

	^ 'At least ' , (self amount: needed) , ' ' , unit , ' needed'
]

{ #category : 'initialization' }
PCResource >> setName: aName unit: aUnit needed: aNumber amounts: anArray [

	name := aName.
	unit := aUnit.
	needed := aNumber.
	free := anArray at: 1 ifAbsent: [ 0 ].
	total := anArray at: 2 ifAbsent: [ 0 ]
]

{ #category : 'accessing' }
PCResource >> usedPercent [

	^ total - free * 100 / total roundTo: 1
]
