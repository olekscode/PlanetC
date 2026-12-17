"
I make and read the login cookie of the game masters of Planet C online. The coordinator gives the cookie when a game master logs in. The game processes read it, so that they can tell the creator of a game, or an administrator, from anyone else without asking the database.

## Responsibility:

- I write in a cookie who logged in, whether they are an administrator and when the cookie expires, and sign it with a secret.
- I read a cookie back, and refuse it if it was not signed with my secret, was changed, or has expired.
- I make cookies valid for 7 days, so that a game is never stopped because its game master must log in again in the middle of it.

## Collaborators:

- `PCGameMaster` is what I put in a cookie and read from it.
- `PCLoginRefused` is signaled when a cookie cannot be trusted.
- `HMAC` and `SHA256` sign the cookie.

## Public API and Key Messages

- `PCLoginCookie secret:` creates me, with the secret shared by the coordinator and the games, as a `ByteArray`.
- `cookieFor:` answers the value of the cookie of a game master.
- `gameMasterFrom:` answers the game master of a cookie, or signals `PCLoginRefused`.
- `validity:` changes how long new cookies are valid.

```
| cookies cookie |
cookies := PCLoginCookie secret: 'secret' asByteArray.
cookie := cookies cookieFor: (PCGameMaster login: 'pierre.bommel' isAdmin: false).
cookies gameMasterFrom: cookie
```

## Internal Representation

- `secret`: a `ByteArray`, the key of the signature.
- `validity`: a `Duration`.

### Implementation Points

- A cookie is a JSON array (login, administrator, expiry in Unix seconds) in Base64, a dot, and the HMAC-SHA256 of the Base64 text in hexadecimal. Base64 has no dot, and every character of a cookie is allowed in a cookie value.
- The cookie is not encrypted: anyone who has it can read the login, but nobody can change it without the secret.
"
Class {
	#name : 'PCLoginCookie',
	#superclass : 'Object',
	#instVars : [
		'secret',
		'validity'
	],
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'instance creation' }
PCLoginCookie class >> secret: aByteArray [

	^ self new
		  setSecret: aByteArray;
		  yourself
]

{ #category : 'cookies' }
PCLoginCookie >> cookieFor: aGameMaster [
	"Answer the value of the login cookie of the game master: its login, whether it is an administrator and when the cookie expires, as JSON in Base64, then a dot and the signature"

	| payload |
	payload := (STON toJsonString: {
			            aGameMaster login.
			            aGameMaster isAdmin.
			            (DateAndTime now + validity) asUnixTime }) utf8Encoded
		           base64Encoded.
	^ payload , '.' , (self signatureOf: payload)
]

{ #category : 'cookies' }
PCLoginCookie >> gameMasterFrom: aString [
	"Answer the game master named by a cookie made by cookieFor:, or signal PCLoginRefused if the cookie was not signed with my secret or has expired"

	| parts fields |
	parts := $. split: aString.
	(parts size = 2 and: [
		 (self signatureOf: parts first) = parts second ]) ifFalse: [
		PCLoginRefused signal: 'Forged or damaged login cookie' ].
	fields := STON fromString: parts first base64Decoded utf8Decoded.
	fields third < DateAndTime now asUnixTime ifTrue: [
		PCLoginRefused signal: 'Expired login cookie' ].
	^ PCGameMaster login: fields first isAdmin: fields second
]

{ #category : 'initialization' }
PCLoginCookie >> initialize [

	super initialize.
	validity := 7 days
]

{ #category : 'initialization' }
PCLoginCookie >> setSecret: aByteArray [

	secret := aByteArray
]

{ #category : 'private' }
PCLoginCookie >> signatureOf: aString [

	^ ((HMAC on: SHA256)
		   key: secret;
		   digestMessage: aString asByteArray) hex
]

{ #category : 'accessing' }
PCLoginCookie >> validity: aDuration [

	validity := aDuration
]
