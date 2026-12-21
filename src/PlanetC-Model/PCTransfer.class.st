"
I am a transfer of units of biomass from the stock of one family to the stock of another, which the game master makes from backstage, for example to settle a deal between families.

## Responsibility:

- I know my number in the game, my round, the giving and the receiving `PCHousehold`, my units and when I was made.
- I tell a family how I change its stock: minus my units for the giver, plus for the receiver.
- I change stocks only, never harvests, as the transfers of the original app.

## Collaborators:

- `PCHousehold` keeps the transfers it gives or receives, and adds them to its stock.
- `PCGame` creates me, numbers me and undoes me.

## Public API and Key Messages

- `PCTransfer number:round:units:from:to:` creates me, made now.
- `unitsFor:` answers how I change the stock of a family.
- `number`, `round`, `giver`, `receiver`, `units`, `time`.

```
| ana ben transfer |
ana := PCHousehold new.
ben := PCHousehold new.
transfer := PCTransfer number: 1 round: 3 units: 2 from: ana to: ben.
transfer unitsFor: ben. ""2""
```

## Internal Representation

- `number`: an integer that no other transfer of the game has, even an undone one.
- `round`: the round on the game master's screen when I was made.
- `time`: a `DateAndTime`.

"
Class {
	#name : 'PCTransfer',
	#superclass : 'Object',
	#instVars : [
		'number',
		'round',
		'giver',
		'receiver',
		'units',
		'time'
	],
	#category : 'PlanetC-Model',
	#package : 'PlanetC-Model'
}

{ #category : 'instance creation' }
PCTransfer class >> number: aNumber round: aRound units: someUnits from: aGiver to: aReceiver [

	^ self new
		  setNumber: aNumber
		  round: aRound
		  units: someUnits
		  from: aGiver
		  to: aReceiver
]

{ #category : 'accessing' }
PCTransfer >> giver [

	^ giver
]

{ #category : 'accessing' }
PCTransfer >> number [

	^ number
]

{ #category : 'accessing' }
PCTransfer >> receiver [

	^ receiver
]

{ #category : 'accessing' }
PCTransfer >> round [

	^ round
]

{ #category : 'initialization' }
PCTransfer >> setNumber: aNumber round: aRound units: someUnits from: aGiver to: aReceiver [

	number := aNumber.
	round := aRound.
	units := someUnits.
	giver := aGiver.
	receiver := aReceiver.
	time := DateAndTime now
]

{ #category : 'accessing' }
PCTransfer >> time [

	^ time
]

{ #category : 'accessing' }
PCTransfer >> units [

	^ units
]

{ #category : 'accessing' }
PCTransfer >> unitsFor: aHousehold [
	"How I change the stock of aHousehold"

	aHousehold == receiver ifTrue: [ ^ units ].
	aHousehold == giver ifTrue: [ ^ units negated ].
	^ 0
]
