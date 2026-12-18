"
I create the account of a game master of Planet C online, or give it a new password, from the command line on the server: `pharo PlanetC.image planetc-account souad.merbouti`.

## Responsibility:

- I store the account named on the command line, with the password read from the standard input, so that it never shows on a command line or in the list of processes.
- I make the account an administrator with `--admin`, and a plain game master without it.
- I create the tables that are missing first, so that the first account can be made on an empty database.

## Collaborators:

- `PCDatabase` stores the account and hashes the password (`saveGameMaster:password:isAdmin:`).

## Public API and Key Messages

- `planetc-account <login> [--admin]` on the command line, with `PLANETC_DATABASE_URL` in the environment and the password as the first line of the standard input.
- The server runs me through a script of the deploy repo that reads the password twice without showing it, and passes it on the standard input.

```
printf '%s\n' ""$password"" | PLANETC_DATABASE_URL=psql://planetc:secret@localhost:5432/planetc \
pharo --headless PlanetC.image planetc-account oleksandr.zaitsev --admin
```
"
Class {
	#name : 'PCAccountCommandLineHandler',
	#superclass : 'CommandLineHandler',
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'accessing' }
PCAccountCommandLineHandler class >> commandName [

	^ 'planetc-account'
]

{ #category : 'accessing' }
PCAccountCommandLineHandler class >> description [

	^ 'Create the account of a game master of Planet C online, or give it a new password read from the standard input'
]

{ #category : 'activation' }
PCAccountCommandLineHandler >> activate [

	| login password database |
	self activateHelp ifTrue: [ ^ self ].
	login := self arguments first.
	password := (ZnCharacterReadStream on: Stdio stdin) nextLine.
	database := PCDatabase url:
		            (Smalltalk os environment at: 'PLANETC_DATABASE_URL').
	[
		database
			createSchema;
			saveGameMaster: login
			password: password
			isAdmin: (self hasOption: 'admin') ] ensure: [ database close ].
	self stdout
		nextPutAll: 'Saved the account ' , login;
		lf.
	self exitSuccess
]
