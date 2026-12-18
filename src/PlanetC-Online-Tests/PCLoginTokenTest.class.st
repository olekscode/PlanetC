"
I test that a `PCLoginToken` identifies the game master who logged in, and that a forged or expired token is refused.
"
Class {
	#name : 'PCLoginTokenTest',
	#superclass : 'TestCase',
	#category : 'PlanetC-Online-Tests',
	#package : 'PlanetC-Online-Tests'
}

{ #category : 'tests' }
PCLoginTokenTest >> testForgedOrExpiredTokensAreRefused [

	| tokens pierre token forged expired |
	tokens := PCLoginToken secret: 'secret' asByteArray.
	pierre := PCGameMaster login: 'pierre.bommel' isAdmin: false.
	token := tokens tokenFor: pierre.
	forged := ((PCLoginToken secret: 'other' asByteArray) tokenFor:
		           (PCGameMaster login: 'pierre.bommel' isAdmin: true))
		          copyUpTo: $..
	expired := (PCLoginToken secret: 'secret' asByteArray)
		           validity: -1 second;
		           tokenFor: pierre.

	self
		assert: (tokens gameMasterFrom: token) login
		equals: 'pierre.bommel'.
	{
		((PCLoginToken secret: 'other' asByteArray) tokenFor: pierre).
		(forged , '.' , (token copyAfter: $.)).
		expired.
		'pierre.bommel'.
		'' } do: [ :each |
		self should: [ tokens gameMasterFrom: each ] raise: PCLoginRefused ]
]

{ #category : 'tests' }
PCLoginTokenTest >> testTokenNamesTheGameMasterWhoLoggedIn [

	| tokens gameMaster |
	tokens := PCLoginToken secret: 'secret' asByteArray.
	gameMaster := tokens gameMasterFrom: (tokens tokenFor:
			               (PCGameMaster
				                login: 'Pierre Bommel; été'
				                isAdmin: true)).

	self
		assert: gameMaster login equals: 'Pierre Bommel; été';
		assert: gameMaster isAdmin
]
