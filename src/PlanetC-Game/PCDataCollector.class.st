"
I record the games of Planet C in CSV files, one file per table, with family numbers instead of player names. I am the recorder that a `PCGame` uses unless it is given another one.

## Responsibility:

- I give each game and each session an id, and add it to every row.
- I save the game when it starts, and the state of the board, the harvest and the stocks after each round.
- I append rows to the files of my folder, and write their header first.

## Collaborators:

- `PCGame` sends me the messages below, and catches my errors so that the game goes on.
- `PCModel` gives me the cells, the families and the harvest of the round.

## Public API and Key Messages

A recorder of a game answers these messages:

- `newGame` and `newSession` start a new game or a new session.
- `saveGame:` records the game when it starts.
- `rangerTurnStarted:` and `householdsTurnStarted:` tell when a turn starts, with its seconds.
- `gameMasterMoved:` gives the harvesters the game master has just moved.
- `saveRound:of:` records a round that has just been calculated.
- `deductionsOf:changedBy:inRound:of:` changes the stocks of a family in a round already saved, when the game master deducts or undoes a deduction on its results.
- `transferAdded:of:` and `transferRemoved:of:` change the stocks of both families in a round already saved, when the game master transfers or undoes a transfer on its results. The stocks keep the units transferred in each round, not the transfers themselves.

Another recorder is given to a game before it starts:

```
game recorder: (PCDataCollector new folder: FileSystem memory root; yourself).
game newGame
```

## Internal Representation

- `folder`: a `FileReference` to the folder of the CSV files, by default `planetc-data` in the image folder.
- `gameId`, `sessionId`: short random ids, as strings.
"
Class {
	#name : 'PCDataCollector',
	#superclass : 'Object',
	#instVars : [
		'folder',
		'gameId',
		'sessionId'
	],
	#category : 'PlanetC-Game-Data',
	#package : 'PlanetC-Game',
	#tag : 'Data'
}

