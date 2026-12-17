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
	database := PCDatabase url: PCDatabaseRecorderTest new databaseUrl.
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
