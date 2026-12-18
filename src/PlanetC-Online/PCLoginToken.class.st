"
I make and read the login token of the game masters of Planet C online. The coordinator gives the token when a game master logs in, and the page of the game master sends it in its first message to the game. The game processes read it, so that they can tell the creator of a game, or an administrator, from anyone else without asking the database.

## Responsibility:

- I write in a token who logged in, whether they are an administrator and when the token expires, and sign it with a secret.
- I read a token back, and refuse it if it was not signed with my secret, was changed, or has expired.
- I make tokens valid for 7 days, so that a game is never stopped because its game master must log in again in the middle of it.

## Collaborators:

- `PCGameMaster` is what I put in a token and read from it.
- `PCLoginRefused` is signaled when a token cannot be trusted.
- `HMAC` and `SHA256` sign the token.

## Public API and Key Messages

- `PCLoginToken secret:` creates me, with the secret shared by the coordinator and the games, as a `ByteArray`.
- `tokenFor:` answers the token of a game master.
- `gameMasterFrom:` answers the game master of a token, or signals `PCLoginRefused`.
- `validity:` changes how long new tokens are valid.

```
| tokens token |
tokens := PCLoginToken secret: 'secret' asByteArray.
token := tokens tokenFor: (PCGameMaster login: 'pierre.bommel' isAdmin: false).
tokens gameMasterFrom: token
```

## Internal Representation

- `secret`: a `ByteArray`, the key of the signature.
- `validity`: a `Duration`.

### Implementation Points

- A token is a JSON array (login, administrator, expiry in Unix seconds) in Base64, a dot, and the HMAC-SHA256 of the Base64 text in hexadecimal. Base64 has no dot.
- The token is not encrypted: anyone who has it can read the login, but nobody can change it without the secret.
"
Class {
	#name : 'PCLoginToken',
	#superclass : 'Object',
	#instVars : [
		'secret',
		'validity'
	],
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'instance creation' }
PCLoginToken class >> secret: aByteArray [

	^ self new
		  setSecret: aByteArray;
		  yourself
]

{ #category : 'tokens' }
PCLoginToken >> gameMasterFrom: aString [
	"Answer the game master named by a token made by tokenFor:, or signal PCLoginRefused if the token was not signed with my secret or has expired"

	| parts fields |
	parts := $. split: aString.
	(parts size = 2 and: [
		 (self signatureOf: parts first) = parts second ]) ifFalse: [
		PCLoginRefused signal: 'Forged or damaged login token' ].
	fields := STON fromString: parts first base64Decoded utf8Decoded.
	fields third < DateAndTime now asUnixTime ifTrue: [
		PCLoginRefused signal: 'Expired login token' ].
	^ PCGameMaster login: fields first isAdmin: fields second
]

{ #category : 'initialization' }
PCLoginToken >> initialize [

	super initialize.
	validity := 7 days
]

{ #category : 'initialization' }
PCLoginToken >> setSecret: aByteArray [

	secret := aByteArray
]

{ #category : 'private' }
PCLoginToken >> signatureOf: aString [

	^ ((HMAC on: SHA256)
		   key: secret;
		   digestMessage: aString asByteArray) hex
]

{ #category : 'tokens' }
PCLoginToken >> tokenFor: aGameMaster [
	"Answer the login token of the game master: its login, whether it is an administrator and when the token expires, as JSON in Base64, then a dot and the signature"

	| payload |
	payload := (STON toJsonString: {
			            aGameMaster login.
			            aGameMaster isAdmin.
			            (DateAndTime now + validity) asUnixTime }) utf8Encoded
		           base64Encoded.
	^ payload , '.' , (self signatureOf: payload)
]

{ #category : 'accessing' }
PCLoginToken >> validity: aDuration [

	validity := aDuration
]
