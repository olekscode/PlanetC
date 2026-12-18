"
I start one game of Planet C online from the command line, as systemd runs it on the server: `pharo PlanetC.image planetc-game games/K7M2.ston`.

## Responsibility:

- I start the `PCGameProcess` of the settings file named on the command line, with the settings of the server from the environment.
- I keep the image running while the game goes on.
- I quit the image once the game closed itself, so that systemd sees it ended normally.

## Collaborators:

- `PCGameProcess` runs the game. I only give it its file and environment and tell it how to end.

## Public API and Key Messages

- `planetc-game <settings file>` on the command line. The file is a STON dictionary with `gameId`, `port` and `creator`, written by the coordinator.
- The environment gives `PLANETC_DATABASE_URL` and `PLANETC_TOKEN_SECRET`. systemd reads them from a file that only the user of the games can read, so that no password shows on a command line.

```
PLANETC_DATABASE_URL=psql://planetc:secret@localhost:5432/planetc \
PLANETC_TOKEN_SECRET=long-random-text \
pharo --headless PlanetC.image planetc-game /var/lib/planetc/games/K7M2.ston
```
"
Class {
	#name : 'PCGameCommandLineHandler',
	#superclass : 'CommandLineHandler',
	#category : 'PlanetC-Online',
	#package : 'PlanetC-Online'
}

{ #category : 'accessing' }
PCGameCommandLineHandler class >> commandName [

	^ 'planetc-game'
]

{ #category : 'accessing' }
PCGameCommandLineHandler class >> description [

	^ 'Start one game of Planet C online from its settings file'
]

{ #category : 'activation' }
PCGameCommandLineHandler >> activate [

	self activateHelp ifTrue: [ ^ self ].
	(PCGameProcess
		 fromFile: self arguments first asFileReference
		 environment: Smalltalk os environment)
		whenClosedDo: [ self exitSuccess ];
		start
]
