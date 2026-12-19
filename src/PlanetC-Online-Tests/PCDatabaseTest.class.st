"
I test the game master accounts of `PCDatabase`. I need PostgreSQL 17 on port 55432, as described in the comment of `PCDatabaseRecorderTest`.
"
Class {
	#name : 'PCDatabaseTest',
	#superclass : 'TestCase',
	#instVars : [
		'database'
	],
	#category : 'PlanetC-Online-Tests',
	#package : 'PlanetC-Online-Tests'
}

{ #category : 'running' }
PCDatabaseTest >> setUp [

	super setUp.
	database := PCDatabase url: PCDatabaseRecorderTest databaseUrl.
	database execute: 'DROP SCHEMA public CASCADE; CREATE SCHEMA public'.
	database createSchema
]

{ #category : 'running' }
PCDatabaseTest >> tearDown [

	database close.
	super tearDown
]

{ #category : 'tests' }
PCDatabaseTest >> testGameMastersLogInWithTheirPassword [

	database
		saveGameMaster: 'pierre.bommel'
		password: 'Été l''an \ 🌳'
		isAdmin: false.
	database
		saveGameMaster: 'oleksandr.zaitsev'
		password: 'secret'
		isAdmin: true.
	"A hash copied from the original platform starts with $2y$"
	database execute: 'INSERT INTO game_masters (login, password_hash)
		VALUES (''souad.merbouti'', replace(crypt(''old'', gen_salt(''bf'', 10)), ''$2a$'', ''$2y$''))'.

	self deny:
		(database gameMasterLogin: 'pierre.bommel' password: 'Été l''an \ 🌳')
			isAdmin.
	self assert:
		(database gameMasterLogin: 'oleksandr.zaitsev' password: 'secret')
			isAdmin.
	self
		assert:
		(database gameMasterLogin: 'souad.merbouti' password: 'old') login
		equals: 'souad.merbouti'.
	#( #( 'pierre.bommel' 'été l''an \ 🌳' )
	   #( 'souad.merbouti' 'Old' ) #( 'nobody' 'secret' )
	   #( 'x'' OR true --' '' ) ) do: [ :each |
			self
				should: [
				database gameMasterLogin: each first password: each second ]
				raise: PCLoginRefused ]
]

{ #category : 'tests' }
PCDatabaseTest >> testOlderDatabaseGetsTheColumnsAddedSince [

	PCDatabaseRecorderTest newGameIn: database.
	database execute:
		'ALTER TABLE releases DROP COLUMN IF EXISTS frontend;
		ALTER TABLE games DROP COLUMN IF EXISTS is_test'.
	database createSchema.
	self
		assert: (database query:
				 'SELECT r.frontend, g.is_test FROM games g JOIN releases r ON r.id = g.release_id')
				records asArray
		equals: { #( '' false ) }
]

{ #category : 'tests' }
PCDatabaseTest >> testOnlyTheLastPasswordOfAnActiveAccountLogsIn [

	database
		saveGameMaster: 'pierre.bommel'
		password: 'first'
		isAdmin: false.
	database
		saveGameMaster: 'pierre.bommel'
		password: 'second'
		isAdmin: false.

	self
		should: [
		database gameMasterLogin: 'pierre.bommel' password: 'first' ]
		raise: PCLoginRefused.
	self
		assert:
		(database gameMasterLogin: 'pierre.bommel' password: 'second') login
		equals: 'pierre.bommel'.
	database execute: 'UPDATE game_masters SET disabled_at = now()'.
	self
		should: [
		database gameMasterLogin: 'pierre.bommel' password: 'second' ]
		raise: PCLoginRefused
]

{ #category : 'tests' }
PCDatabaseTest >> testReleaseSavedAgainKeepsItsFirstVersions [

	| versions |
	versions := {
		            ('planetc' -> 'aa81094').
		            ('frontend' -> '9449ac1').
		            ('cormas' -> '8c26027').
		            ('game_server' -> 'v0.3.0').
		            ('pharo' -> 'Pharo-13.1.0').
		            ('vm' -> '10.3.1').
		            ('libraries' -> 'P3 52ee2e9') } asDictionary.
	database saveRelease: '2026-12-18-aa81094' versions: versions.
	database saveRelease: '2026-12-18-aa81094' versions: (versions copy
			 at: 'planetc' put: 'other';
			 yourself).
	self
		assert: (database query:
				 'SELECT name, planetc, frontend, cormas, game_server, pharo, vm, libraries FROM releases')
				records asArray
		equals:
			{ #( '2026-12-18-aa81094' 'aa81094' '9449ac1' '8c26027' 'v0.3.0'
			   'Pharo-13.1.0' '10.3.1' 'P3 52ee2e9' ) }
]