{ #category : 'private' }
PCDataCollector >> changeStocksBy: aTransfer times: aSign of: aGame [

	{
		aTransfer giver.
		aTransfer receiver } do: [ :family |
			| units |
			units := (aTransfer unitsFor: family) * aSign.
			self
				changeStocksOf: family
				fromRound: aTransfer round
				by: units
				counting: units
				in: 'transferred'
				of: aGame ]
]

{ #category : 'private' }
PCDataCollector >> changeStocksOf: aHousehold fromRound: round by: stockChange counting: units in: columnName of: aGame [
	"Add stockChange to the stocks of the family in the saved round and in the saved rounds after it, and units to the column of the round"

	| file family lines keys rows |
	file := folder / 'family_stocks.csv'.
	family := (aGame cormasModel households asArray indexOf: aHousehold)
		          printString.
	lines := file contents lines.
	keys := lines first splitOn: $,.
	rows := lines allButFirst collect: [ :line |
			        (keys
				         with: (line splitOn: $,)
				         collect: [ :key :value | key -> value ])
				        asOrderedDictionary ].
	(rows select: [ :row |
			 (row at: 'game_id') = gameId and: [
					 (row at: 'session_id') = sessionId and: [
							 (row at: 'family') = family and: [
								 (row at: 'round_id') asInteger >= round ] ] ] ]) do: [ :row |
			row at: 'stock' put: (row at: 'stock') asInteger + stockChange.
			(row at: 'round_id') asInteger = round ifTrue: [
				row at: columnName put: (row at: columnName) asInteger + units ] ].
	file ensureDelete.
	self write: rows to: 'family_stocks'
]

{ #category : 'recording' }
PCDataCollector >> deductionsOf: aHousehold changedBy: units inRound: round of: aGame [
	"Rewrite the stocks of the family in the saved round of the deductions and in the saved rounds after it"

	self
		changeStocksOf: aHousehold
		fromRound: round
		by: units negated
		counting: units
		in: 'deducted'
		of: aGame
]

{ #category : 'accessing' }
PCDataCollector >> folder [
	^ folder
]

{ #category : 'accessing' }
PCDataCollector >> folder: aFileReference [
	folder := aFileReference asFileReference
]

{ #category : 'accessing' }
PCDataCollector >> gameId [
	^ gameId
]

{ #category : 'recording' }
PCDataCollector >> gameMasterMoved: someHarvesters [
	"The CSV files do not keep the corrections of the game master"

	
]

{ #category : 'recording' }
PCDataCollector >> householdsTurnStarted: seconds [
	"The CSV files do not keep timers"

	
]

{ #category : 'initialization' }
PCDataCollector >> initialize [
	super initialize.
	folder := (FileLocator imageDirectory / 'planetc-data') asFileReference.
	self newGame
]

{ #category : 'instance creation' }
PCDataCollector >> newGame [
	gameId := UUID new asString first: 8.
	self newSession
]

{ #category : 'instance creation' }
PCDataCollector >> newSession [
	sessionId := UUID new asString first: 8
]

{ #category : 'recording' }
PCDataCollector >> rangerTurnStarted: seconds [
	"The CSV files do not keep timers"

	
]

{ #category : 'accessing' }
PCDataCollector >> row: associations [
	^ ({ 'game_id' -> gameId. 'session_id' -> sessionId } , associations) asOrderedDictionary
]

{ #category : 'accessing' }
PCDataCollector >> saveCellStates: round of: aGame [

	self
		write: (aGame cormasModel cells withIndexCollect: [ :cell :id |
					 self row: {
							 ('round_id' -> round).
							 ('cell_id' -> id).
							 ('is_protected' -> cell isProtected).
							 ('biomass' -> cell biomassLevel).
							 ('newborns' -> cell nbNewBorns).
							 ('protection_changed_by_game_master'
							  -> (aGame isProtectionChangedByGameMasterAt: id)) } ])
		to: 'cell_states'
]

{ #category : 'accessing' }
PCDataCollector >> saveFamilyStocks: round of: aGame [

	self
		write:
			(aGame cormasModel households asArray withIndexCollect: [ :family :f |
					 self row: {
							 ('round_id' -> round).
							 ('family' -> f).
							 ('stock' -> family stock).
							 ('deducted' -> (family deductionsIn: round)).
							 ('transferred' -> (family transferredIn: round)) } ])
		to: 'family_stocks'
]

{ #category : 'recording' }
PCDataCollector >> saveGame: aGame [
	| now |
	now := DateAndTime now .
	self
		write: { {
			'game_id' -> gameId.
			'organization_name' -> ''.             
			'description' -> 'PlanetC'.            
			'business_type' -> ''.                
			'game_type' -> ''.                    
			'development_diff' -> ''.          
			'conservation_diff' -> ''.           
			'is_valid' -> ''.
			'created_by' -> ''.                  
			'status' -> 'active'.                 
			'created_at' -> DateAndTime now .
			'updated_at' -> DateAndTime now  } asOrderedDictionary }
		to: 'games'
]

{ #category : 'accessing' }
PCDataCollector >> saveHarvesters: round of: aGame [
	| cells rows |
	cells := aGame cormasModel cells.
	rows := OrderedCollection new.
	aGame cormasModel households asArray withIndexDo: [ :family :f |
		family harvesters withIndexDo: [ :harvester :h |
			rows add: (self row: {
				'round_id' -> round.
				'family' -> f.
				'harvester_id' -> h.
				'cell_id' -> (harvester cell ifNotNil: [ :c | cells indexOf: c ]).
				'biomass_qty' -> harvester collectedBiomass }) ] ].
	self write: rows to: 'harvesters'
]

{ #category : 'accessing' }
PCDataCollector >> saveRound: round of: aGame [
	self
		saveCellStates: round of: aGame;
		saveRoundResults: round of: aGame;
		saveHarvesters: round of: aGame;
		saveFamilyStocks: round of: aGame
]

{ #category : 'accessing' }
PCDataCollector >> saveRoundResults: round of: aGame [
	| model |
	model := aGame cormasModel.
	self
		write: { self row: {
			'round_id' -> round.
			'total_harvest' -> model harvestedBiomass.
			'final_biomass' -> model biomassAfterHarvest.
			'total_newborns' -> model totalNewborns.
			'end_time_at' -> DateAndTime now  } }
		to: 'round_results'
]

{ #category : 'accessing' }
PCDataCollector >> sessionId [
	^ sessionId
]

{ #category : 'recording' }
PCDataCollector >> transferAdded: aTransfer of: aGame [
	"Rewrite the stocks of both families in the saved round of the transfer and in the saved rounds after it"

	self changeStocksBy: aTransfer times: 1 of: aGame
]

{ #category : 'recording' }
PCDataCollector >> transferRemoved: aTransfer of: aGame [
	"Rewrite the stocks of both families in the saved round of the undone transfer and in the saved rounds after it"

	self changeStocksBy: aTransfer times: -1 of: aGame
]

{ #category : 'writing' }
PCDataCollector >> write: rows to: fileName [
	| file |
	rows ifEmpty: [ ^ self ].
	folder ensureCreateDirectory.
	file := folder / (fileName , '.csv').
	file exists ifFalse: [
		file writeStreamDo: [ :s | s << (',' join: rows first keys); lf ] ].
	file writeStreamDo: [ :s |
		s setToEnd.
		rows do: [ :row | s << (',' join: (row values collect: #asString)); lf ] ]
]
