"
I save the SQL of one game of Planet C online in its `PCDatabase`, in my own Pharo process, so that the game never waits for the database and goes on when it is down.

## Responsibility:

- I keep every SQL string I am given in a file until it is saved, so that nothing is lost when the database is down or my process ends.
- I save the strings in the order they came, and try again every 10 seconds after a failure.
- When I am created on a file left by an earlier process, I take up the strings it holds.

## Collaborators:

- `PCDatabaseRecorder` gives me the SQL of the players and of each round.
- `PCDatabase` runs the SQL. It may run a string twice, which is harmless, because every insert ignores a row that is already stored.

## Public API and Key Messages

- `PCDatabaseSaver database:file:` creates me, with the pending SQL of the file if it exists.
- `start` starts my process, `stop` ends it and closes the connection.
- `save:` keeps a SQL string and wakes up my process to save it.
- `savePending` saves what is pending, until the first failure.
- `saveAllPending` waits until everything pending is saved, for a game that ends.

```
| saver |
saver := PCDatabaseSaver
	database: (PCDatabase url: 'psql://planetc:planetc@localhost:55432/planetc_test')
	file: FileLocator imageDirectory / 'game-1-pending.ston'.
saver start.
saver save: 'SELECT 1'.
saver stop
```

## Internal Representation

- `pending`: the SQL strings not saved yet, oldest first. The file holds them as a STON array, and is deleted when none are left.
- `mutex`: guards `pending` and the file, which the game and my process both change.
- `saving`: lets one process at a time send the pending SQL, my own or the one that closes the game, so that each statement is sent once and in order. `save:` never waits for it.
- `wakeUp`: a semaphore signalled by `save:`.
- `process`: my process, at background priority.

### Implementation Points

- After a failure I close the connection, so that the next try opens a new one, and I show the error on the `Transcript`, as `PCGame>>saveData:` does.
"
Class {
	#name : 'PCDatabaseSaver',
	#superclass : 'Object',
	#instVars : [
		'database',
		'file',
		'pending',
		'mutex',
		'wakeUp',
		'process',
		'saving'
	],
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'instance creation' }
PCDatabaseSaver class >> database: aDatabase file: aFileReference [

	^ self new database: aDatabase file: aFileReference
]

{ #category : 'initialization' }
PCDatabaseSaver >> database: aDatabase file: aFileReference [
	"Take up the SQL left in the file, which was not saved before my process ended"

	database := aDatabase.
	file := aFileReference.
	pending := file exists
		           ifTrue: [
		           (STON fromString: file contents) asOrderedCollection ]
		           ifFalse: [ OrderedCollection new ].
	mutex := Mutex new.
	saving := Mutex new.
	wakeUp := Semaphore new
]

{ #category : 'saving' }
PCDatabaseSaver >> save: sql [
	"Keep sql in the file until it is saved, and wake up my process to save it"

	mutex critical: [
			pending add: sql.
			self writeFile ].
	wakeUp signal
]

{ #category : 'saving' }
PCDatabaseSaver >> saveAllPending [
	"Save everything pending before the process ends, trying again every 10 seconds while the database does not answer"

	[
		self savePending.
		mutex critical: [ pending isEmpty ] ] whileFalse: [
		(Delay forSeconds: 10) wait ]
]

{ #category : 'saving' }
PCDatabaseSaver >> savePending [
	"Save the pending SQL in order. At the first failure, the rest stays pending until the next try. One process saves at a time: my own, or the one that closes the game"

	saving critical: [
			[
				[ mutex critical: [ pending isEmpty ] ] whileFalse: [
						database execute: (mutex critical: [ pending first ]).
						mutex critical: [
								pending removeFirst.
								self writeFile ] ] ]
				on: Error
				do: [ :e |
						Transcript crShow:
							'PlanetC data not saved yet: ' , e messageText.
						database close ] ]
]

{ #category : 'running' }
PCDatabaseSaver >> start [
	"Save in my own process, so that the game never waits for the database. Try again every 10 seconds while something is pending"

	process := [
		           [
			           self savePending.
			           wakeUp waitTimeoutSeconds: 10 ] repeat ]
		           forkAt: Processor userBackgroundPriority
		           named: 'Planet C database saver'
]

{ #category : 'running' }
PCDatabaseSaver >> stop [

	process ifNotNil: [ process terminate ].
	database close
]

{ #category : 'private' }
PCDatabaseSaver >> writeFile [

	pending ifEmpty: [ file ensureDelete ] ifNotEmpty: [
			file
				ensureDelete;
				writeStreamDo: [ :stream |
					STON put: pending asArray onStream: stream ] ]
]
