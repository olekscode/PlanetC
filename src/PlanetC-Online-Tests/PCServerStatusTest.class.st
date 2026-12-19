"
I test the checks of `PCServerStatus` that do not depend on the machine: the age of the last backup, results waiting to be saved and games that do not answer. Memory, disk and the certificate are checked on the server.

I need the test database of `PCDatabaseRecorderTest`, and I write backups in a folder of the temporary directory, which I delete afterwards.
"
Class {
	#name : 'PCServerStatusTest',
	#superclass : 'TestCase',
	#instVars : [
		'coordinator',
		'folder',
		'backups',
		'status'
	],
	#category : 'PlanetC-Online-Tests',
	#package : 'PlanetC-Online-Tests'
}

{ #category : 'running' }
PCServerStatusTest >> backupAt: aDateAndTime [
	"Leave a backup file named as bin/backup names it, with the time it was made"

	(backups / ('planetc-' , aDateAndTime asDate yyyymmdd , '-'
	  , (aDateAndTime hour printPaddedWith: $0 to: 2)
	  , (aDateAndTime minute printPaddedWith: $0 to: 2) , '.sql.gz'))
		ensureCreateFile
]

{ #category : 'running' }
PCServerStatusTest >> setUp [

	| environment database |
	super setUp.
	database := PCDatabase url: PCDatabaseRecorderTest databaseUrl.
	PCDatabaseRecorderTest newGameIn: database.
	database close.
	folder := FileSystem memory root / 'games'.
	folder ensureCreateDirectory.
	backups := FileLocator temp asFileReference
	           / 'planetc-status-test-backups'.
	backups
		ensureDeleteAll;
		ensureCreateDirectory.
	environment := {
		               ('PLANETC_DATABASE_URL'
		                -> PCDatabaseRecorderTest databaseUrl).
		               ('PLANETC_TOKEN_SECRET' -> 'test secret').
		               ('PLANETC_RELEASE' -> 'test').
		               ('PLANETC_BACKUPS_FOLDER' -> backups fullName).
		               ('PLANETC_ADDRESS' -> 'localhost') } asDictionary.
	coordinator := PCCoordinator
		               environment: environment
		               folder: folder
		               launcher:
		               (PCGameLauncherMock
			                folder: folder
			                environment: environment).
	status := PCServerStatus of: coordinator
]

{ #category : 'running' }
PCServerStatusTest >> tearDown [

	coordinator database close.
	backups ensureDeleteAll.
	super tearDown
]

{ #category : 'tests' }
PCServerStatusTest >> testBackupIsAProblemWhenMissingOrOld [

	self deny: status backupCheck isOk.
	self backupAt: DateAndTime now - 30 hours.
	self deny: status backupCheck isOk.
	self backupAt: DateAndTime now - 1 hour.
	self assert: status backupCheck isOk
]

{ #category : 'tests' }
PCServerStatusTest >> testResultsWaitingOrASilentGameAreProblems [

	self
		assert: status databaseCheck isOk;
		assert: status gamesCheck isOk.
	folder / 'K7M2.pending.ston' writeStreamDo: [ :stream |
		stream nextPutAll: '[]' ].
	folder / 'ZZZZ.ston' writeStreamDo: [ :stream |
			STON
				put: {
						('gameId' -> 1).
						('port' -> 8199).
						('creator' -> 'gm') } asDictionary
				onStream: stream ].
	status := PCServerStatus of: coordinator.
	self deny: status databaseCheck isOk.
	self deny: status gamesCheck isOk
]
