"
I am a game master who logged in to Planet C online: the login of an account, and whether it is an administrator.

## Responsibility:

- I name the person who controls a game, as the login page or a login cookie found them.
- I know whether I am an administrator, who may continue any game, and not only those I created.
- I hold no password: I exist only once the password or the cookie has been checked.

## Collaborators:

- `PCDatabase` answers me when a login and password match an active account.
- `PCLoginCookie` puts me in a signed cookie, and reads me back from it.

## Public API and Key Messages

- `PCGameMaster login:isAdmin:` creates me.
- `login`, `isAdmin`.

```
| cookies |
cookies := PCLoginCookie secret: 'secret' asByteArray.
cookies gameMasterFrom: (cookies cookieFor: (PCGameMaster login: 'pierre.bommel' isAdmin: false))
```

## Internal Representation

- `login`: a string, unique among the accounts.
- `isAdmin`: a boolean.
"
Class {
	#name : 'PCGameMaster',
	#superclass : 'Object',
	#instVars : [
		'login',
		'isAdmin'
	],
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'instance creation' }
PCGameMaster class >> login: aString isAdmin: aBoolean [

	^ self new
		  setLogin: aString isAdmin: aBoolean;
		  yourself
]

{ #category : 'testing' }
PCGameMaster >> isAdmin [

	^ isAdmin
]

{ #category : 'accessing' }
PCGameMaster >> login [

	^ login
]

{ #category : 'printing' }
PCGameMaster >> printOn: aStream [

	super printOn: aStream.
	aStream
		nextPut: $(;
		nextPutAll: login;
		nextPut: $)
]

{ #category : 'initialization' }
PCGameMaster >> setLogin: aString isAdmin: aBoolean [

	login := aString.
	isAdmin := aBoolean
]
