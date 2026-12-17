"
I test that a `PCLoginCookie` identifies the game master who logged in, and that a forged or expired cookie is refused.
"
Class {
	#name : 'PCLoginCookieTest',
	#superclass : 'TestCase',
	#category : 'PlanetC-Online-Tests',
	#package : 'PlanetC-Online-Tests'
}

{ #category : 'tests' }
PCLoginCookieTest >> testCookieNamesTheGameMasterWhoLoggedIn [

	| cookies gameMaster |
	cookies := PCLoginCookie secret: 'secret' asByteArray.
	gameMaster := cookies gameMasterFrom: (cookies cookieFor:
			               (PCGameMaster
				                login: 'Pierre Bommel; été'
				                isAdmin: true)).

	self
		assert: gameMaster login equals: 'Pierre Bommel; été';
		assert: gameMaster isAdmin
]

{ #category : 'tests' }
PCLoginCookieTest >> testForgedOrExpiredCookiesAreRefused [

	| cookies pierre cookie forged expired |
	cookies := PCLoginCookie secret: 'secret' asByteArray.
	pierre := PCGameMaster login: 'pierre.bommel' isAdmin: false.
	cookie := cookies cookieFor: pierre.
	forged := ((PCLoginCookie secret: 'other' asByteArray) cookieFor:
		           (PCGameMaster login: 'pierre.bommel' isAdmin: true))
		          copyUpTo: $..
	expired := (PCLoginCookie secret: 'secret' asByteArray)
		           validity: -1 second;
		           cookieFor: pierre.

	self
		assert: (cookies gameMasterFrom: cookie) login
		equals: 'pierre.bommel'.
	{
		((PCLoginCookie secret: 'other' asByteArray) cookieFor: pierre).
		(forged , '.' , (cookie copyAfter: $.)).
		expired.
		'pierre.bommel'.
		'' } do: [ :each |
		self should: [ cookies gameMasterFrom: each ] raise: PCLoginRefused ]
]
