"
I am the result of one check of the server, as the status page shows it: what was checked, whether it is fine, and a sentence in plain words.

## Responsibility:

- I know the name of the check, whether it passed and its explanation.
- I print myself as one line of the copied report.

## Collaborators:

- `PCServerStatus` makes me.
- `PCCoordinator` shows me on its status page.

## Public API and Key Messages

- `PCCheck name:ok:explanation:` creates me.
- `name`, `isOk`, `explanation`.

```
PCCheck name: 'Last backup' ok: true explanation: 'Last backup 3 hours ago'
```
"
Class {
	#name : 'PCCheck',
	#superclass : 'Object',
	#instVars : [
		'name',
		'isOk',
		'explanation'
	],
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'instance creation' }
PCCheck class >> name: aName ok: aBoolean explanation: aString [

	^ self new setName: aName ok: aBoolean explanation: aString
]

{ #category : 'accessing' }
PCCheck >> explanation [

	^ explanation
]

{ #category : 'accessing' }
PCCheck >> isOk [

	^ isOk
]

{ #category : 'accessing' }
PCCheck >> name [

	^ name
]

{ #category : 'printing' }
PCCheck >> printOn: aStream [

	aStream
		nextPutAll: (isOk
				 ifTrue: [ 'OK  ' ]
				 ifFalse: [ 'NO  ' ]);
		nextPutAll: name;
		nextPutAll: ': ';
		nextPutAll: explanation
]

{ #category : 'initialization' }
PCCheck >> setName: aName ok: aBoolean explanation: aString [

	name := aName.
	isOk := aBoolean.
	explanation := aString
]
